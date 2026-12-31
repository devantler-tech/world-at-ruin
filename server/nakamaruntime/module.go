package nakamaruntime

import (
	allocationpb "agones.dev/agones/pkg/allocation/go"
	"context"
	"crypto/rsa"
	"database/sql"
	"encoding/json"
	"errors"
	"github.com/devantler-tech/world-at-ruin/server/admissionref"
	"github.com/devantler-tech/world-at-ruin/server/agonesalloc"
	"github.com/devantler-tech/world-at-ruin/server/agonesresources"
	"github.com/devantler-tech/world-at-ruin/server/claimrpc"
	"github.com/devantler-tech/world-at-ruin/server/gameserverapi"
	"github.com/devantler-tech/world-at-ruin/server/handoff"
	"github.com/devantler-tech/world-at-ruin/server/handoffalloc"
	"github.com/devantler-tech/world-at-ruin/server/nakamaauth"
	"github.com/devantler-tech/world-at-ruin/server/nakamalease"
	"github.com/devantler-tech/world-at-ruin/server/orphanreaper"
	"github.com/devantler-tech/world-at-ruin/server/sim"
	"github.com/heroiclabs/nakama-common/runtime"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

type dependencies struct {
	allocator allocationpb.AllocationServiceClient
	resources gameserverapi.ResourceAPI
	keys      []*rsa.PrivateKey
	close     func()
}
type connector func(config) (dependencies, error)

// Initialize registers the opt-in handoff RPC, expiry reconciler, optional
// orphan worker and private claim listener under one shutdown-owned lifetime. Deployment values
// come only from Nakama's runtime.env context.
func Initialize(ctx context.Context, nk runtime.NakamaModule, initializer runtime.Initializer) error {
	return initialize(ctx, nk, initializer, connectRuntime)
}

// InitializeWithLogger supplies the native plugin's logger for aggregate orphan
// outcomes. Logging carries no resource or player identity and does not activate
// the module or orphan worker without their independent runtime.env flags.
func InitializeWithLogger(ctx context.Context, logger runtime.Logger, nk runtime.NakamaModule, initializer runtime.Initializer) error {
	return initialize(ctx, nk, initializer, connectRuntime, logger)
}

// InitializeWithClaimsMaterial explicitly selects a static in-process claims
// credential snapshot. Both handoff flags still default off. The caller owns
// the signing handle for the initialized lifetime; no claims key file is read.
func InitializeWithClaimsMaterial(ctx context.Context, logger runtime.Logger, nk runtime.NakamaModule, initializer runtime.Initializer, material ClaimsTLSMaterial) error {
	return initializeWithClaimsMaterial(ctx, nk, initializer, connectRuntime, &material, logger)
}

// initialize composes dependencies and registers admission and shutdown before
// starting workers. Failed registration cancels admission and retires resources.
func initialize(ctx context.Context, nk runtime.NakamaModule, initializer runtime.Initializer, connect connector, loggers ...runtime.Logger) error {
	return initializeWithClaimsMaterial(ctx, nk, initializer, connect, nil, loggers...)
}

// initializeWithClaimsMaterial shares acquisition, registration, rollback and
// shutdown ownership between projected and explicitly selected static material.
func initializeWithClaimsMaterial(ctx context.Context, nk runtime.NakamaModule, initializer runtime.Initializer, connect connector, material *ClaimsTLSMaterial, loggers ...runtime.Logger) error {
	env, _ := ctx.Value(runtime.RUNTIME_CTX_ENV).(map[string]string)
	cfg, err := readConfigForMaterial(env, material != nil)
	if err != nil || !cfg.enabled {
		return err
	}
	cfg.claims.material = material
	if nk == nil || initializer == nil {
		return errors.New("nakama handoff: runtime dependencies required")
	}
	var logger runtime.Logger
	if len(loggers) != 0 {
		logger = loggers[0]
	}
	deps, err := connect(cfg)
	if err != nil {
		return errors.New("nakama handoff: connect dependencies")
	}
	var closeOnce sync.Once
	closeDependencies := func() {
		closeOnce.Do(func() {
			if deps.close != nil {
				deps.close()
			}
		})
	}
	service, coordinator, claim, orphans, err := compose(cfg, nk, deps)
	if err != nil {
		closeDependencies()
		return errors.New("nakama handoff: compose dependencies")
	}
	// InitModule's context covers initialization, not the module lifetime. The
	// registered shutdown hook exclusively owns this detached lifecycle.
	life, cancel := context.WithCancel(context.WithoutCancel(ctx))
	done := make(chan struct{})
	handlers := &handlerGate{}
	private, err := preparePrivateListener(cfg.claims, life, handlers, claim)
	if err != nil {
		cancel()
		closeDependencies()
		if errors.Is(err, errClaimsAddressInUse) {
			return errClaimsAddressInUse
		}
		return errors.New("nakama handoff: configure private listener")
	}
	rollback := func() {
		cancel()
		close(done) // No worker is launched until registration succeeds.
		if private != nil {
			_ = private.listener.Close()
		}
		closeDependencies()
	}
	if err := initializer.RegisterRpc("war_handoff", rpcHandler(life, handlers, service, cfg.rpcTimeout)); err != nil {
		rollback()
		return errors.New("nakama handoff: register RPC")
	}
	if err := initializer.RegisterShutdown(func(shutdownCtx context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule) {
		cancel()
		if private != nil {
			var stop context.CancelFunc
			shutdownCtx, stop = context.WithTimeout(shutdownCtx, 5*time.Second)
			defer stop()
			private.stop(shutdownCtx)
		}
		finished := drain(shutdownCtx, cancel, handlers, done)
		select {
		case <-finished:
			closeDependencies()
		default:
			// A bounded hook may return before a slow transport honours
			// cancellation. Retirement remains owned by the actual drain.
			go func() { <-finished; closeDependencies() }()
		}
	}); err != nil {
		rollback()
		return errors.New("nakama handoff: register shutdown")
	}
	go func() {
		defer close(done)
		var workers sync.WaitGroup
		workers.Go(func() { _ = coordinator.RunExpiryReconciler(life) })
		if orphans != nil {
			workers.Go(func() { _ = orphans.Run(life, orphanObservation(logger)) })
		}
		workers.Wait()
	}()
	if private != nil {
		private.start(cancel)
	}
	return nil
}

// compose shares one lease store and resource scope across allocation, claims
// and optional orphan cleanup. Construction starts no reconciliation worker.
func compose(cfg config, nk runtime.NakamaModule, deps dependencies) (*handoff.Service, *handoffalloc.Coordinator, http.Handler, *orphanreaper.Reconciler, error) {
	keyring, err := admissionref.NewKeyring(deps.keys...)
	if err != nil {
		return nil, nil, nil, nil, err
	}
	fingerprint, err := admissionref.Fingerprint(&deps.keys[0].PublicKey)
	if err != nil {
		return nil, nil, nil, nil, err
	}
	allocator, err := agonesalloc.NewClient(deps.allocator, agonesalloc.Config{Namespace: cfg.namespace, Fleet: cfg.fleet, TLSPortName: cfg.tlsPort, WrappingKeyFingerprint: fingerprint})
	if err != nil {
		return nil, nil, nil, nil, err
	}
	resources, err := gameserverapi.NewClient(deps.resources, gameserverapi.Config{Namespace: cfg.namespace, Fleet: cfg.fleet, TLSPortName: cfg.tlsPort})
	if err != nil {
		return nil, nil, nil, nil, err
	}
	adapter, err := agonesresources.NewAdapter(allocator, resources, keyring, agonesresources.Config{
		ZoneDomain: cfg.zoneDomain,
		// The current zone allocates one whole GameServer per player and boots
		// NewDemoWorld, whose first entity exists before the hub accepts tokens.
		// Never derive an arbitrary entity ID from the user or reservation.
		Observer: func(handoff.AllocationRequest) (sim.EntityID, error) { return 1, nil },
	})
	if err != nil {
		return nil, nil, nil, nil, err
	}
	leases, err := nakamalease.NewStore(nk)
	if err != nil {
		return nil, nil, nil, nil, err
	}
	coordinator, err := handoffalloc.NewCoordinator(adapter, leases, handoffalloc.Config{LeaseTTL: cfg.leaseTTL})
	if err != nil {
		return nil, nil, nil, nil, err
	}
	var orphans *orphanreaper.Reconciler
	if cfg.orphans.enabled {
		settings := cfg.orphans.settings
		settings.Namespace, settings.Fleet = cfg.namespace, cfg.fleet
		orphans, err = orphanreaper.New(deps.resources, leases, settings)
		if err != nil {
			return nil, nil, nil, nil, err
		}
	}
	var claim http.Handler
	if cfg.claims.enabled {
		claim, err = claimrpc.NewHandler(leases, adapter, claimrpc.Config{Namespace: cfg.namespace, TrustDomain: cfg.claims.trustDomain, Timeout: 5 * time.Second})
		if err != nil {
			return nil, nil, nil, nil, err
		}
	}
	service, err := handoff.NewService(nakamaauth.NewRuntimeVerifier(nk), coordinator, handoff.Config{ZoneDomain: cfg.zoneDomain, TokenTTL: cfg.tokenTTL})
	return service, coordinator, claim, orphans, err
}

// handlerGate admits public and private handlers until shutdown closes it, then reports when
// every admitted handler has returned. Coordinator paths finish fence-and-
// cleanup under a detached bounded context after caller cancellation, so the
// shutdown hook must not close dependencies while a handler is still running.
type handlerGate struct {
	mu     sync.Mutex
	closed bool
	active sync.WaitGroup
}

func (g *handlerGate) enter() bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.closed {
		return false
	}
	g.active.Add(1)
	return true
}

func (g *handlerGate) leave() { g.active.Done() }

// close refuses new handlers and returns a channel closed once every admitted
// handler has left.
func (g *handlerGate) close() <-chan struct{} {
	g.mu.Lock()
	g.closed = true
	g.mu.Unlock()
	idle := make(chan struct{})
	go func() {
		g.active.Wait()
		close(idle)
	}()
	return idle
}

// drain stops admission and the module lifecycle. Its returned channel proves
// both workers and all admitted handlers actually returned, even when the hook's
// deadline ends its synchronous wait. Only that completion permits retirement.
func drain(shutdownCtx context.Context, cancel context.CancelFunc, handlers *handlerGate, reconciler <-chan struct{}) <-chan struct{} {
	idle := handlers.close()
	cancel()
	finished := make(chan struct{})
	go func() {
		<-reconciler
		<-idle
		close(finished)
	}()
	select {
	case <-finished:
	case <-shutdownCtx.Done():
	}
	return finished
}

func rpcHandler(life context.Context, handlers *handlerGate, service *handoff.Service, timeout time.Duration) func(context.Context, runtime.Logger, *sql.DB, runtime.NakamaModule, string) (string, error) {
	return func(ctx context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, payload string) (string, error) {
		if life.Err() != nil || !handlers.enter() {
			return "", rpcError(status.Error(codes.Unavailable, "module stopped"))
		}
		defer handlers.leave()
		if err := emptyRequest(payload); err != nil {
			return "", rpcError(status.Error(codes.InvalidArgument, "invalid request"))
		}
		deadline := time.Now().Add(timeout)
		if expiry, ok := ctx.Value(runtime.RUNTIME_CTX_USER_SESSION_EXP).(int64); ok && time.Unix(expiry, 0).Before(deadline) {
			if expiry <= time.Now().Unix() {
				return "", rpcError(status.Error(codes.Unauthenticated, "session expired"))
			}
			deadline = time.Unix(expiry, 0)
		}
		callCtx, cancel := context.WithDeadline(ctx, deadline)
		defer cancel()
		stop := context.AfterFunc(life, cancel)
		defer stop()
		result, err := service.CreateHandoff(callCtx, handoff.Request{ReservationID: playerReservation})
		if err := callCtx.Err(); err != nil {
			return "", rpcError(err)
		}
		if err != nil {
			return "", rpcError(err)
		}
		encoded, err := json.Marshal(result)
		if err != nil {
			return "", rpcError(status.Error(codes.Internal, "encode response"))
		}
		return string(encoded), nil
	}
}

// playerReservation is the server-owned reservation key for every RPC. Leases
// are keyed by (user, reservation), so a single key per player bounds each
// account to one live attempt: retries replay or adopt it, a claimed zone
// refuses a second one, and only an expired attempt is replaced. A
// client-chosen key would let one account reserve every Ready GameServer.
const playerReservation = "zone"

// Accept exactly an empty JSON object. Any member is refused, so the payload
// cannot choose a reservation, user, session, observer, endpoint or key.
func emptyRequest(payload string) error {
	invalid := errors.New("nakama handoff: invalid request")
	if len(payload) > 4096 || !utf8.ValidString(payload) {
		return invalid
	}
	decoder := json.NewDecoder(strings.NewReader(payload))
	start, err := decoder.Token()
	if err != nil || start != json.Delim('{') {
		return invalid
	}
	end, err := decoder.Token()
	if err != nil || end != json.Delim('}') {
		return invalid
	}
	if _, err := decoder.Token(); !errors.Is(err, io.EOF) {
		return invalid
	}
	return nil
}

func rpcError(err error) error {
	code := status.Code(err)
	if errors.Is(err, context.Canceled) {
		code = codes.Canceled
	}
	if errors.Is(err, context.DeadlineExceeded) {
		code = codes.DeadlineExceeded
	}
	return runtime.NewError("zone handoff unavailable", int(code))
}
