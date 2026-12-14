#!/usr/bin/env bash
# Exercise the exact-byte and Prettier paths with real files and the installed formatter.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
fixture=server/sample/testdata/golden_record_v1.json
mkdir -p tools "$(dirname "$fixture")"
cp "$root/tools/check-json-format.sh" tools/
printf '%s\n' '{"schema":1,"retained":true}' >"$fixture"
cp "$fixture" original.json
sha256sum "$fixture" >tools/retained-json.sha256

printf '{}\n' >prettier.yaml
printf '{\n  "count": 1\n}\n' >editable.json
tools/check-json-format.sh --check --config prettier.yaml "$fixture" editable.json
tools/check-json-format.sh --check --config prettier.yaml "$fixture"

refuse() {
  local expected=$1
  if tools/check-json-format.sh --check --config prettier.yaml "$fixture" editable.json >failure.log 2>&1; then
    printf 'FAIL: expected the JSON check to refuse %s\n' "$expected" >&2
    return 1
  fi
  grep -F -- "$expected" failure.log || {
    cat failure.log >&2
    return 1
  }
}

printf '{"count"  :    1}\n' >editable.json
refuse 'Code style issues found'
tools/check-json-format.sh --write --config prettier.yaml "$fixture" editable.json
cmp original.json "$fixture"
tools/check-json-format.sh --check --config prettier.yaml "$fixture" editable.json

printf '\n' >>"$fixture"
refuse "$fixture: FAILED"
rm "$fixture"
refuse "Missing or nonregular retained JSON fixture: $fixture"
cp original.json "$fixture"
printf 'invalid checksum row\n' >>tools/retained-json.sha256
refuse 'Invalid retained JSON manifest'
echo 'TEST PASS: JSON formatting and retained fixture bytes are both required'
