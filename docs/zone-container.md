# Zone server container

`ghcr.io/devantler-tech/world-at-ruin/zone:vX.Y.Z` contains the exact released
zone source for Linux amd64 and arm64. The **Zone server CD** workflow signs the
multiarchitecture digest and records it in its summary. Pin that digest when
deploying; there is deliberately no mutable `latest` deployment channel.

The default invocation performs 600 deterministic ticks, prints the committed
state hash and exits. No socket opens. A listening trial explicitly supplies
`-listen`, `-allocation-id`, `-tls-cert` and `-tls-key`, with a hex admission
secret of at least 32 decoded bytes supplied through `WAR_ZONE_ADMISSION_SECRET`.
Mount certificates read-only. Keep the root filesystem read-only, all Linux
capabilities dropped and privilege escalation disabled. The process runs as
65532:65532, so mounted files must be readable by that identity.

This developer admission configuration is for the **owner-only integration
trial**, not production player allocation. The running scenario contains three
scripted walkers. The released client can receive their replicas; its movement
still remains local. There are no server accounts or persisted player rewards.
Agones and Nakama production activation remain subject to #566, #567 and #569.

`/zoneprobe` is a read-only connection check (see its
[instructions](../server/cmd/zoneprobe/README.md)). CI tests the actual container
on both architectures. A deployment readback must additionally exercise the
real running service and released client; image tests alone do not prove a
platform trial is reachable.

The signed `zone-manifests` artifact contains the private trial's restricted
Deployment, service and tenant-owned admission-secret seed/readback. The listener
validates its certificate before startup and loads current mounted TLS material
for each new handshake. Missing, mismatched or out-of-window certificates fail
closed without falling back to an old pair; session resumption cannot bypass
that check. The trial runs until normal pod termination instead of interrupting
connections on an hourly certificate-refresh timer. Explicit `-duration` still
bounds command-line exercises. Token minting remains short-lived, and normal
deployment restarts never affect player saves.

Server CD publishes the `deploy/` tree as a signed artifact. It pins the
Deployment image digest in `deploy/base/deployment.yaml`. `deploy/prod` adds
the disruption budget and the admission secret. Platform reconciles the
artifact root, which renders exactly `deploy/prod`.

A new version starts before the old one stops, and must stay ready for 30
seconds first. If it cannot start, for example because its image cannot be
downloaded, or crashes within that time, the update leaves the old one running.
This covers updates only: the platform can still stop the old server for other
reasons, such as moving it to another machine. Two servers may overlap for a
short time, which is safe only while the server saves nothing. The namespace
quota must have room for both.

The host must install a namespace-wide default-deny policy for both ingress and
egress before enabling the trial. Standard Kubernetes NetworkPolicy resources
are host-owned and must not be included in the tenant bundle; the tenant's
reconciliation identity has read access only. The trial needs no application
network allowance: access uses the authenticated operator tunnel. Removing a
tenant policy does not remove the host's isolation requirement.

Readiness and liveness complete a verified TLS handshake using the public trust
roots bundled in the image. They derive the expected DNS identity from the
mounted leaf certificate, without treating that certificate as a trust root.
The 1.5 second internal deadline includes clean TLS shutdown and stays within
the two second kubelet timeout. These token-free checks assess the listener;
the authenticated stream probe separately proves advancing simulation state.

Validate the complete rendered bundle, including nested Kustomizations, with
`go -C server run ../tools/deploy-manifests/main.go ../deploy` (requires Go and
`kubectl`). CI checks the root and production renders and exercises injected nested policies,
List expansion, and malformed or empty output through the same validator.
This checks the host-owned network boundary and both TLS-only health commands
with their deadline ordering; the hosting platform separately
verifies the full set of permissions needed to reconcile every rendered kind.

The server publisher is independent of the client asset release. A failed server
publication is a delivery failure requiring repair; it does not silently change
or remove an already published client asset. The server is not deployed merely
because its image exists. Trial registration, access and live verification are
tracked in #927.
