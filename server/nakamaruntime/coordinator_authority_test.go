package nakamaruntime

import (
	"bytes"
	"context"
	"crypto/rsa"
	"encoding/json"
	"encoding/pem"
	"maps"
	"net/http"
	"net/http/httptest"
	"reflect"
	"slices"
	"sync"
	"testing"
	"time"

	allocationpb "agones.dev/agones/pkg/allocation/go"
	agonesv1 "agones.dev/agones/pkg/apis/agones/v1"
	"github.com/devantler-tech/world-at-ruin/server/agones"
	"github.com/devantler-tech/world-at-ruin/server/handoff"
	"github.com/devantler-tech/world-at-ruin/server/internal/cryptotest"
	"github.com/devantler-tech/world-at-ruin/server/nakamastorage/nakamastoragetest"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/labels"
	"k8s.io/client-go/rest"
)

const coordinatorToken = "coordinator-service-account"

// authorizedGameServers is a TLS Kubernetes API that grants exactly the
// coordinator Role in ADR 0002: get, list and delete on one namespace's
// GameServers. Any other verb, resource or scope is refused and fails the test.
type authorizedGameServers struct {
	t      *testing.T
	mu     sync.Mutex
	server *agonesv1.GameServer
	verbs  []string
}

func (a *authorizedGameServers) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if r.Header.Get("Authorization") != "Bearer "+coordinatorToken {
		a.t.Error("request did not carry the coordinator identity")
	}
	collection := r.URL.Path == orphanHTTPPath
	named := r.URL.Path == orphanHTTPPath+"/zone-one"
	query := r.URL.Query()
	var body any
	code := http.StatusOK
	switch {
	case r.Method == http.MethodGet && collection && !query.Has("watch"):
		a.verbs = append(a.verbs, "list")
		selector, err := labels.Parse(query.Get("labelSelector"))
		if err != nil {
			selector = labels.Nothing()
		}
		if _, bound := selector.RequiresExactMatch(agones.AttemptLabel); !bound {
			a.t.Errorf("list is not bound to one attempt: %q", query.Get("labelSelector"))
		}
		list := &agonesv1.GameServerList{TypeMeta: metav1.TypeMeta{APIVersion: "agones.dev/v1", Kind: "GameServerList"}, Items: []agonesv1.GameServer{}}
		if a.server != nil && selector.Matches(labels.Set(a.server.Labels)) {
			list.Items = append(list.Items, *a.server)
		}
		body = list
	case r.Method == http.MethodGet && named && !query.Has("watch"):
		a.verbs = append(a.verbs, "get")
		if a.server != nil {
			body = a.server
		} else {
			code, body = refusal(http.StatusNotFound, metav1.StatusReasonNotFound)
		}
	case r.Method == http.MethodDelete && named:
		a.verbs = append(a.verbs, "delete")
		var options metav1.DeleteOptions
		if err := json.NewDecoder(r.Body).Decode(&options); err != nil || a.server == nil ||
			options.Preconditions == nil || options.Preconditions.UID == nil || *options.Preconditions.UID != a.server.UID {
			a.t.Error("delete did not carry the exact UID precondition")
			code, body = refusal(http.StatusConflict, metav1.StatusReasonConflict)
			break
		}
		a.server = nil
		body = metav1.Status{TypeMeta: metav1.TypeMeta{APIVersion: "v1", Kind: "Status"}, Status: metav1.StatusSuccess}
	default:
		a.t.Errorf("coordinator exceeded its Role: %s %s", r.Method, r.URL)
		code, body = refusal(http.StatusForbidden, metav1.StatusReasonForbidden)
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	if err := json.NewEncoder(w).Encode(body); err != nil {
		a.t.Error(err)
	}
}

func refusal(code int32, reason metav1.StatusReason) (int, metav1.Status) {
	return int(code), metav1.Status{TypeMeta: metav1.TypeMeta{APIVersion: "v1", Kind: "Status"}, Status: metav1.StatusFailure, Reason: reason, Code: code}
}

// commit applies the allocation as Agones does, then loses the acknowledgement.
func (a *authorizedGameServers) commit(request *allocationpb.AllocationRequest) (*allocationpb.AllocationResponse, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	maps.Copy(a.server.Labels, request.GetMetadata().GetLabels())
	maps.Copy(a.server.Annotations, request.GetMetadata().GetAnnotations())
	a.server.Status.State = agonesv1.GameServerStateAllocated
	return nil, status.Error(codes.Unavailable, "response lost after commit")
}

// tlsKubeConfig trusts only the test server and carries the coordinator token.
func tlsKubeConfig(server *httptest.Server) *rest.Config {
	return &rest.Config{Host: server.URL, BearerToken: coordinatorToken, TLSClientConfig: rest.TLSClientConfig{
		CAData: pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: server.Certificate().Raw}),
	}}
}

// A dispatch with a lost answer, its adoption, a replay and the expiry cleanup
// use every GameServer verb the coordinator has; its other paths share the same
// three-method interface. The production client must get through them on the
// documented Role alone, without reading a Secret.
func TestCoordinatorNeedsOnlyGameServerGetListAndDelete(t *testing.T) {
	t.Parallel()
	key, fingerprint, envelope := cryptotest.Seal(t, "world-at-ruin", "zone-one", "uid-one", bytes.Repeat([]byte{0xab}, 32))
	gameServer := orphanServer(t, "zone-one", "replaced-by-allocation")
	gameServer.UID = "uid-one"
	gameServer.Labels[agones.AdmissionReadyLabel] = agones.AdmissionReadyValue(fingerprint)
	gameServer.Annotations = map[string]string{agones.AdmissionKeyAnnotation: fingerprint, agones.AdmissionEnvelopeAnnotation: envelope}
	gameServer.Status = agonesv1.GameServerStatus{State: agonesv1.GameServerStateReady, NodeName: "node-a", Ports: []agonesv1.GameServerStatusPort{{Name: "tls", Port: 8443}}}
	api := &authorizedGameServers{t: t, server: gameServer}
	server := httptest.NewTLSServer(api)
	t.Cleanup(server.Close)
	resources, closeResources, err := connectGameServers(tlsKubeConfig(server), "world-at-ruin")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(closeResources)
	env := validEnvironment()
	// Adoption and replay must finish inside one lease, also on a busy machine.
	env["WAR_HANDOFF_LEASE_TTL"] = "10s"
	cfg, err := readConfig(env)
	if err != nil {
		t.Fatal(err)
	}
	storage := &moduleStorage{Fake: nakamastoragetest.New()}
	_, coordinator, _, _, err := compose(cfg, storage, dependencies{allocator: allocatorFunction{call: api.commit}, resources: resources, keys: []*rsa.PrivateKey{key}})
	if err != nil {
		t.Fatal(err)
	}
	request := handoff.AllocationRequest{UserID: moduleUser, ReservationID: playerReservation, AttemptID: "attempt-one"}
	if _, err := coordinator.Allocate(t.Context(), request); status.Code(err) != codes.Unavailable {
		t.Fatalf("lost answer = %v, want unavailable", err)
	}
	var expires time.Time
	for _, step := range []string{"adoption", "replay"} {
		got, err := coordinator.Allocate(t.Context(), request)
		if err != nil || got.ID != "zone-one" {
			t.Fatalf("%s: %v", step, err)
		}
		expires = got.LeaseExpiresAt
	}
	time.Sleep(time.Until(expires) + 10*time.Millisecond)
	if err := coordinator.ReconcileExpired(t.Context()); err != nil {
		t.Fatal(err)
	}
	api.mu.Lock()
	defer api.mu.Unlock()
	used := slices.Compact(slices.Sorted(slices.Values(api.verbs)))
	if want := []string{"delete", "get", "list"}; !reflect.DeepEqual(used, want) || api.server != nil || len(storage.Objects()) != 0 {
		t.Fatalf("coordinator used %v and left its GameServer or lease, want %v and neither", used, want)
	}
}

// A redirecting API must not receive a second request, because that request
// would present the ServiceAccount token to a host the cluster did not name.
func TestCoordinatorClientNeverFollowsARedirect(t *testing.T) {
	t.Parallel()
	followed := make(chan struct{}, 1)
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/elsewhere" {
			followed <- struct{}{}
			return
		}
		http.Redirect(w, r, "/elsewhere", http.StatusTemporaryRedirect)
	}))
	t.Cleanup(server.Close)
	resources, closeResources, err := connectGameServers(tlsKubeConfig(server), "world-at-ruin")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(closeResources)
	if _, err := resources.Get(context.Background(), "zone-one", metav1.GetOptions{}); err == nil || len(followed) != 0 {
		t.Fatalf("redirected read = %v and followed %d times, want a refusal and none", err, len(followed))
	}
}
