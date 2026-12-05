#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
state=$(mktemp -d)
trap 'rm -rf -- "$state"' EXIT
issuer=https://pub-0123456789abcdef0123456789abcdef.r2.dev

cat > "$state/docker" <<'DOCKER'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  image) printf '%s\n' 10001:10001 ;;
  run) echo 'SPIRE trial requires explicit opt-in before any state or process'; exit 2 ;;
  create)
    [[ " $* " == *' --network none '* && " $* " == *' --read-only '* &&
      " $* " == *" -war-witness-r2-issuer=$FIXTURE_ISSUER "* ]]
    printf '%s\n' fixture-container ;;
  start)
    echo 'diagnostic canary must never be copied'
    export_json=$(jq -cn --arg issuer "$FIXTURE_ISSUER" --arg mode "$FIXTURE_MODE" '
      {discovery:{issuer:$issuer,jwks_uri:($issuer+"/keys"),authorization_endpoint:"",
        response_types_supported:["id_token"],subject_types_supported:["public"],
        id_token_signing_alg_values_supported:["RS256","ES256","ES384"]},
       jwks:{keys:[{kty:"EC",crv:"P-256",kid:"one",x:("a"*43),y:("b"*43)}]}}
      | if $mode=="private" then .jwks.keys[0].d="canary"
        elif $mode=="foreign" then .discovery.issuer="https://elsewhere.invalid"
        else . end')
    printf 'SPIRE WITNESS PUBLIC %s\n' "$export_json"
    if [[ $FIXTURE_MODE == ambiguous ]]; then printf 'SPIRE WITNESS PUBLIC %s\n' "$export_json"; fi
    [[ $FIXTURE_MODE != incomplete ]] || exit 0
    printf '%s\n' 'SPIRE WITNESS NATIVE PASS: fixture' '--- PASS: TestNativeSPIREWitnessDiscovery (0.01s)' PASS ;;
  inspect) printf '%s\n' 0 ;;
  rm) [[ $FIXTURE_MODE != unretired ]] ;;
  container) ;;
  *) exit 99 ;;
esac
DOCKER
chmod +x "$state/docker"

export_fixture() {
  FIXTURE_MODE=$1 FIXTURE_ISSUER=$issuer PATH="$state:$PATH" \
    bash "$root/tools/smoke-spire-native.sh" fixture-image --experimental --witness-public-export "$2" \
      > "$state/out" 2> "$state/error"
}

export_fixture complete "$issuer"
jq -se --arg issuer "$issuer" 'length==1 and .[0].discovery.issuer==$issuer and .[0].jwks.keys[0].kid=="one"' "$state/out" >/dev/null
for control in private foreign ambiguous incomplete unretired; do
  if export_fixture "$control" "$issuer" || [[ -s $state/out ]]; then
    printf 'Witness export accepted the %s refusal case\n' "$control" >&2
    exit 1
  fi
done
if export_fixture complete "$issuer.example.invalid" || [[ -s $state/out ]]; then
  echo 'Witness export accepted a foreign origin' >&2
  exit 1
fi
echo 'PASS: public SPIRE export requires the bound origin, safe bytes, completed proof and retired container'
