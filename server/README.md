# `server/` — the authoritative realtime tier

The Go server that owns the world. The client renders and predicts; **the server
decides**. This directory is the start of that tier, per the settled server
design in the repo [`AGENTS.md`](../AGENTS.md).

Persisted records follow the [server save-data contract](../docs/design/server-save-data.md).
Server CI anchors every shipped schema ledger and historical fixture to the reviewed base revision,
including character records, mutation audit evidence, identity bindings and handoff leases. The
store tests separately check historical reader behavior, including complete character, binding and
audit-field preservation; lease fixtures retain every shipped shape's fields alongside separate transition tests. A new store
joins the durability check through the same ledger and fixture naming convention, with a sibling
`shipped_<family>_collection.txt` mapping its exact Nakama collection to that family. Each collection
requires its own mapped ledger, including collections in a package that already persists other records.

## What is here now

The **zone tick core** — the deterministic simulation heart of a single
zone/dungeon server:

- **`sim/`** — the authoritative simulation, with no I/O and no clock of its own:
  - `Vec3` world coordinates in **integer millimetres**. Integer-only math makes
    the simulation bit-identical on every host — floating point is the classic
    source of physics desync, and this game's product law (no desync, no undo)
    makes determinism a day-one requirement.
  - `World.Step` — one fixed authoritative tick: capsule actors integrate a
    clamped movement intent on a bounded flat navmesh, iterated in a stable
    entity order so the result never depends on map iteration order. **No physics
    engine runs in the authoritative path** — capsule kinematics only, which is
    what keeps the Go authority cheap, deterministic and latency-tolerant.
  - **Capsule-vs-capsule separation** — after movement, each tick resolves
    overlap so no two actors share the same space, the one spatial rule a client
    cannot be trusted to make. It is a positional de-overlap (each overlapping
    pair pushed apart by half its penetration) solved by integer-only,
    order-independent relaxation — no impulses, no physics engine — with its own
    committed golden hash pinning the settled state across architectures. A
    spatial-hash **broad phase** offers only the pairs that can actually touch,
    so the pass costs ~O(n) instead of O(n²) as a zone's actor count grows,
    without changing that deterministic settled state.
  - **Swept (continuous) collision** (`World.SweptCollision`, a **feature flag,
    default off**) — separation only sees where actors *end up*, so an actor
    moving faster than a capsule per tick could pass clean through another
    between two ticks (and separation would then push it out the far side, not
    back). With the flag on, `Step` integrates continuously — a mover is stopped
    at first contact, computed in the pair's relative frame so it is correct when
    both actors move. It is exact-integer (`math/big` for the few over-`int64`
    intermediates, never floating point). It ships off because stop-at-contact is
    a genuine behaviour change; the flag is armed before the high-speed movement
    (a dash/charge) that needs it, and flipped on after validation — the product
    law has no undo. With it off the movement pass is byte-identical to the plain
    integration, so every settled golden is unchanged.
  - `FixedLoop` — a fixed-timestep accumulator that runs the sim at exactly
    `TickHz` regardless of wall-clock jitter, with a catch-up cap so a stalled
    process can never spiral.
  - `World.Hash` — an order-stable digest that makes determinism testable, and
    a committed golden hash that pins the demo scenario's exact behaviour.
  - `World.Interest` + `InterestTracker` — **area-of-interest**: which entities
    each observer is told about (a horizontal-radius query, ascending-ID and
    integer-only) and the per-tick **enter/leave** deltas a replication layer
    needs. This is what upholds "nothing appears from nowhere" and keeps
    replication tractable as zone density grows; a second committed golden pins
    the demo scenario's event stream, proving AoI is cross-platform too. It is a
    read-only query — never part of `Step`, so it cannot move the movement golden.
  - `World.Snapshot` + `SnapshotTracker` — the **replication payload** built on
    AoI: a per-observer snapshot is the state (id, position, radius) of every
    in-interest entity, and the tracker diffs consecutive snapshots into the
    minimal per-tick **spawn / update / despawn** delta, so a client's bandwidth
    scales with change, not with zone population. A third committed golden pins
    the demo scenario's delta stream — folding in moved-entity state, so it pins
    the replicated *state*, not just membership — proving it is cross-platform.
    Read-only, never part of `Step`.
  - `Telegraph` + `World.Caught` — **authoritative telegraph resolution**: who is
    standing in a shape painted on the ground (circle, ring, cone, beam) when it
    resolves. Every semantic mirrors the client's `Telegraph` predicates
    deliberately — planar XZ, inclusive edges, apex-inside, degenerate-safe —
    because the client predicts with the same question and the two answers must
    agree, or the player dodges on screen and is hit on the server. The maths is
    exact and integer-only: circle and ring are `int64` squared-distance
    comparisons, while the cone's angular test and the beam's projection use
    `math/big` for the intermediates that outgrow `int64`, so there is no float
    and no `isqrt` truncation; a cone carries a **precomputed scaled cosine**, so
    the authoritative path never calls a trig function. A fourth committed golden
    pins the demo scenario's resolution stream. Ascending-ID and read-only —
    never part of `Step`, so it cannot move the movement golden.
  - `World.AddMob` + the cast lifecycle — the **mob combat AI** (the single
    implementation by decision, #207): a registered mob acquires the nearest
    non-mob entity within an inclusive aggro radius (ties broken to the lowest
    ID, iterated in stable order) and paints a circle **anchored where the
    target stood at cast start** — ground-anchored, never tracking, which is
    exactly what makes the attack winnable by moving well and losable by
    standing still. A positive `MobParams.ChaseSpeedMM` makes the mob write
    horizontal intent through the existing deterministic kinematic path until
    the gap between capsule surfaces reaches the inclusive
    `MobParams.CastRangeMM` (zero means contact), then stop and paint; target
    loss and an in-flight cast also stop it. Zero chase speed deliberately
    preserves the original stationary-caster behavior. Both parameters are
    clamped at `AddMob` ingestion, including a one-millimetre-per-tick floor
    for positive chase speed; a deterministic dominant-axis staircase keeps
    the floor moving diagonally.
    The cast resolves a fixed number of ticks later against where everyone is
    standing **at resolution** (leave and wander back in and you are still
    hit), excluding the caster, into a bounded `TelegraphHit` record log the
    consumer drains every tick. A zero wind-up is clamped to a full tick: an
    instant telegraph cannot be dodged, and dodgeability is product law.
    `ActiveCasts` exposes the painted, unresolved marks — the read seam the
    future replication child consumes, because a client must SEE the mark to
    step out of it. Runs inside `Step` (one tick loop, resolution before
    decision) and decides in ascending-ID order. The flag-off world keeps the
    original stationary combat golden unchanged; chase has insertion-order,
    range, stop and hostile-parameter regressions. Threat, dead-target
    filtering, factions, interruption, real navmesh routing and cast
    replication remain later children; #357 owns enabling or retiring the
    delivery flag after real-zone evidence.
  - `Entity.Health` + `World.ApplyDamage` — the **consequence layer**: a
    resolved telegraph finally costs something. Health is part of the hashed
    world state for entities with a pool (`MaxHealth > 0`) — a divergence in
    health is a desync like any other — while poolless entities hash exactly
    as before, so every pre-health golden is unchanged by construction. A
    `TelegraphHit` carries its mob's configured damage, and the zone loop
    lands each drained hit with one explicit `ApplyDamage(hit.Targets,
    hit.Damage)` call — application is caller-owned ordering, not a hidden
    phase of `Step`. Damage is clamped at ingestion (never negative, never
    overflowing), a dead entity is skipped (which makes each `DeathEvent`
    observable exactly once), and what death *does* — despawn, respawn, loot —
    is deliberately the next child: the world cannot even remove entities yet.
    A committed damaged-world golden pins a scripted encounter in which the
    standing target dies and the escaping walker ends unharmed, with an
    application-ablated twin proving the golden is not blind to health.
- **`wire/`** — the **versioned wire codec**: the transport-agnostic binary
  encoding of the replication payload (the full join snapshot and the per-tick
  delta stream). Every message opens with an explicit protocol version. The
  server currently retains entity-only v1 and adds v2, whose snapshot tail
  carries active telegraph casts and whose delta tail carries cast starts and
  ends. A WebSocket peer without `X-WAR-Wire-Version` stays on v1; the v2
  Godot client requests version 2 during its authenticated upgrade, and that
  selection is fixed for the connection lifetime. This is the expand half of
  the product's expand-then-contract law: old clients remain serviceable while
  new clients receive authoritative cast geometry and timing. The layout is
  canonical (fixed-width little-endian, one-byte encoding per message value) and the
  decoder fails closed on untrusted bytes: counts are capped before any
  allocation, every read is bounds-checked, truncated or trailing bytes are
  refused, and the sim's ascending-ID list contract is enforced — never
  silently repaired — on both encode and decode. Committed hex goldens pin the
  exact byte layout, while shared entity and cast-stream goldens prove the Go
  tracker/encoder and Godot decoder/store/connection agree on exact frames.
  It exists as a pinned contract *before* transport selection, so the socket
  child builds against a settled format instead of inventing one.
- **Authoritative movement trial** — `zone -listen … -movement-intents` enables
  explicit wire-v3 and v4 negotiation without changing retained v1/v2 peers. A fixed
  intent carries only increasing sequence, ground direction and sprint; the
  simulation owner applies server-owned speed before its normal deterministic
  step. `-movement-hold-ticks` bounds silence handling to 1–300 ticks (default
  three). Replays, malformed input and the per-tick frame budget cannot prolong
  movement. Own-position acknowledgements report a completed tick and applied
  sequence through a separate coalesced slot, surviving replication resync.
  Disconnect clears control and reconnect starts with fresh sequence state.
  The flag is off by default and swimming is reserved but refused. The Godot
  client requests v2 ordinarily. `WAR_ZONE_MOVEMENT=1` alone selects v3.
  Adding `WAR_PREDICTED_MOVEMENT=1` selects v4. A v4 snapshot, entry or
  move appends one byte after each radius. The zone marks a scripted creature
  with 1 and a player with 2. A change of control also sends a move at rest.
  An unrecognised value draws a neutral marker. Movement commands and
  acknowledgements change only their version header. A mismatched version
  ends the trial connection. There is no automatic downgrade.
  See [ADR 0024](../docs/adr/0024-negotiate-authoritative-movement-on-opt-in-zone-sockets.md)
  and [ADR 0025](../docs/adr/0025-bound-opt-in-client-movement-networking.md).
- **Isolated client prediction reference** — latent integer libraries match
  the actual one-actor server step and return corrections from bounded tick
  replay. Explicit speed, bounds and hold settings are required; v3 does not
  distribute them or attest when a sample reached its mailbox. Shared Go/Godot
  position vectors and the required native TLS prediction scenario exercise
  this boundary. With `WAR_PREDICTED_MOVEMENT=1` as well, the player's controls
  produce the intents and the body follows the prediction, using the demo
  zone's settings as fixture configuration. Collision prediction and live
  configuration remain separate work. See [ADR 0026](../docs/adr/0026-keep-client-ground-prediction-explicit.md).
- **Zone shutdown** — after the simulation loop stops, the command closes HTTP
  ingress, calls `Hub.Shutdown` with a five-second budget, then notifies Agones.
  The hub permanently refuses admission, cancels pending claims, closes upgraded
  sockets and releases observer interest on the simulation owner. Success means
  registered admission handlers and socket workers have exited. Deadline errors
  stay visible and never reopen the hub; repeated calls await the same drain.
  HTTP server shutdown alone does not own upgraded sockets. This transport
  cleanup never releases a durable handoff or proves process death; see
  [ADR 0007](../docs/adr/0007-drain-zone-sockets-before-lifecycle-shutdown.md).
- **`zoneclaim/`** — the latent **zone handoff admission gate**: compose
  `zoneclaim.New(prepared, privateClaimer)` with `zonesock.NewClaimedHub` to
  require a private durable claim before upgrading a socket. The prepared
  Agones watch supplies the exact sealed resource identity, canonical lease
  locator and attempt digest; player requests cannot choose that route.
  The gate rechecks the observation revision after the claim, including an
  invalidation followed by identical metadata. The hub refuses malformed
  upgrades before claiming and rechecks token expiry and cancellation before
  admission. Its default claim deadline is five seconds (maximum thirty).
  The injected claimant must honor its context, authenticate the workload,
  independently verify the token and conditionally claim the exact lease.
  Ambiguous or failed upgrades retain any committed claim for fenced
  session-end recovery. The zone command selects this composition only with
  `-private-claims`; `zonesock.NewHub` retains local token-only admission.
- **`claimrpc/`** — the inert **private HTTPS claim boundary** behind that gate
  ([ADR 0005](../docs/adr/0005-authenticate-private-zone-claims.md)). Explicitly
  compose `NewHandler(store, resources, config)` and `NewClient(endpoint, tls)`;
  construction starts no listener and registers no public Nakama RPC. A verified
  client certificate must identify the exact namespace and GameServer UID through
  `spiffe://<trust-domain>/zone/<namespace>/<gameserver-uid>`. The handler loads
  the opaque lease key, resolves its pinned GameServer and sealed envelope, and
  independently verifies the canonical allocation token and exact lease expiry.
  `nakamalease.LoadForClaim`/`ClaimByKey` preserve the existing schema and exact
  version race with no-show cleanup without receiving raw player or reservation
  IDs. Identical claims replay from durable state; a lost acknowledgement causes
  one read, and uncertain admission never releases a committed claim. Requests
  are strictly decoded and size/deadline bounded; failures contain no private
  details. The client requires verified mutual TLS and refuses redirects.
  Actual TLS and socket tests cover the storage transition and real resource
  adapter. Workload attestation/issuance, isolated keys, rotation, private listener
  deployment, production composition and fenced session recovery remain required
  before activation (#12, #569, #567).
- **`nakamalease.Store.EndSession`** — the inert, system-owned completion
  boundary ([ADR 0006](../docs/adr/0006-fence-ended-zone-sessions-before-cleanup.md)).
  A trusted caller must independently prove that the session ended and supply
  its original claimed version, claim stamp, opaque key, attempt digest,
  allocation and GameServer UID. The store atomically replaces the claim with
  the existing release barrier, verifies it durably, invokes exact-UID cleanup,
  then conditionally deletes only that barrier version. Lost acknowledgements
  get one readback; failures retain recovery state. `ReclaimExpired` resumes
  releasing records after restart without waiting for their old admission
  expiry. A session spans an allocation lifetime, not a socket connection.
  There is no endpoint, death detector or automatic caller; authenticated
  completion and production lifecycle integration remain #567/#569 work.
- **`agones/`** — the **Agones GameServer lifecycle**: what makes the zone
  binary deployable on the fleet. Agones's contract is hard — a GameServer that
  never calls `Ready` is never allocated, and one that stops calling `Health`
  is killed as unhealthy — so this package speaks exactly that contract through
  the official Agones Go SDK (the server's first dependency): Ready once the
  serving loop is up, Health on a fixed cadence, Shutdown on every exit path.
  Its sealed-admission path reads the GameServer identity while it is
  `Starting`, generates one 32-byte secret in memory, RSA-OAEP seals it to a
  projected public key, publishes the versioned envelope, key fingerprint and
  fingerprint-qualified Ready label, then waits for `WatchGameServer` to
  return those exact values. The command starts the identity-bound HMAC
  verifier and listener before calling `Ready`. A `Ready`, `Reserved`, or
  `Allocated` restart calls `Shutdown` without replacing metadata.
  It is **opt-in behind the `-agones` flag, default off** — flag off means no
  SDK dial at all; adding `-agones-admission-public-key <path>` selects sealed
  admission, while omitting it retains the environment-secret path for local
  socket exercises. The lifecycle never touches `sim/`, so no golden can move.
  An unreachable sidecar with the flag on fails loudly, never silently.
  Tests drive the real SDK client against an in-process fake sidecar
  (`agones/agonestest`), at package level and against the built binary in both
  flag states. The pod-shape contract leaves `serviceAccountName` unset so the
  Agones controller installs its official SDK identity and shadows that token
  only in the zone container; the sidecar retains its credential, the public
  wrapping key is a read-only ConfigMap projection, and no Kubernetes Secret
  volume is part of the shape.
- **`nakamastorage/`** — the primitives every Nakama-backed store is built on: the
  slice of the runtime storage surface a store depends on, the system owner private
  records live under, canonical JSON encoding of a document, subject-identity
  validation, strict object decoding, and the sanitising of a storage error so a
  caller learns about its own cancellation and nothing about the store. A new store
  calls through to it rather than carrying its own copy (#780).
- **`nakamainventory/`** — the private **inventory container**: one versioned,
  conflict-checked document of opaque item stacks per account, stored under the
  system owner and written only through the `playerstate` boundary so the
  container and its replay evidence commit together. It bounds stacks and counts
  so no write can mint an unbounded amount of anything, and every shipped schema
  stays readable through a ledgered golden. What an item *is* — loot tables,
  equipment slots, trade — is a later phase's concern, not the container's.
- **`nakamafriends/`** — the server-owned **friends boundary**, the first slice of
  the social tier (#476): `Invite`, `Remove`, `Block`, `Status` and `List` over
  Nakama's own friend graph. The acting player is always the verified session
  identity and the target is only ever another well-formed player, so a deputy
  cannot be pointed at someone else's graph; the edge transitions themselves stay
  Nakama's. Inviting a player you have blocked is an explicit refusal rather than
  Nakama's silent drop, reads come back in a closed five-state vocabulary, and a
  graph failure never carries Nakama's text. Stateless and inert until an RPC
  composes it; the package doc carries the details.
- **`nakamaauth/`** — the first **Nakama meta-tier seam**. Its session verifier
  presents a Nakama session to the generated gRPC `GetAccount` API as bearer
  metadata, and only Nakama's authenticated user ID crosses back into World at
  Ruin. Its default-off Google OIDC provisioner validates the ID token locally
  against the configured `GoogleClientID`, rejects unsafe/non-RS256 JWT shapes
  before entering the pinned validator, bounds token size before segment
  parsing, accepts only Google's issuer and a non-empty subject, and sends
  Nakama `AuthenticateEmail` a domain-separated opaque address plus a separately
  derived password. Both derive from the subject and server-only
  `NakamaIdentityKey`; the identifier Nakama may log cannot authenticate without
  the unlogged password. The raw Google credential therefore never reaches
  Nakama's credential-logging Google path, while the public Google subject
  cannot be guessed into Nakama credentials. After first-use account
  verification, an independently domain-separated HMAC key owns a strict,
  create-only mapping to the user ID in private, system-owned Nakama runtime
  storage. Later sign-ins resolve that immutable binding before touching
  Nakama's mutable email field, so ordinary email link/unlink operations cannot
  detach the Google identity or strand the original account; the production
  store then asks Nakama for that exact account and refuses a missing,
  mismatched, or disabled user, so the stable-ID fast path cannot bypass a ban.
  Both the email insert and binding write reconcile one concurrent winner
  without overwriting it, and neither the binding API nor its production store
  exposes an update or delete operation.
  `ProvisionerConfig.GoogleProvisioningEnabled` is false by default, and
  enabling it also requires `GoogleClientID`, a stable and backed-up
  `NakamaIdentityKey` of at least 32 bytes, `NakamaServerKey`, and a durable
  `GoogleBindingStore`; `NewNakamaGoogleBindingStore` is the production
  implementation over Nakama's authoritative runtime storage surface. The
  identity key and binding collection are durable identity roots: rotating,
  losing, deleting, or rewriting either requires an explicit account migration.
  Binding documents use a strict schema that rejects unknown, duplicate,
  missing, trailing, public, or client-writable data; schema 1 is permanently
  pinned by `nakamaauth/testdata/shipped_google_binding_versions.txt` and its
  matching golden. The complete identity-address contract—including the
  collection and exact HMAC-derived email, password and binding address—is
  pinned by `nakamaauth/testdata/golden_google_identity_address_v1.json`.
  CI compares those permanent fixtures against the base revision before this
  default-off writer can be composed and enabled.
  The provisioner uses the Nakama server key only for Nakama's
  Basic-authenticated account-creation RPC, then replaces it with the returned
  session bearer for account verification. Binding operations receive neither
  bearer nor server-key metadata. Every path fails closed on empty, malformed,
  corrupt, disabled, or unavailable responses, preserves only actionable
  transport status codes, and exposes no upstream credential, server key,
  binding key, user ID, or Nakama error text. Hermetic tests exercise the real
  generated gRPC client/server and authoritative-storage paths.
- **`agonesalloc/`** — the typed **Agones allocation API boundary**: it sends
  one current-format `AllocationRequest` through Agones's generated gRPC client,
  selecting only Ready GameServers whose fleet and admission-ready label match
  the configured wrapping-key fingerprint exactly. Reservation and attempt
  values enter GameServer labels only as full SHA-256-derived, label-safe
  correlation values; a versioned claim locator combines the private lease
  object ID with the attempt digest without exposing the caller's raw
  identifiers. A response is usable only when it names a valid GameServer,
  carries exactly one in-range configured TLS port, echoes the exact fleet,
  readiness, wrapping-key and claim metadata, and supplies a bounded canonical
  version-one admission envelope. The returned endpoint includes the validated
  fingerprint and sealed envelope so an allocated lease remains resolvable
  across wrapping-key rotation. Allocation refusals preserve the stable gRPC
  code without reflecting upstream text. The allocator's own answer that it
  allocated nothing — Agones's exact UnAllocated (empty pool) and Contention
  statuses — is reported as `ErrUnallocated`; a status that merely shares one of
  those codes, such as a transport size limit, is not. Hermetic tests exercise
  the real generated client/server path and build those answers through
  Agones's own converter.
- **`gameserverapi/`** — the least-privilege **Agones GameServer resource
  boundary** used by durable handoff reconciliation. Its Kubernetes seam
  exposes only namespaced `get`, `list`, and `delete`: no create, update, patch,
  watch, or access to another resource kind. Every read refuses an object
  outside the configured Fleet or attempt: an identity-pinned read also
  requires the exact UID, the name-keyed allocated read reports the observed
  UID for a durable digest to verify, and both require `Allocated` state and
  one named TLS status port, while the cleanup-side locate accepts any state
  and a missing port so a stale attempt can still delete what Agones has moved
  on from; exact-attempt listing uses the same shared full SHA-256 label
  contract as allocation and returns every match so duplicates stay explicit.
  Cleanup accepts only a complete identity and sends its UID as a Kubernetes
  deletion precondition, preventing stale cleanup from deleting a recreated
  GameServer. Returned metadata maps are detached snapshots. Hermetic tests
  drive the generated Agones fake client through zero, one, duplicate,
  changed-identity, and exact-UID paths.
- **`nakamalease/`** — the private **Nakama handoff lease store**: one
  server-owned object per SHA-256-derived user/reservation key owns the current
  allocation attempt, including its pre-provision staging intent, observer
  binding, per-allocation secret reference, no-show deadline and optional claim
  time. Global system ownership prevents players from pre-creating or replacing
  a lease; objects are also server-only
  (`PermissionRead: 0`, `PermissionWrite: 0`), use a strict versioned JSON
  schema, omit the raw user/reservation identifiers and admission-secret bytes,
  and expose only sanitized errors. The reader permanently accepts every
  ledgered schema-one through schema-four lifecycle shape, with base-anchored
  ledgers and complete goldens preventing a shipped shape from being rewritten
  or removed. Schema-four reads preserve the three-scalar allocator binding in
  all seven lifecycle shapes, including finalized records after dispatch flags
  are cleared. They remain read-only: fresh durable checks refuse every legacy
  mutation, cleanup, allocation and private claim path before external work.
  Schema-three writes add a durable `dispatched` point of no return
  and unique dispatch-call identity, while the existing durable `releasing`
  barrier atomically decides whether zone admission or external cleanup owns
  an attempt. A paginated private-collection sweep exact-version
  fences expired staging and allocated attempts before idempotent external
  cleanup, deletes only the fenced version, and preserves a dispatched staging
  attempt for exact reconciliation instead of guessing that an expired RPC did
  not commit. Nakama's unique-create marker and exact storage versions make
  create, dispatch, staging finalization, replacement, claim and release safe
  under retries and overlapping attempts; a stale attempt cannot overwrite,
  claim or delete the current owner. Hermetic
  race-enabled tests exercise Nakama's real runtime storage request, object and
  acknowledgement shapes.
- **`orphanreaper/`** — bounded orphan reconciliation over managed, Allocated
  GameServers and the real private lease store. A complete, consistently paginated
  Fleet scan precedes a complete lease scan. Every stored lease protects its
  attempt, including expired, dispatched and releasing records; the coordinator
  retains their cleanup authority. Only the same UID and attempt observed orphaned
  in consecutive complete sweeps after a grace period may be deleted. Cleanup
  rechecks state and metadata and carries UID plus resource-version preconditions;
  ambiguous outcomes are observed once and retried on a later sweep. Restart,
  missing observations and failed scans require fresh evidence. Reports contain
  counts only, and errors are sanitized. Construction performs no I/O; explicit
  `Run` provides startup and periodic sweeps under a per-sweep deadline. Defaults
  are a two-minute grace, thirty-second interval/deadline, and 100 pages of 100
  objects per store. The package remains inactive until Nakama composition (#569)
  starts it. See ADR 0002 for the ordering assumptions and operational bounds.
- **`handoff/`** — the transport-neutral **player handoff core**: it consumes
  `nakamaauth` rather than accepting a client-provided identity, gives only that
  verified user ID plus a caller-stable reservation key and server-generated
  attempt ID to an allocation boundary, validates the returned GameServer is
  under the configured managed DNS domain with a usable endpoint and observer
  binding, and mints the short-lived token with a per-allocation secret that
  only that zone receives. Every failed stage returns a zero handoff;
  post-allocation failures and ambiguous allocation errors conditionally
  reconcile the verified-user/key/attempt on a bounded cleanup context, while
  stale attempts cannot release a newer overlapping retry. Each allocation is
  an expiring no-show lease that its adapter must reclaim unless first valid
  zone admission claims it, and the nanosecond-precision token never outlives
  that lease. Retryable gRPC status codes survive without upstream text, and
  credentials never enter returned errors. Hermetic tests drive the real
  generated Nakama gRPC path through the service and then verify its token
  through the real zone verifier.
- **`admissionref/`** — the sealed-admission material boundary. A
  rotation-capable RSA keyring indexes retained unwrap keys by the canonical
  SubjectPublicKeyInfo fingerprint. It opens only a canonical version-1
  envelope whose OAEP label binds the namespace, GameServer name, UID and key,
  requires exactly 32 plaintext bytes, and returns isolated secret copies.
  The same boundary derives and verifies the durable DNS-safe reference that
  pins the key, UID digest, ciphertext digest and TLS port. Recovery refuses a
  changed identity, envelope, key or port through one sanitized error. The
  same derivation is exported key-free so a release path can prove an object
  still carries what a lease pinned. It is pure; `agonesresources/` owns the
  Agones and Kubernetes calls around it.
- **`handoffalloc/`** — the durable **handoff allocation coordinator**: it
  implements `handoff.Allocator` over the real `nakamalease` store and an
  injected GameServer-resource boundary. It persists a staging intent and an
  exact-version `dispatched` barrier with a unique call identity before the one
  permitted external allocation call. A lost or malformed barrier
  acknowledgement is re-read so only the caller whose identity committed may
  dispatch; then connection material returns only after the exact allocation
  and secret reference replace the intent durably. A replay, restart or
  concurrent loser reconciles only that attempt and never issues a second
  allocation call. Timeout, cancellation and other ambiguous outcomes retain
  the dispatched attempt in quarantine. The allocator's own answer that the one
  dispatch allocated nothing (`ErrUnallocated` — an empty pool) is terminal
  instead: the attempt is fenced as `releasing`, released by its attempt label,
  and its lease deleted, so ordinary capacity pressure answers the player with
  `ResourceExhausted` and a fresh attempt may follow rather than bricking the
  reservation. Only the dispatch can carry that answer; the same value from
  observation stays ambiguous. A transport retry with the same
  reservation adopts that durable attempt for observation-only reconciliation;
  a retry after finalization resolves the same unclaimed allocation. Reused
  and newly published allocations are retained on downstream response failure so
  overlapping callers cannot tear down a GameServer another caller received;
  its no-show lease is the sole bounded cleanup owner. Ambiguous post-dispatch
  errors carry the same non-destructive marker through the outer handoff service.
  This remains safe in either finalization order: an adopter or the original
  dispatcher may publish first, and neither response receives cleanup authority.
  Expiry cleanup cannot pass an unresolved quarantine without the later
  allocator-generation fence, and unverified outer cleanup cannot erase it. An
  expired attempt is atomically marked `releasing` before external cleanup so a
  concurrent zone claim cannot win after reclamation begins.
  Replacement and release retry from that barrier; once a concrete resource is
  observed, the complete fence-and-cleanup transaction uses a bounded context
  that survives caller cancellation. Its supervised expiry reconciler
  lists the private lease collection, automatically reclaims no-shows, and
  retries transient storage or resource cleanup failures without stopping the
  supervisor. This includes a crash that left only an attempt ID. Claimed and
  stale attempts remain untouched, external errors are sanitized, and raw
  admission-secret bytes never enter the lease. Its concrete adapter is
  `agonesresources/`; the default-off `nakamaruntime/` composition supervises
  its expiry loop and registers the resulting handoff service when enabled.
- **[`nakamaruntime/`](nakamaruntime/README.md)** — the opt-in `war_handoff`
  RPC plugin, built from `cmd/nakama`. It authenticates the server-provided
  session identity, composes the real allocator, resource adapter and lease
  store, and supervises no-show cleanup in its expiry loop, which the shutdown
  hook stops before closing dependencies. Its independent default-off private
  listener serves verified workload claims through the same store and resolver,
  with bounded connections and module-owned cancellation/drain (ADR 0009). Configuration,
  mutual TLS, retained unwrap keys, the single-player observer policy and
  deployment prerequisites are documented alongside the package.
- **`agonesresources/`** — the concrete **Agones GameServer resource adapter**
  behind the coordinator, composing `agonesalloc`, `gameserverapi` and
  `admissionref` the way [ADR
  0002](../docs/adr/0002-seal-zone-admission-secrets-before-readiness.md)
  prescribes. Provision first adopts any Allocated GameServer already carrying
  the exact attempt label, dispatches exactly one allocation otherwise, then
  waits within a bounded observation budget for exactly one attempt-labelled
  object named by the response, pins it by UID with an exact get, validates its
  Fleet, state, attempt label, ready label, key fingerprint, envelope and TLS
  port against the response, and opens the envelope into the durable
  `SecretRef`. An object sealed under a retained previous key keeps resolving
  and releasing across a rotation. Reconcile never dispatches: zero matches is the ambiguous
  outcome the coordinator quarantines, and more than one match releases every
  match by its own UID precondition and fails closed. Resolve gets the exact
  named GameServer and recomputes every reference component, refusing any
  changed UID, envelope, key, label, port or state. Release proves the attempt
  digest, UID digest and envelope digest before deleting with a UID
  precondition, leaves absence and a changed UID untouched, and discovers a
  staging lease by its attempt label alone. Observer binding is an injected
  policy the adapter does not own, and a handoff advertises
  `<node name>.<zone domain>` because certificates bind node names. An empty
  pool's allocator answer is reported as the coordinator's terminal
  `ErrUnallocated`. The allocator-generation fence ADR 0002 names as the other
  way to clear a dispatched-no-match quarantine is a separate authority that is
  not composed yet. Hermetic tests drive the real generated allocation gRPC path
  and the Agones fake clientset through success, replay, duplicates, an
  unobservable dispatch, a late commit, an empty pool, a response that
  disagrees with the object, caller cancellation, every changed reference
  component, and stale release.
  The handoff integration suite composes the real coordinator, lease store,
  allocation client, resource adapter and keyring over that same fake cluster
  and the shared Nakama storage fake. It checks durable finalization before
  returning connection material, restart without redispatch, recovery after a
  committed allocation loses its response, exact-UID expiry/replacement, an
  empty pool releasing its attempt and admitting the next one, the exact-UID
  deletion of a commit an unallocated answer hid, and
  cleanup across multiple storage pages. Stored records remain private and
  contain neither raw nor base64-encoded admission secrets.
- **`cmd/zone/`** — a runnable skeleton server. It boots the demo zone and either
  runs a fixed number of deterministic ticks (printing the state hash) or drives
  the loop from the wall clock. With `-replicate` it also runs the full
  replication pipeline a transport will carry — per-tick tracker delta →
  wire-encode → decode → verify — and prints the payload sizes (the baseline for
  future bandwidth evidence). With `-agones` (`-listen` only — Ready must
  mean a connectable endpoint, and only `-listen` opens one) it registers
  with the local Agones sidecar for its lifetime, so the shape a fleet
  GameServer runs is `-listen` + `-agones`. Supplying
  `-agones-admission-public-key` makes the observed GameServer name the
  allocation ID and removes the local environment secret from that path.
  `-private-claims` additionally requires the private durable claim before any
  upgrade. It is experimental and default-off; see the configuration below.

```sh
cd server
go run ./cmd/zone                     # 600 deterministic ticks, then the state hash
go run ./cmd/zone -ticks 1800         # a different fixed count
go run ./cmd/zone -realtime -duration 3s   # drive the fixed loop from real time
go run ./cmd/zone -replicate 1        # also wire-encode observer 1's delta stream
go run ./cmd/zone -allocation-id local-zone -listen :8443 -tls-cert cert.pem -tls-key key.pem -agones
go run ./cmd/zone -listen :8443 -tls-cert cert.pem -tls-key key.pem -agones \
  -agones-admission-public-key /var/run/world-at-ruin/admission/public.pem
```

## Opt-in collision with ruins

Part of #1463. The current zone knows its outer bounds and other actors.
To make it stop a capsule at stone too, pass the operator option
`-ruin-footprints ../client/registries/ruin_footprints.json` from `server/`.
The default is empty and reads no file. An explicit missing or invalid layout
fails startup. Supply the same file to the server and game for a trial.
Wire v3 does not negotiate geometry, speed, radius or hold time.

Build the zone image from the repository root with `docker build -f server/Dockerfile .`.
The image includes the game's layout at `/ruin_footprints.json`, which the deployed trial zone
loads on startup. A client with an older layout may see the server pull its character back at a
stone it can walk through locally.

### Where the solids come from

[WorldGen](../client/scripts/world_gen.gd) places 44 ruin sites from seed
1409 and builds the Wardens' Shrine. Local physics uses convex colliders
for standing and fallen columns, rubble, the seven shrine stones and the hearth.
The broken walls use triangle meshes. The [bake](../client/tools/ruin_footprints.gd)
instantiates that world, visits the shrine first, then sites and bodies in
construction order. It reads enabled collision children in world space,
including offsets inside fallen columns. For a wall, it merges touching
courses in local X before transforming each solid run. Taking one hull over
the whole wall would seal the openings.

Format 1 stores the seed and 200 counterclockwise convex rings of integer
`[x, z]` pairs in millimetres. Round before taking the hull, start at the least
pair and close implicitly. These are ground-plane projections. A leaning
stone blocks its projected extent, and jumping does not clear low rubble.
Terrain, vertical clearance and dynamic actor prediction remain separate.

### Contact order and cost

The zone builds a 4 m grid once. Each sweep visits cells in increasing X
then Z and polygons in file order. Repeated candidates only affect min/max.
A sweep covering more than 64 cells visits the complete list once. Clamp to
bounds, sweep X, then sweep Z at the resolved X. The forbidden interval on
each axis comes from parallel edge offsets and circular vertex arcs, rounded
outward to whole millimetres. Touching is legal. The free component of a
diagonal step can slide along the stone. Separation pushes use the same test.

A centre already inside stone spends that tick escaping along the nearest
clear cardinal ray in bounds. Ties prefer −X, +X, −Z, +Z. Overlapping solids
extend the search. If every ray is blocked the centre stays put.

Run from the repository root with the pinned Godot 4.8 and Go 1.27.5.
Regenerate the registry only when the authored layout changes. The test
rebuilds it in memory and checks the exact bytes.

```sh
godot --headless --editor --quit --path client
godot --headless --path client --script res://tools/ruin_footprints.gd
./tools/run-client-test.sh ruin_footprints_test
go -C server run ./cmd/groundgoldens -ruins ../client/registries/ruin_footprints.json > client/tests/data/ruin_step_goldens.json
go -C server test -race -count=1 ./cmd/zone ./sim ./zonesock ./internal/groundgoldens
GOMAXPROCS=1 go -C server test -run '^$' -bench '^BenchmarkRuinTick$' -benchmem -benchtime=1s -count=3 ./sim
```

The benchmark restores the same contacts on every tick for 4,096 moving
capsules, the largest existing separation workload. Compare the default,
the shipped layout and nine extra distant copies. The 30 Hz budget is
33.33 ms for a tick. This measures a full simulation step with position
restoration and excludes network and rendering costs.

## Opt-in private claiming

`-private-claims` joins the sealed SDK observation with the private mutual-TLS
claim service. It requires `-listen`, TLS serving, `-agones`, the wrapping public
key and all four claim settings. It refuses plaintext serving and developer token
minting. Without the flag, the claim settings are ignored: no claim credential
file is read and no private client is constructed.

```sh
go run ./cmd/zone -listen :8443 -tls-cert zone.pem -tls-key zone-key.pem -agones \
  -agones-admission-public-key wrapping-public.pem -private-claims \
  -claim-url https://claims.example/v1/claim -claim-ca claim-service-ca.pem \
  -claim-cert workload.pem -claim-key workload-key.pem
```

The service root authenticates the configured endpoint hostname; the separate
client certificate identifies `spiffe://<trust-domain>/zone/<namespace>/<uid>`
to the private handler. Each material file is limited to 1 MiB. Missing, malformed,
expired or unsuitable client credentials fail before SDK access or readiness.
Certificates are loaded at startup; credential rotation requires a controlled
process replacement under the sealed-admission restart contract.

Only the exact GameServer's observed locator can route a claim. Missing metadata,
changed observations and failed private requests refuse the player with a generic
admission error. Requests have a five-second deadline and do not follow redirects.
A failed upgrade never releases a possibly committed lease. Shutdown first drains
socket/admission work and then retires idle private transport connections.

This option is available for integration testing. Production activation still
requires private listener deployment, workload credential issuance, fenced
session-end/restart recovery and cluster acceptance under #567/#569. It supplies
no allocator-generation fence. See
[ADR 0008](../docs/adr/0008-compose-private-claims-in-the-zone-command.md).

## What is deliberately not here yet

Later children of the server-foundation epic
([#4](https://github.com/devantler-tech/world-at-ruin/issues/4), the first child
of the Phase 1 epic [#8](https://github.com/devantler-tech/world-at-ruin/issues/8)):
the allocator-generation fence supervisor of
[ADR 0002](../docs/adr/0002-seal-zone-admission-secrets-before-readiness.md),
production composition of the private zone claim endpoint and fenced session-end recovery,
the client entry point that enables Google account
provisioning, the party and chat half of the Nakama social surface, default-on
client prediction (running ahead by the round trip, collision parity and the
zone's movement settings on the wire), real navmesh geometry, and Postgres/CNPG
persistence. Zone boot already generates, publishes and observes the sealed
envelope, and the concrete resource adapter validates, unwraps and recovers it;
the fence, private claim listener composition and platform deployment of the
default-off Nakama composition remain outstanding. The zone's observed-locator
claim gate and authenticated HTTPS boundary are available for that integration.
The tick core, socket, client replica store, Agones lifecycle,
default-off Nakama account provisioning and session verification, friends
boundary, allocation API boundary, GameServer resource boundary, private lease
store, concrete Agones resource adapter, durable handoff coordinator and fail-closed
handoff core are in place; later slices build on those tested seams instead of
creating a parallel meta service.

## Pinned allocator peer transport

`allocatorpeer` is an opt-in library with no production caller. It binds a
complete private generation to one selected Pod UID, independently trusted
server name and server key. Complete discovery chooses a deterministic literal
socket, and the generation and discovery are checked again after TLS readiness.
Only that socket is dialed. The generated allocation API still passes through
the existing pool, correlation and admission-response validation.

The constructor accepts bounded static root/certificate/key DER bytes and owns
their parsed copies. Normal TLS 1.3 chain and hostname verification precedes
the selected server SPKI check. Caller callbacks, DNS routing, proxies,
service-config changes and alternate endpoint/member fallback are absent.

Run `go -C server test -race -count=1 -timeout 2m ./allocatorpeer` from the
repository root. The native proof composes the generation store, namespaced
HTTPS discovery and a real mutual-TLS generated Allocate service. The API
server and storage backend are hermetic fixtures; no deployed provider is
claimed. Every post-invocation failure remains uncertain, including an
empty-pool answer, malformed response, cancellation or lost response.

Bindings are observations. They do not authorize native commit fencing,
quarantine release or durable incarnation recovery. Configured retries are
disabled and the zero replay buffer commits this pinned unary request before
reading its response. Native connection loss after an effect causes one uncertain
return and no repeated handler, with the listener still available for reconnection.
Transparent retries can occur during stream creation before request DATA; this
does not guarantee at-most-once execution across separate operations or restarts.
See [ADR 0018](../docs/adr/0018-observe-pinned-generations-before-authenticated-allocator-calls.md).
Production commit-boundary work in #793 and provider evaluation in #569 remain
open. No persisted schema, collection, writer or runtime activation changes.

## Validate

```sh
cd server
gofmt -l .            # must print nothing
go vet ./...
go test -race ./...   # includes the tick-determinism and golden-hash tests
go build ./...
```

CI runs exactly this in the `Server CI (Go)` job, aggregated into the
`CI - Required Checks` gate.

## Product-law notes

- **Determinism is enforced, not hoped for.** The two-world determinism test and
  the cross-platform golden hash fail the build the moment a change makes the
  simulation diverge. Changing the golden is a deliberate, reviewed act.
- **Forward-only by construction.** Simulation units are integers and the tick
  rate is a constant; there is no wall-clock or unseeded randomness in the
  authoritative path, so a build's behaviour is fully attributable to its code.

The explicitly experimental [native Nakama acceptance bundle](nakamaruntime/README.md#experimental-native-nakama-acceptance)
builds and loads the actual plugin against disposable PostgreSQL. Its separate
locked graph and native amd64/arm64 CI establish source behavior; production
activation remains separately gated.
