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
	clienttesting "k8s.io/client-go/testing"

	"github.com/devantler-tech/world-at-ruin/server/gameserverapi"
)

// These tests cover what can go wrong around the one dispatch: the attempt's
// GameServers or the allocator's answer change while it runs, or releasing
// duplicates is itself interrupted.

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
	f.requireDuplicatesReleased(got, err, ErrDuplicateAttempt)
	if f.allocations.count() != 1 {
		t.Fatalf("allocation RPCs = %d, want exactly one", f.allocations.count())
	}
}

// TestProvisionRefusesAResponseThatNamesAnotherGameServer checks that a single
// match is adopted only under the name the allocator returned.
func TestProvisionRefusesAResponseThatNamesAnotherGameServer(t *testing.T) {
	newFixture(t, nil).requireAlteredResponseRefused(func(response *allocationpb.AllocationResponse) {
		response.GameServerName = "zone-other"
	}, ErrAmbiguousDispatch, codes.Unavailable)
}

// TestProvisionRefusesAPortThatDisagreesWithTheResponse checks that connection
// data is never built from a port the allocator did not confirm.
func TestProvisionRefusesAPortThatDisagreesWithTheResponse(t *testing.T) {
	newFixture(t, nil).requireAlteredResponseRefused(func(response *allocationpb.AllocationResponse) {
		response.Ports[0].Port++
	}, ErrInvalidResource, codes.FailedPrecondition)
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
		if deletion, ok := action.(clienttesting.DeleteAction); !ok || deletion.GetName() != "zone-1" {
			return false, nil, nil
		}
		return true, nil, apierrors.NewForbidden(gameServerResource.GroupResource(), "zone-1", errors.New("denied"))
	})

	got, err := f.adapter.Reconcile(context.Background(), request(), testExpiry)
	f.requireDuplicatesReleased(got, err, ErrDuplicateAttemptRetained)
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

	got, err := f.adapter.Reconcile(ctx, request(), testExpiry)
	f.requireDuplicatesReleased(got, err, ErrDuplicateAttempt)
	if f.exists("zone-1") || f.exists("zone-2") {
		t.Fatal("cancellation left a duplicate behind")
	}
}
