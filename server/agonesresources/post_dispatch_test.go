package agonesresources

import (
	"context"
	"errors"
	"testing"

	allocationpb "agones.dev/agones/pkg/allocation/go"
	agonesv1 "agones.dev/agones/pkg/apis/agones/v1"
	agonesclient "agones.dev/agones/pkg/client/clientset/versioned/typed/agones/v1"
	"google.golang.org/grpc/codes"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/types"
	clienttesting "k8s.io/client-go/testing"

	"github.com/devantler-tech/world-at-ruin/server/gameserverapi"
)

// These tests change the attempt's GameServers during the one dispatch, after
// the adapter's first listing found none. Only the reconciliation that follows
// the allocator's answer can catch them.

// TestProvisionReleasesADuplicateThatAppearsDuringDispatch checks that the
// object named in the allocator's answer is not adopted while a second one
// carries the same attempt.
func TestProvisionReleasesADuplicateThatAppearsDuringDispatch(t *testing.T) {
	f := newFixture(t, nil)
	f.seed(f.readyGameServer("zone-1", "uid-1"))
	duplicate := f.allocatedGameServer("zone-2", "uid-2", testAttemptID)
	f.allocations.setHandler(func(request *allocationpb.AllocationRequest) (*allocationpb.AllocationResponse, error) {
		if err := f.clientset.Tracker().Add(duplicate); err != nil {
			return nil, err
		}
		return f.commitAllocation(request)
	})

	got, err := f.adapter.Provision(context.Background(), request(), testExpiry)
	assertCode(t, err, ErrDuplicateAttempt, codes.Aborted)
	if !isZeroProvisioned(got) {
		t.Fatalf("duplicate outcome returned material: %+v", got)
	}
	f.requireDeletedByOwnUID(map[string]types.UID{"zone-1": "uid-1", "zone-2": "uid-2"})
	if f.allocations.count() != 1 {
		t.Fatalf("allocation RPCs = %d, want exactly one", f.allocations.count())
	}
}

// TestProvisionRefusesAResponseThatNamesAnotherGameServer checks that a single
// match is adopted only under the name the allocator returned.
func TestProvisionRefusesAResponseThatNamesAnotherGameServer(t *testing.T) {
	f := newFixture(t, nil)
	f.seed(f.readyGameServer("zone-1", "uid-1"))
	f.allocations.setHandler(func(request *allocationpb.AllocationRequest) (*allocationpb.AllocationResponse, error) {
		response, err := f.commitAllocation(request)
		if err != nil {
			return nil, err
		}
		response.GameServerName = "zone-other"
		return response, nil
	})

	got, err := f.adapter.Provision(context.Background(), request(), testExpiry)
	assertCode(t, err, ErrAmbiguousDispatch, codes.Unavailable)
	if !isZeroProvisioned(got) {
		t.Fatalf("mismatched name returned material: %+v", got)
	}
	if f.actions("delete") != 0 || f.allocations.count() != 1 {
		t.Fatalf("mismatched name caused %d deletes and %d allocation RPCs, want 0 and 1",
			f.actions("delete"), f.allocations.count())
	}
}

// TestProvisionRefusesAPortThatDisagreesWithTheResponse checks that connection
// data is never built from a port the allocator did not confirm.
func TestProvisionRefusesAPortThatDisagreesWithTheResponse(t *testing.T) {
	f := newFixture(t, nil)
	f.seed(f.readyGameServer("zone-1", "uid-1"))
	f.allocations.setHandler(func(request *allocationpb.AllocationRequest) (*allocationpb.AllocationResponse, error) {
		response, err := f.commitAllocation(request)
		if err != nil {
			return nil, err
		}
		response.Ports[0].Port++
		return response, nil
	})

	got, err := f.adapter.Provision(context.Background(), request(), testExpiry)
	assertCode(t, err, ErrInvalidResource, codes.FailedPrecondition)
	if !isZeroProvisioned(got) {
		t.Fatalf("mismatched port returned material: %+v", got)
	}
	if f.actions("delete") != 0 {
		t.Fatal("a mismatched port deleted the committed object")
	}
}

// TestDuplicateReleaseReportsASurvivor checks that one failed delete neither
// stops the other nor hides the GameServer it left behind.
func TestDuplicateReleaseReportsASurvivor(t *testing.T) {
	f := newFixture(t, nil)
	f.seed(
		f.allocatedGameServer("zone-1", "uid-1", testAttemptID),
		f.allocatedGameServer("zone-2", "uid-2", testAttemptID),
	)
	f.clientset.PrependReactor("delete", "gameservers", func(action clienttesting.Action) (bool, runtime.Object, error) {
		if action.(clienttesting.DeleteAction).GetName() != "zone-1" {
			return false, nil, nil
		}
		return true, nil, apierrors.NewForbidden(gameServerResource.GroupResource(), "zone-1", errors.New("denied"))
	})

	got, err := f.adapter.Reconcile(context.Background(), request(), testExpiry)
	assertCode(t, err, ErrDuplicateAttemptRetained, codes.Aborted)
	if !isZeroProvisioned(got) {
		t.Fatalf("retained duplicate returned material: %+v", got)
	}
	f.requireDeletedByOwnUID(map[string]types.UID{"zone-1": "uid-1", "zone-2": "uid-2"})
	if !f.exists("zone-1") || f.exists("zone-2") {
		t.Fatal("want only the refused duplicate left behind")
	}
}

// cancellingAPI cancels the caller as soon as the duplicates have been listed.
// Unlike the generated fake, its Delete refuses a context that has ended.
type cancellingAPI struct {
	agonesclient.GameServerInterface
	cancel context.CancelFunc
}

func (a cancellingAPI) List(ctx context.Context, options metav1.ListOptions) (*agonesv1.GameServerList, error) {
	list, err := a.GameServerInterface.List(ctx, options)
	a.cancel()
	return list, err
}

func (a cancellingAPI) Delete(ctx context.Context, name string, options metav1.DeleteOptions) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	return a.GameServerInterface.Delete(ctx, name, options)
}

// TestDuplicateReleaseSurvivesCallerCancellation checks that a caller who has
// gone away does not leave duplicates behind.
func TestDuplicateReleaseSurvivesCallerCancellation(t *testing.T) {
	f := newFixture(t, nil)
	f.seed(
		f.allocatedGameServer("zone-1", "uid-1", testAttemptID),
		f.allocatedGameServer("zone-2", "uid-2", testAttemptID),
	)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	resources, err := gameserverapi.NewClient(
		cancellingAPI{f.clientset.AgonesV1().GameServers(testNamespace), cancel},
		gameserverapi.Config{Namespace: testNamespace, Fleet: testFleet, TLSPortName: testTLSPortName},
	)
	if err != nil {
		t.Fatalf("gameserverapi.NewClient: %v", err)
	}
	f.adapter.resources = resources

	_, err = f.adapter.Reconcile(ctx, request(), testExpiry)
	assertCode(t, err, ErrDuplicateAttempt, codes.Aborted)
	f.requireDeletedByOwnUID(map[string]types.UID{"zone-1": "uid-1", "zone-2": "uid-2"})
	if f.exists("zone-1") || f.exists("zone-2") {
		t.Fatal("cancellation left a duplicate behind")
	}
}
