#!/usr/bin/env bash
# Own only the disposable containers/network created by this explicit trial.
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 || $2 != --experimental || -z $1 || ${3:-} != '' && ${3:-} != --issued && ${3:-} != --spire ]]; then
  echo 'usage: smoke-nakama-native.sh <local-image> --experimental [--issued|--spire]' >&2
  exit 2
fi
image=$1
issued=${3:-}
workers=${WAR_NATIVE_WORKERS-1}
if [[ ($workers != 1 && $workers != 4) || ($workers == 4 && $issued == --spire) ]]; then
  echo 'native workers must be 1 or 4; issued-SPIRE requires 1' >&2
  exit 2
fi
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
source "$root/tools/nakama-native-scenarios.sh"
native_scenarios "$issued"
state=$(mktemp -d)
network="war-nakama-native-$$-$(basename "$state")"
postgres_id=""
trial_id=""
network_id=""
shard_pid=""
parallel_complete=0
verdict=""
cleanup() {
  local rc=$? remaining receipt
  trap - EXIT INT TERM
  if [[ -n $shard_pid ]]; then
    kill -TERM "$shard_pid" 2>/dev/null || true
    wait "$shard_pid" 2>/dev/null || true
    rc=1
  fi
  if [[ $issued == --spire || $workers == 4 ]]; then
    for owned in "$trial_id" "$postgres_id"; do
      if [[ -z $owned ]]; then continue; fi
      if ! docker rm -f "$owned" >/dev/null 2>&1; then
        echo 'owned issued native container retirement failed; preserving diagnostics' >&2
        rc=1
      elif ! remaining=$(docker container ls --all --filter "id=$owned" --format '{{.ID}}') || [[ -n $remaining ]]; then
        echo 'owned issued native container absence unverified; preserving diagnostics' >&2
        rc=1
      fi
    done
    if [[ $workers == 4 ]]; then
      if [[ -n $network_id ]]; then
        if ! docker network rm "$network_id" >/dev/null 2>&1; then
          rc=1
        elif ! remaining=$(docker network ls --filter "id=$network_id" --format '{{.ID}}') || [[ -n $remaining ]]; then rc=1; fi
      fi
      if [[ $rc == 0 && $parallel_complete != 1 ]]; then rc=1; fi
      if [[ $rc == 0 ]]; then
        if [[ ! -f $state/parallel-pending.json || -L $state/parallel-pending.json ]] ||
          ! receipt=$(jq -ce 'select(.complete == true and .workers == 4)' "$state/parallel-pending.json"); then rc=1; fi
      fi
    elif ! docker network rm "$network" >/dev/null 2>&1; then rc=1; fi
    if [[ $rc == 0 ]]; then
      if ! rm -rf "$state"; then
        rc=1
      elif [[ $workers == 4 ]]; then printf 'NATIVE WORKER RECEIPT: %s\n%s\n' "$receipt" "$verdict"; fi
    fi
    exit "$rc"
  fi
  if [[ -n "$trial_id" ]]; then docker rm -f "$trial_id" >/dev/null 2>&1 || true; fi
  if [[ -n "$postgres_id" ]]; then docker rm -f "$postgres_id" >/dev/null 2>&1 || true; fi
  docker network rm "$network" >/dev/null 2>&1 || true
  rm -rf "$state"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if [[ $workers == 4 ]]; then
  image=$(docker image inspect --format '{{.Id}}' "$image")
  [[ $image =~ ^sha256:[a-f0-9]{64}$ ]] || exit 1
fi
user=$(docker image inspect --format '{{.Config.User}}' "$image")
if [[ "$user" != 10001:10001 ]]; then
  echo 'native trial image must use its non-root identity' >&2
  exit 1
fi
if docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges:true \
  --pids-limit 64 --memory 512m "$image" >"$state/default.log" 2>&1; then
  refused=0
else
  refused=$?
fi
if [[ "$refused" != 2 ]] || ! grep -q 'native trial requires Linux, explicit opt-in' "$state/default.log"; then
  echo 'native trial default invocation did not refuse missing opt-in' >&2
  exit 1
fi
postgres_image='ghcr.io/cloudnative-pg/postgresql@sha256:78c4fdf165e8ffb1b5b7a7fc6b22b3cf37890a338b4c1c8c4d913896129a86da'
if ! docker image inspect --format '{{.Id}}' "$postgres_image" >/dev/null 2>&1; then
  for attempt in 1 2 3; do
    if docker pull "$postgres_image" >/dev/null; then break; fi
    if [[ "$attempt" == 3 ]]; then
      echo 'could not pull the pinned disposable PostgreSQL image' >&2
      exit 1
    fi
    sleep "$((attempt * 2))"
  done
fi
if [[ $workers == 4 ]]; then
  network_id=$(docker network create --internal "$network")
  [[ $network_id =~ ^[a-f0-9]{64}$ ]] || exit 1
else
  docker network create --internal "$network" >/dev/null
fi
# These credentials exist only inside this unpublished, disposable fixture.
WAR_NATIVE_DB_PASSWORD=$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')
if [[ ${#WAR_NATIVE_DB_PASSWORD} != 64 ]]; then
  echo 'disposable database credential generation failed' >&2
  exit 1
fi
export WAR_NATIVE_DB_PASSWORD
postgres_id=$(docker run -d --network "$network" --network-alias postgres \
  --pull=never --cap-drop ALL --security-opt no-new-privileges:true --pids-limit 128 --memory 1g --cpus 2 \
  -e WAR_NATIVE_DB_PASSWORD "$postgres_image" \
  bash -ec 'printf "%s" "$WAR_NATIVE_DB_PASSWORD" > /tmp/pw; initdb -D /tmp/war-native-pg -U war_native_trial --encoding=UTF8 --pwfile=/tmp/pw --auth-host=scram-sha-256 >/dev/null; printf "host all all all scram-sha-256\n" >> /tmp/war-native-pg/pg_hba.conf; exec postgres -D /tmp/war-native-pg -c listen_addresses=*')
ready=false
for ((attempt = 1; attempt <= 30; attempt++)); do
  if docker exec "$postgres_id" pg_isready -U war_native_trial >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 1
done
if [[ "$ready" != true ]]; then
  echo 'disposable native database did not become ready' >&2
  exit 1
fi
if [[ $workers == 4 ]]; then
  printf '%s\n' "${scenarios[@]}" >"$state/expected"
  bash "$root/tools/run-nakama-native-shards.sh" "$image" "$network" "$state" "$issued" &
  shard_pid=$!
  if wait "$shard_pid"; then shard_pid=''; else
    shard_result=$?
    shard_pid=''
    exit "$shard_result"
  fi
else
  # Sixteen minutes bounds all 41 mandatory scenarios, including the thirteen
  # two-target recovery cuts, fifteen complete-proof publication cuts and two
  # additional restarted 45-second expiry controls after exact zone death, plus
  # one bounded suspension/watch-loss/resumed-movement control. The nineteen
  # original-custody reader faults each start two independent refusing readers;
  # the complete arm64 suite now exceeds the former fourteen-minute budget.
  # Individual RPC, stage and process limits stay fixed;
  # the suite-level budget includes their actual native startup/cleanup work.
  profile_args=()
  if [[ $issued == --spire ]]; then
    profile_args=(--user 0:0 --cap-add SETUID --cap-add SETGID --cap-add KILL)
    test_args=('-test.run=^TestNativeIssued(SPIRE|OriginalClaimCustody)$' -test.timeout=6m)
  else
    test_args=(-test.timeout=16m)
  fi
  trial_id=$(docker create --network "$network" --read-only --cap-drop ALL \
    --security-opt no-new-privileges:true --pids-limit 256 --memory 2g --cpus 2 \
    "${profile_args[@]}" \
    --tmpfs /tmp:rw,nosuid,nodev,size=256m,mode=1777 \
    --tmpfs /var/run/secrets/kubernetes.io/serviceaccount:rw,nosuid,nodev,size=1m,uid=10001,gid=10001,mode=0700 \
    -e WAR_NATIVE_DB_PASSWORD "$image" -war-experimental -war-bundle=/out/bundle \
    -war-postgres=postgres:5432 -war-zone=/out/zone -test.v "${test_args[@]}")
  docker start -a "$trial_id" | tee "$state/trial.log"
  exit_code=$(docker inspect --format '{{.State.ExitCode}}' "$trial_id")
  if [[ "$exit_code" != 0 ]] || ! grep -q '^PASS$' "$state/trial.log"; then
    echo 'native Nakama acceptance did not produce a complete passing verdict' >&2
    exit 1
  fi
fi
if [[ $issued == --spire ]]; then
  if [[ $(grep -c '^--- PASS: Test' "$state/trial.log") != 2 ]] ||
    ! grep -q '^--- PASS: TestNativeIssuedSPIRE (' "$state/trial.log" ||
    ! grep -q '^--- PASS: TestNativeIssuedOriginalClaimCustody (' "$state/trial.log" ||
    ! grep -q '^ISSUED SPIRE NATIVE PASS:' "$state/trial.log"; then
    echo 'issued SPIRE native acceptance lacks its complete combined verdict' >&2
    exit 1
  fi
  for cut in complete lost-enrollment-ack cancel-enrollment-ack lost-receipt changed-binding lost-custody-ack cancel-custody-ack source-death lost-pins; do
    if [[ $(grep -c "ISSUED ORIGINAL CUSTODY PASS: cut=$cut " "$state/trial.log") != 1 ]]; then
      echo "issued original custody acceptance lacks complete cut: $cut" >&2
      exit 1
    fi
  done
  echo 'NAKAMA ISSUED SPIRE PASS: real issuance and native private claim; disposable PostgreSQL; separate controller profile'
  exit 0
fi
if [[ $issued == --issued ]]; then
  if ! grep -q 'ISSUED SDK NATIVE PASS: loaded plugin; default off; actual WorkloadAPI unavailable; zero provider effects; no serving authority' "$state/trial.log"; then
    echo 'issued native acceptance omitted the actual SDK startup refusal verdict' >&2
    exit 1
  fi
  if ! grep -q 'ISSUED CLAIMS NATIVE PASS: synthetic WorkloadAPI; loaded plugin; one fetch and closed stream; fixed verified TLS; native receipt and replay; refusal storage unchanged; owned shutdown' "$state/trial.log"; then
    echo 'issued native acceptance omitted the actual SDK-material private claim verdict' >&2
    exit 1
  fi
fi
if [[ $(grep -c '^--- PASS: Test' "$state/trial.log") != "${#scenarios[@]}" ]]; then
  echo 'native Nakama acceptance did not execute every profile scenario' >&2
  exit 1
fi
for scenario in "${scenarios[@]}"; do
  if ! grep -qE "^--- PASS: ${scenario} \\(" "$state/trial.log"; then
    echo "native Nakama acceptance omitted required scenario: ${scenario}" >&2
    exit 1
  fi
done
verdict="NAKAMA NATIVE PASS: ${#scenarios[@]} scenarios; native plugin; original private claim receipt and custody acknowledgment join; original custody persistence and crash/readback controls; complete journal readback; durable recovery owner; fresh complete recovery barriers; acknowledged complete proof publication; durable capability storage join; real API barriers; built sealed zone; TLS movement; resumed movement after watch loss; disposable PostgreSQL; non-root"
if [[ $workers == 4 ]]; then parallel_complete=1; else echo "$verdict"; fi
