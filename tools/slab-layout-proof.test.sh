#!/usr/bin/env bash
# The proof must refuse a failure, a silent run and any device but Mesa's.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
pass='TEST PASS: slab layout — card and script agree at all points (llvmpipe (LLVM 20), vulkan)'
expect() {
  local want=$1 got=refuse
  printf '%b\n' "$2" >"$log"
  if bash tools/slab-layout-proof.sh judge "$log"; then got=accept; fi
  [[ $got == "$want" ]] || {
    echo "TEST FAIL -- expected $want: $2" >&2
    exit 1
  }
}
expect accept "$pass"
expect refuse ''
expect refuse 'TEST PASS: slab layout — agree (Apple M2 Pro, vulkan)'
expect refuse "$pass\n$pass"
expect refuse "TEST FAIL: slab layout — card and script disagree\n$pass"
expect refuse "SHADER ERROR: broken\n$pass"
echo 'Slab layout proof refuses failures, silence and other devices'
