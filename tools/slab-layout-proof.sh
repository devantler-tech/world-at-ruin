#!/usr/bin/env bash
# Prove on a second renderer that the shader draws the slabs the script raises.
#
# Mesa's software Vulkan and OpenGL run the shipping shader functions; the probe
# reads the pixels back and compares them with ExposedSlabField over the world.
# This covers the normal renderer and the OpenGL fallback on Linux. It is not a
# hardware driver: AMD, Intel, NVIDIA and Windows cards stay unproven here.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# A verdict needs the software device on the driver asked for, one PASS and nothing
# that failed. Godot can fall back from Vulkan to OpenGL, which must not count twice.
judge() {
  local log=$1 driver=$2
  ! grep -qE 'TEST FAIL|SHADER ERROR|SCRIPT ERROR' "$log" &&
    [[ $(grep -cE '^TEST PASS: slab layout ' "$log") == 1 ]] &&
    grep -qE "^TEST PASS: slab layout .*\\(llvmpipe.*, $driver\\)\$" "$log"
}
if [[ ${1:-} == judge ]]; then
  judge "$2" "$3"
  exit
fi

shopt -s nullglob
icds=(/usr/share/vulkan/icd.d/lvp_icd*.json)
[[ ${#icds[@]} == 1 ]] || {
  echo "::error::expected one lavapipe driver, found ${#icds[@]}" >&2
  exit 1
}
export VK_DRIVER_FILES="${icds[0]}" VK_ICD_FILENAMES="${icds[0]}" LIBGL_ALWAYS_SOFTWARE=1
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export WAR_SAVE_PATH="$scratch/save.json" WAR_VAULT_PATH="$scratch/vault.json"
export WAR_ZONE_URL='' WAR_UPDATE_CHECK=0
for renderer in 'forward_plus vulkan' 'gl_compatibility opengl3'; do
  read -r method driver <<<"$renderer"
  log="$scratch/$driver.log"
  timeout 180 xvfb-run --auto-servernum --server-args='-screen 0 640x480x24' \
    godot --rendering-method "$method" --rendering-driver "$driver" --audio-driver Dummy \
    --path client res://tools/slab_layout_probe.tscn >"$log" 2>&1 || true
  grep -E 'TEST |ERROR|^Vulkan|^OpenGL' "$log" || true
  judge "$log" "$driver" || {
    echo "::error::slab layout differs or was not proven on $method ($driver)" >&2
    tail -n 40 "$log"
    exit 1
  }
done
