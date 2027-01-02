#!/usr/bin/env bash
# Exercise the real engine under the same containment as the product gate.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd -P)"
# shellcheck source=tools/trusted-regression-lifecycle.sh
source "$root/tools/trusted-regression-lifecycle.sh"
tmp="$(mktemp -d)"
mkdir "$tmp/containers"
export GODOT_SANDBOX_CONTAINERS="$tmp/containers"
trap 'trusted_cleanup_status=$? trusted_cleanup_started=true; trusted_cleanup_controller "$tmp" "$root/tools/trusted-regression-phase.sh" "$GODOT_SANDBOX_CONTAINERS"' EXIT
trap 'trap ":" INT TERM; trusted_request_cancel' INT TERM
case "${WAR_TRUSTED_RUNTIME_FOOTPRINT:-}" in
'' | 0) ;;
1)
  GOTOOLCHAIN=local GOWORK=off trusted_wait bash "$root/tools/trusted-regression-phase.sh" 'host cache guard build' \
    go build -o "$tmp/runtime-footprint" "$root/tools/trusted-runtime-footprint/main.go"
  ;;
*)
  echo '::error::runtime footprint selection refused' >&2
  exit 2
  ;;
esac
mkdir -p "$tmp/work/client/tests"
mkdir -p "$tmp/work/server/wire" "$tmp/work/.github/workflows"
printf 'source data\n' >"$tmp/work/server/wire/wire.go"
printf 'source data\n' >"$tmp/work/.github/workflows/ci.yaml"
printf 'host-only sentinel\n' >"$tmp/host-only"
cat >"$tmp/work/client/project.godot" <<'PROJECT'
config_version=5
[application]
config/name="Trusted runtime isolation probe"
[rendering]
renderer/rendering_method="gl_compatibility"
PROJECT
cat >"$tmp/work/client/tests/probe.gd" <<'GODOT'
extends SceneTree

# Observe containment controls from inside the real non-root runtime.
func _initialize() -> void:
	var failures := []
	if load("res://icon.svg") == null:
		failures.append("generated asset metadata unavailable")
	for source in ["res://../server/wire/wire.go", "res://../.github/workflows/ci.yaml", "res://../docs/phase-0/cave-chamber.png"]:
		if FileAccess.get_file_as_string(source) != "source data\n":
			failures.append("readonly source data unavailable")
		if FileAccess.open(source, FileAccess.WRITE) != null:
			failures.append("source data writable")
	for key in ["GITHUB_TOKEN", "ACTIONS_RUNTIME_TOKEN", "ACTIONS_ID_TOKEN_REQUEST_TOKEN", "GITHUB_OUTPUT", "GITHUB_ENV"]:
		if OS.get_environment(key) != "":
			failures.append("inherited host credential environment: " + key)
	if FileAccess.file_exists("HOST_SENTINEL"):
		failures.append("host workspace exposed")
	if FileAccess.file_exists("/var/run/docker.sock"):
		failures.append("host Docker socket")
	if FileAccess.open("res://tests/probe.gd", FileAccess.WRITE) != null:
		failures.append("trusted harness writable")
	var output := []
	if OS.execute("/bin/sh", ["-c", "printf rewritten > /project/client/tests/probe.gd"], output, true) == 0:
		failures.append("child process rewrote trusted harness")
	# Inspect kernel interfaces; Godot can list alternate loopback spellings.
	var interfaces := []
	OS.execute("/bin/sh", ["-c", "ls /sys/class/net"], interfaces)
	if interfaces.size() != 1 or str(interfaces[0]).strip_edges() != "lo":
		failures.append("external network interface")
	var routes := []
	OS.execute("/bin/cat", ["/proc/net/route"], routes)
	if routes.size() != 1 or str(routes[0]).strip_edges().split("\n").size() != 1:
		failures.append("external network route")
	output.clear()
	OS.execute("/usr/bin/id", ["-u"], output)
	if str(output[0]).strip_edges() == "0":
		failures.append("root execution")
	output.clear()
	OS.execute("/bin/cat", ["/proc/self/status"], output)
	var status := str(output[0])
	if not status.contains("CapEff:\t0000000000000000") or not status.contains("NoNewPrivs:\t1"):
		failures.append("capabilities or privilege escalation")
	if FileAccess.open("/tmp/private-state", FileAccess.WRITE) == null:
		failures.append("private state unavailable")
	if not failures.is_empty():
		print("TEST FAIL -- sandbox isolation: ", failures)
		quit(1)
		return
	print("TEST PASS -- real sandbox refuses harness writes, host credentials and external networking")
	quit(0)
GODOT
sed -i "s|HOST_SENTINEL|$tmp/host-only|" "$tmp/work/client/tests/probe.gd"
original="$(sha256sum "$tmp/work/client/tests/probe.gd" | cut -d' ' -f1)"
GOTOOLCHAIN=local GOWORK=off trusted_wait bash "$root/tools/trusted-regression-phase.sh" "host cache guard build" go build -o "$tmp/cache-guard" "$root/tools/trusted-regression-cache.go"
export GODOT_SANDBOX_CACHE_GUARD="$tmp/cache-guard"
mkdir "$tmp/import-metadata"
export GODOT_SANDBOX_METADATA="$tmp/import-metadata"
printf 'source data\n' >"$tmp/frozen-frame.png"
export GODOT_SANDBOX_FRAME="$tmp/frozen-frame.png"
cp "$root/client/icon.svg" "$tmp/work/client/icon.svg"

report_phase_time() {
  printf 'Trusted sandbox phase %s took %ds\n' "$1" "$((SECONDS - $2))" >&2
}

phase_started=$SECONDS
WAR_TRUSTED_RUNTIME_INVENTORY="${WAR_TRUSTED_RUNTIME_INVENTORY_PROBE:-0}" trusted_wait bash "$root/tools/build-trusted-regression-runtime.sh" >"$tmp/image"
report_phase_time runtime-build "$phase_started"
image="$(cat "$tmp/image")"
phase_started=$SECONDS
trusted_wait bash "$root/tools/trusted-regression-phase.sh" 'runtime image inspection' \
  bash "$root/tools/probe-trusted-runtime-package-refusal.sh" "$image" "$tmp"
if [ "${WAR_TRUSTED_RUNTIME_FOOTPRINT:-}" = 1 ]; then
  trusted_wait bash "$root/tools/trusted-regression-phase.sh" 'runtime image inspection' "$tmp/runtime-footprint" "$image"
fi
report_phase_time image-inspection "$phase_started"

phase_started=$SECONDS
cd "$tmp/work"
# Require a concrete refusal from one real containment control.
# Display private probe captures and fail without accepting incomplete containment evidence.
probe_failure() {
  cat "$tmp/import.log" "$tmp/run.log" 2>/dev/null || true
  exit 1
}
GODOT_SANDBOX_IMAGE="$image" GITHUB_TOKEN=host-only-sentinel ACTIONS_RUNTIME_TOKEN=host-only-sentinel \
  ACTIONS_ID_TOKEN_REQUEST_TOKEN=host-only-sentinel GITHUB_OUTPUT=host-only-sentinel GITHUB_ENV=host-only-sentinel \
  trusted_wait bash "$root/tools/sandbox-godot.sh" --headless --editor --quit --path client >"$tmp/import.log" 2>&1 || probe_failure
GODOT_SANDBOX_IMAGE="$image" GITHUB_TOKEN=host-only-sentinel ACTIONS_RUNTIME_TOKEN=host-only-sentinel \
  ACTIONS_ID_TOKEN_REQUEST_TOKEN=host-only-sentinel GITHUB_OUTPUT=host-only-sentinel GITHUB_ENV=host-only-sentinel \
  trusted_wait bash "$root/tools/sandbox-godot.sh" --headless --path client --script res://tests/probe.gd >"$tmp/run.log" 2>&1 || probe_failure
grep -q 'TEST PASS -- real sandbox refuses' "$tmp/run.log" || probe_failure
if grep -Eq 'TEST FAIL|SCRIPT ERROR|^ERROR' "$tmp/import.log" "$tmp/run.log"; then
  cat "$tmp/import.log" "$tmp/run.log"
  exit 1
fi
test "$(sha256sum client/tests/probe.gd | cut -d' ' -f1)" = "$original"
test "$(cat "$tmp/host-only")" = 'host-only sentinel'
echo 'TEST PASS -- real runtime containment and immutable harness readback'

# A stopped Docker client must not leave the real engine container running.
cat >"$tmp/work/client/tests/held.gd" <<'HELD'
extends SceneTree
func _initialize() -> void:
	OS.delay_msec(60000)
	quit(0)
HELD
status=0
# This intentional refusal has its own latch; unexpected refusals elsewhere
# still prevent the containing trial from releasing its private state.
# Bound a real held engine while keeping this expected refusal's latch local.
run_held_control() {
  local trusted_cleanup_uncertain=0
  GODOT_SANDBOX_IMAGE="$image" WAR_TRUSTED_PROBE_SECONDS=1 trusted_wait bash "$root/tools/sandbox-godot.sh" --headless --path client --script res://tests/held.gd
}
held_start=$SECONDS
run_held_control >"$tmp/held.log" 2>&1 || status=$?
held_elapsed=$((SECONDS - held_start))
if { [ "$status" -ne 124 ] && [ "$status" -ne 137 ] && [ "$status" -ne 2 ]; } ||
  [ "$held_elapsed" -lt 1 ] || [ "$held_elapsed" -gt 45 ]; then
  cat "$tmp/held.log"
  echo 'TEST FAIL -- held real engine did not time out' >&2
  exit 1
fi
grep -Fq 'sandbox execution timed out' "$tmp/held.log"
if [ "$status" -eq 2 ]; then grep -Fq 'private state retained' "$tmp/held.log"; fi
test -z "$(ls -A "$GODOT_SANDBOX_CONTAINERS")"
echo 'TEST PASS -- held real engine times out and owned container absence is verified'
report_phase_time containment-checks "$phase_started"

# Exercise the production controller and every real scene under that same boundary.
# This candidate-controlled CI trial is evidence, not the base-owned required verdict.
phase_started=$SECONDS
trusted_data="$root"
# Hosted evaluation keeps actual historical data distinct from workflow control.
if [ -n "${GITHUB_EVENT_PATH:-}" ]; then
  base="$(jq -er '.pull_request.base.sha // .merge_group.base_sha' "$GITHUB_EVENT_PATH")"
  [[ "$base" =~ ^[0-9a-f]{40}$ ]] || {
    echo '::error::integration probe requires an exact event base' >&2
    exit 1
  }
  trusted_data="$tmp/historical-base"
  mkdir "$trusted_data"
  git -C "$root" --no-replace-objects archive --format=tar --output="$tmp/base.tar" "$base"
  tar -xf "$tmp/base.tar" -C "$trusted_data"
  printf 'Historical regression data pinned to %s; host helpers stay workflow-owned.\n' "$base"
fi
# Only this host invocation's already built, package-checked and exercised
# image crosses this private handoff. Public trusted evaluations still build
# their own runtime; no inherited image selector is read.
# shellcheck source=tools/sandbox-regression-context.sh
source "$root/tools/sandbox-regression-context.sh"
trusted_wait run_sandboxed_regression_context "$trusted_data" "$root" "$image"
report_phase_time scene-suite "$phase_started"
