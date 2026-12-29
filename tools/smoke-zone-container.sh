#!/usr/bin/env bash
# Check the packaged entrypoint, deployed ruin collision and authenticated socket.
set -euo pipefail
if [[ $# != 1 || -z "$1" ]]; then
  echo 'usage: smoke-zone-container.sh <local-image>' >&2
  exit 2
fi
image="$1"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if ! ruin_layout="$(yq -o=json -I=0 '
    select(.kind == "Deployment" and .metadata.name == "world-at-ruin-zone")
    | .spec.template.spec.containers[]
    | select(.name == "world-at-ruin")
    | .args
  ' "$root/deploy/base/deployment.yaml" | jq -ers '
    select(length == 1) | .[0] | arrays | . as $args
    | [to_entries[] | select(.value == "-ruin-footprints") | $args[.key + 1]]
    | select(. == ["/ruin_footprints.json"]) | .[0]
  ')"; then
  echo 'zone deployment must pass -ruin-footprints /ruin_footprints.json exactly once' >&2
  exit 1
fi

run_fixed_zone() {
  docker run --rm --network none --read-only --cap-drop ALL \
    --security-opt no-new-privileges:true \
    --pids-limit 32 --memory 128m --cpus 1 "$image" "$@"
}
output="$(run_fixed_zone)"
if [[ "$output" != 'zone: entities=3 tick=600 hash=99cf0bbe914e3ecc' ]]; then
  echo 'zone container did not match the committed deterministic scenario' >&2
  exit 1
fi
user="$(docker image inspect --format '{{.Config.User}}' "$image")"
if [[ "$user" != '65532:65532' ]]; then
  echo 'zone container must run as the declared non-root identity' >&2
  exit 1
fi
echo 'ZONE CONTAINER PASS: non-root; no network; deterministic 600-tick scenario'

# Keep the extracted layout and TLS fixture material in one disposable directory.
credentials="$(mktemp -d)"
layout_id=""
server_id=""
cleanup() {
  if [[ -n "$layout_id" ]]; then
    timeout 15s docker rm -f "$layout_id" >/dev/null 2>&1 || true
  fi
  if [[ -n "$server_id" ]]; then
    timeout 15s docker rm -f "$server_id" >/dev/null 2>&1 || true
  fi
  rm -rf "$credentials"
}
trap cleanup EXIT

layout_id="$(docker create --network none "$image")"
packed_layout="$credentials/ruin_footprints.json"
if ! timeout 15s docker cp "$layout_id:$ruin_layout" "$packed_layout" ||
   [[ ! -f "$packed_layout" || -L "$packed_layout" ]] ||
   ! cmp -s "$root/client/registries/ruin_footprints.json" "$packed_layout"; then
  echo 'zone image must carry the exact client ruin layout' >&2
  exit 1
fi
timeout 15s docker rm "$layout_id" >/dev/null
layout_id=""

# TestZoneContainerRuinPillar pins actor 3's positions behind these hashes.
open="$(run_fixed_zone -ticks 90)"
blocked="$(run_fixed_zone -ticks 90 -ruin-footprints "$ruin_layout")"
if [[ "$open" != 'zone: entities=3 tick=90 hash=c98a609cc047d5fe' ||
      "$blocked" != 'zone: entities=3 tick=90 hash=348a253ca86d97e6' ]]; then
  echo 'zone container did not match the pillar contact scenario and its control' >&2
  exit 1
fi
echo 'ZONE CONTAINER PASS: exact ruin layout; demo actor stopped at a pillar'

# Exercise the deployed layout with the image's TLS listener and admission probe.
# Fixture credentials are ephemeral and never enter the image build.
openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 1 \
  -keyout "$credentials/key.pem" -out "$credentials/cert.pem" \
  -subj /CN=zoneprobe.example \
  -addext subjectAltName=DNS:zoneprobe.example,IP:127.0.0.1 >/dev/null 2>&1
# UID 65532 must be able to read the bind mount. These are test-only credentials.
chmod 755 "$credentials"
chmod 644 "$credentials/key.pem" "$credentials/cert.pem"
WAR_ZONE_ADMISSION_SECRET="$(openssl rand -hex 32)"
export WAR_ZONE_ADMISSION_SECRET
WAR_ZONE_TOKEN="$(docker run --rm --network none --read-only --cap-drop ALL \
  --security-opt no-new-privileges:true -e WAR_ZONE_ADMISSION_SECRET "$image" \
  -allocation-id container-smoke -mint-token 1 -mint-ttl 2m)"
export WAR_ZONE_TOKEN
server_id="$(docker run -d --rm --network host --read-only --cap-drop ALL \
  --security-opt no-new-privileges:true --pids-limit 32 --memory 128m --cpus 1 \
  -v "$credentials:/credentials:ro" -e WAR_ZONE_ADMISSION_SECRET "$image" \
  -listen 127.0.0.1:18443 -allocation-id container-smoke \
  -ruin-footprints "$ruin_layout" \
  -tls-cert /credentials/cert.pem -tls-key /credentials/key.pem -duration 90s)"
run_tls_health_probe() {
  # The kubelet mode receives no admission token and must stay at the TLS layer.
  docker run --rm --network host --read-only --cap-drop ALL \
    --security-opt no-new-privileges:true --pids-limit 32 --memory 128m --cpus 1 \
    -v "$credentials:/credentials:ro" --entrypoint /zoneprobe \
    "$image" -tls-only -url wss://127.0.0.1:18443/zone \
    -tls-server-name-file /credentials/cert.pem -ca-file /credentials/cert.pem \
    -timeout 1500ms >"$credentials/health.log" 2>&1
}

passed=false
for ((attempt = 1; attempt <= 10; attempt++)); do
  if run_tls_health_probe; then
    passed=true
    break
  fi
  sleep 1
done
if [[ "$passed" != true ]] || [[ "$(cat "$credentials/health.log")" != 'ZONEPROBE TLS PASS' ]]; then
  echo 'zone container verified TLS-only health smoke failed' >&2
  exit 1
fi
for ((attempt = 1; attempt <= 20; attempt++)); do
  run_tls_health_probe
  if [[ "$(cat "$credentials/health.log")" != 'ZONEPROBE TLS PASS' ]]; then
    echo 'zone container repeated health check lacked a verdict' >&2
    exit 1
  fi
done
docker logs "$server_id" >"$credentials/server.log" 2>&1
if grep -q 'TLS handshake error' "$credentials/server.log"; then
  echo 'zone container health checks caused TLS handshake errors' >&2
  exit 1
fi
cat "$credentials/health.log"
passed=false
for ((attempt = 1; attempt <= 10; attempt++)); do
  if docker run --rm --network host --read-only --cap-drop ALL \
    --security-opt no-new-privileges:true --pids-limit 32 --memory 128m --cpus 1 \
    -v "$credentials:/credentials:ro" -e WAR_ZONE_TOKEN --entrypoint /zoneprobe \
    "$image" -url wss://127.0.0.1:18443/zone -ca-file /credentials/cert.pem \
    -timeout 3s >"$credentials/probe.log" 2>&1; then
    passed=true
    break
  fi
  sleep 1
done
if [[ "$passed" != true ]]; then
  echo 'zone container TLS/admission/stream smoke failed' >&2
  exit 1
fi
if ! grep -q '^ZONEPROBE PASS' "$credentials/probe.log"; then
  echo 'zone container probe returned without an affirmative verdict' >&2
  exit 1
fi
cat "$credentials/probe.log"
