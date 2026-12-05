#!/usr/bin/env bash
# Shared containment for the two default-off private-server diagnostic fixtures.
set -euo pipefail
usage() {
  echo 'usage: smoke-native-private-server.sh <spire|owned-child> <local-image> --experimental' >&2
  echo 'SPIRE only: append --witness-public-export <r2-development-issuer> for the public JSON export' >&2
  exit 2
}
[[ $# -ge 3 && $3 == --experimental && -n $2 ]] || usage
export_issuer=''
if [[ $# != 3 ]]; then
  [[ $# == 5 && $1 == spire && $4 == --witness-public-export &&
    $5 =~ ^https://pub-[0-9a-f]{32}\.r2\.dev$ ]] || usage
  export_issuer=$5
fi
kind=$1
image=$2
case "$kind" in
spire)
  refusal='SPIRE trial requires explicit opt-in before any state or process'
  proof='SPIRE NATIVE PASS:'
  tests=(TestNativeSPIREAttestedRoles TestNativeSPIREPrivateClaim TestNativeSPIREWitnessDiscovery)
  ;;
owned-child)
  refusal='owned child trial requires explicit opt-in before any process'
  proof='OWNED CHILD NATIVE PASS:'
  tests=(TestNativeOwnedChild TestNativeOwnedRetirement TestNativeOwnedCleanupFaults TestNativeExecSeal TestNativeExecSealArchitectureMismatch TestNativeExecSealABIReports TestExecSealFilterTable TestNativeForkSender TestNativeForkFaults TestNativeForkOwnershipFaults TestForkAssemblyLayout)
  ;;
*)
  echo 'unknown native diagnostic fixture' >&2
  exit 2
  ;;
esac
umask 077
state=$(mktemp -d)
trial_id=""
create_trial() {
  docker create --user 0:0 --network none --read-only --cap-drop ALL \
    --cap-add SETUID --cap-add SETGID --cap-add KILL \
    --security-opt no-new-privileges:true --pids-limit 256 --memory 1g --cpus 2 \
    --tmpfs /tmp:rw,nosuid,nodev,noexec,size=128m,mode=1777 \
    "$image" -war-experimental "$@"
}
retire_container() {
  if ! docker rm -f "$trial_id" >/dev/null 2>&1; then
    echo 'owned native container retirement failed; preserving diagnostics' >&2
    return 1
  fi
  if ! remaining=$(docker container ls --all --filter "id=$trial_id" --format '{{.ID}}') || [[ -n "$remaining" ]]; then
    echo 'owned native container absence is unverified; preserving diagnostics' >&2
    return 1
  fi
  trial_id=""
}
cleanup() {
  local rc=$?
  trap - EXIT
  if [[ -n "$trial_id" ]]; then
    retire_container || exit 1
  fi
  rm -rf -- "$state"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
if [[ $(docker image inspect --format '{{.Config.User}}' "$image") != 10001:10001 ]]; then
  echo 'native image must use its safe non-root default identity' >&2
  exit 1
fi
if docker run --rm --network none --read-only --cap-drop ALL \
  --security-opt no-new-privileges:true --pids-limit 64 --memory 256m \
  "$image" >"$state/default.log" 2>&1; then
  refused=0
else
  refused=$?
fi
if [[ $refused != 2 ]] || ! grep -Fxq "$refusal" "$state/default.log"; then
  echo 'native trial default invocation did not refuse missing opt-in' >&2
  exit 1
fi
if [[ -n $export_issuer ]]; then
  trial_id=$(create_trial -test.v -test.timeout=5m '-test.run=^TestNativeSPIREWitnessDiscovery$' \
    "-war-witness-r2-issuer=$export_issuer")
  log="$state/export.log"
  if ! docker start -a "$trial_id" 2>&1 | head -c 131073 > "$log" ||
    [[ $(wc -c < "$log") -gt 131072 || $(docker inspect --format '{{.State.ExitCode}}' "$trial_id") != 0 ]] ||
    ! grep -Fxq PASS "$log" || ! grep -q '^--- PASS: TestNativeSPIREWitnessDiscovery (' "$log" ||
    ! grep -q '^SPIRE WITNESS NATIVE PASS:' "$log"; then
    echo 'witness export requires complete native proof' >&2
    exit 1
  fi

  # Never copy diagnostics to the public artifact. The fixture exports one
  # strictly shaped document after its issuer and cleanup controls complete.
  sed -n 's/^SPIRE WITNESS PUBLIC //p' "$log" > "$state/payload.json"
  if [[ $(wc -c < "$state/payload.json") -gt 32768 ]] ||
    ! jq -ces --arg issuer "$export_issuer" '
      def b64url: type=="string" and test("\\A[A-Za-z0-9_-]+\\z");
      def public_key:
        (.kid | type=="string" and test("\\A[A-Za-z0-9._-]{1,128}\\z"))
        and (if .kty=="RSA" then
          keys==["e","kid","kty","n"] and .e=="AQAB" and (.n | b64url and length>=342 and length<=1366)
        elif .kty=="EC" then
          keys==["crv","kid","kty","x","y"] and all(.x,.y; b64url)
          and ((.crv=="P-256" and all(.x,.y; length==43)) or (.crv=="P-384" and all(.x,.y; length==64)))
        else false end);
      select(length==1) | .[0] | select(
        keys==["discovery","jwks"]
        and .discovery=={issuer:$issuer,jwks_uri:($issuer+"/keys"),authorization_endpoint:"",
          response_types_supported:["id_token"],subject_types_supported:["public"],
          id_token_signing_alg_values_supported:["RS256","ES256","ES384"]}
        and (.jwks|keys)==["keys"]
        and (.jwks.keys|type=="array" and length>0 and length<=100 and all(.[]; public_key)
          and (map(.kid)|unique|length)==length)
      )' "$state/payload.json" > "$state/public.json" 2>/dev/null; then
    echo 'witness export contains invalid public metadata' >&2
    exit 1
  fi
  retire_container
  cat "$state/public.json"
  exit 0
fi
trial_id=$(create_trial -test.v -test.timeout=5m)
docker start -a "$trial_id" | tee "$state/trial.log"
if [[ $(docker inspect --format '{{.State.ExitCode}}' "$trial_id") != 0 ]] ||
  ! grep -q "^$proof" "$state/trial.log" ||
  ! grep -q '^PASS$' "$state/trial.log"; then
  echo 'native acceptance lacks a complete passing verdict' >&2
  exit 1
fi
for required in "${tests[@]}"; do
  if ! grep -q "^--- PASS: $required (" "$state/trial.log"; then
    echo "native acceptance lacks $required" >&2
    exit 1
  fi
done
if [[ $kind == spire ]] && ! grep -q '^SPIRE CLAIM NATIVE PASS:' "$state/trial.log"; then
  echo 'native acceptance lacks the issued private-claim proof' >&2
  exit 1
fi
if [[ $kind == spire ]] && ! grep -q '^SPIRE WITNESS NATIVE PASS:' "$state/trial.log"; then
  echo 'native acceptance lacks the custody-witness discovery proof' >&2
  exit 1
fi
if [[ $kind == owned-child ]]; then
  retire_container
  trial_id=$(create_trial -war-orphan-scenario)
  if docker start -a "$trial_id" | tee "$state/orphan.log"; then
    attached=0
  else
    attached=$?
  fi
  if [[ $attached != 1 || $(docker inspect --format '{{.State.ExitCode}}' "$trial_id") != 1 ]] ||
    ! grep -Fxq 'EXPECTED FORK REFUSAL: original joined; descendant join unproved; containment retained' "$state/orphan.log"; then
    echo 'native orphan scenario lacks its separate expected refusal' >&2
    exit 1
  fi
  retire_container
  echo 'FORK PARENT-DEATH REFUSAL PASS: expected nonzero verdict; containment removal verified'
fi
echo "NATIVE ACCEPTANCE PASS: $kind diagnostic proof and joined cleanup; production authority remains unproven"
