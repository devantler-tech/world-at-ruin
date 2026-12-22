#!/usr/bin/env bash
# Exercise profile verdict refusal through the actual disposable wrapper.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch/bin"
export HARNESS_RECORD="$scratch/commands" HARNESS_SCENARIOS="$scratch/scenarios"
export HARNESS_PROFILE=native HARNESS_FAILURE=''
# Declaration discovery is independent of the wrapper's required-name list.
for file in "$root"/server/internal/nakamatrial/*_test.go; do
  if [[ $(head -n 1 "$file") == '//go:build war_native_trial' ]]; then
    sed -nE '/^func TestMain\(/d; s/^func (Test[A-Za-z0-9_]+)\(.*/\1/p' "$file"
  fi
done >"$HARNESS_SCENARIOS"
[[ $(wc -l <"$HARNESS_SCENARIOS" | tr -d ' ') == 41 ]]
cat >"$scratch/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$HARNESS_RECORD"
case "$1 $2" in
  'image inspect')
    case "$4" in
      '{{.Config.User}}') echo 10001:10001 ;;
      '{{.Id}}') [[ $HARNESS_FAILURE != pull-* ]] ;;
      *) exit 92 ;;
    esac ;;
  'pull ghcr.io/cloudnative-pg/postgresql@sha256:'*)
    [[ $HARNESS_FAILURE == pull-once ]] && [[ $(grep -c '^pull ' "$HARNESS_RECORD") == 2 ]] ;;
  'run --rm') echo 'native trial requires Linux, explicit opt-in'; exit 2 ;;
  'network create'|'network rm'|'exec postgres-id') ;;
  'rm -f') [[ $HARNESS_FAILURE != remove ]] ;;
  'container ls')
    [[ $HARNESS_FAILURE != unreadable ]]
    if [[ $HARNESS_FAILURE == retained ]]; then echo trial-id; fi ;;
  'run -d')
    [[ $* == *'--pull=never'* && $* == *' ghcr.io/cloudnative-pg/postgresql@sha256:'* ]]
    echo postgres-id ;;
  'create --network')
    [[ $* == *'--read-only --cap-drop ALL'* ]]
    [[ $* == *'--security-opt no-new-privileges:true'* ]]
    if [[ $HARNESS_PROFILE == issued-spire ]]; then
      [[ $* == *'--user 0:0 --cap-add SETUID --cap-add SETGID --cap-add KILL'* ]]
      [[ $* == *'-test.run=^TestNativeIssued(SPIRE|OriginalClaimCustody)$ -test.timeout=6m'* ]]
    else
      [[ $* != *'--cap-add'* && $* != *'--user 0:0'* && $* == *'-test.timeout=16m'* ]]
    fi
    echo trial-id ;;
  'start -a')
    if [[ $HARNESS_FAILURE == start ]]; then exit 1; fi
    if [[ $HARNESS_PROFILE == issued-spire ]]; then
      if [[ $HARNESS_FAILURE != missing-base ]]; then echo '--- PASS: TestNativeIssuedSPIRE (0.1s)'; fi
      if [[ $HARNESS_FAILURE != missing-verdict ]]; then echo 'ISSUED SPIRE NATIVE PASS: fixture'; fi
      if [[ $HARNESS_FAILURE != missing-custody ]]; then echo '--- PASS: TestNativeIssuedOriginalClaimCustody (0.1s)'; fi
      for cut in complete lost-enrollment-ack cancel-enrollment-ack lost-receipt changed-binding lost-custody-ack cancel-custody-ack source-death lost-pins; do
        if [[ $HARNESS_FAILURE != missing-cut || $cut != source-death ]]; then echo "ISSUED ORIGINAL CUSTODY PASS: cut=$cut fixture=true"; fi
      done
      echo PASS
      exit 0
    fi
    while IFS= read -r name; do
      if [[ $HARNESS_FAILURE != missing-base || $name != TestNativeOriginalClaimCustody ]]; then
        printf '%s\n' "--- PASS: $name (0.1s)"
      fi
    done < "$HARNESS_SCENARIOS"
    if [[ $HARNESS_PROFILE == issued ]]; then
      if [[ $HARNESS_FAILURE != missing-sdk ]]; then echo '--- PASS: TestNativeIssuedSDKStartupBoundary (0.1s)'; fi
      if [[ $HARNESS_FAILURE != missing-verdict ]]; then echo 'ISSUED SDK NATIVE PASS: loaded plugin; default off; actual WorkloadAPI unavailable; zero provider effects; no serving authority'; fi
      if [[ $HARNESS_FAILURE != missing-claims ]]; then echo '--- PASS: TestNativeIssuedClaimsPlugin (0.1s)'; fi
      if [[ $HARNESS_FAILURE != missing-claims-verdict ]]; then echo 'ISSUED CLAIMS NATIVE PASS: synthetic WorkloadAPI; loaded plugin; one fetch and closed stream; fixed verified TLS; native receipt and replay; refusal storage unchanged; owned shutdown'; fi
    fi
    echo PASS ;;
  'inspect --format') echo 0 ;;
  *) exit 92 ;;
esac
DOCKER
chmod +x "$scratch/bin/docker"
export PATH="$scratch/bin:$PATH" TMPDIR="$scratch"
for profile in native issued issued-spire; do
  export HARNESS_PROFILE=$profile HARNESS_FAILURE=''
  args=()
  if [[ $profile == issued ]]; then args+=(--issued); elif [[ $profile == issued-spire ]]; then args+=(--spire); fi
  if ! bash "$root/tools/smoke-nakama-native.sh" fixture --experimental ${args[@]+"${args[@]}"} >"$scratch/result" 2>&1; then
    cat "$scratch/result"
    exit 1
  fi
  grep -Fq 'rm -f trial-id' "$HARNESS_RECORD"
  failures=(start missing-base)
  if [[ $profile == issued ]]; then failures+=(missing-sdk missing-verdict missing-claims missing-claims-verdict); elif [[ $profile == issued-spire ]]; then failures+=(missing-verdict missing-custody missing-cut remove unreadable retained); fi
  for failure in "${failures[@]}"; do
    export HARNESS_FAILURE=$failure
    if bash "$root/tools/smoke-nakama-native.sh" fixture --experimental ${args[@]+"${args[@]}"} >"$scratch/result" 2>&1; then
      echo "TEST FAIL: $profile accepted $failure" >&2
      exit 1
    fi
  done
done
: >"$HARNESS_RECORD"
HARNESS_PROFILE=native HARNESS_FAILURE=pull-once \
  bash "$root/tools/smoke-nakama-native.sh" fixture --experimental >"$scratch/result" 2>&1
[[ $(grep -c '^pull ' "$HARNESS_RECORD") == 2 ]]
grep -q '^run -d .*--pull=never ' "$HARNESS_RECORD"
: >"$HARNESS_RECORD"
if HARNESS_PROFILE=native HARNESS_FAILURE=pull-unavailable \
  bash "$root/tools/smoke-nakama-native.sh" fixture --experimental >"$scratch/result" 2>&1; then
  echo 'TEST FAIL: native trial accepted an unavailable PostgreSQL image' >&2
  exit 1
fi
[[ $(grep -c '^pull ' "$HARNESS_RECORD") == 3 ]]
grep -Fq 'could not pull the pinned disposable PostgreSQL image' "$scratch/result"
if grep -Eq '^(network create|run -d) ' "$HARNESS_RECORD"; then
  echo 'TEST FAIL: PostgreSQL pull failure started a fixture' >&2
  exit 1
fi
: >"$HARNESS_RECORD"
if bash "$root/tools/smoke-nakama-native.sh" fixture --experimental --arbitrary >"$scratch/result" 2>&1; then
  echo 'TEST FAIL: arbitrary profile accepted' >&2
  exit 1
fi
[[ ! -s $HARNESS_RECORD ]]
bash "$root/tools/nakama-native-shard-harness.test.sh"
bash "$root/tools/native-worker-resources.test.sh"
echo 'TEST PASS: three native profiles refuse partial or failed acceptance; issued cleanup observations required'
