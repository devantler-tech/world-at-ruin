#!/usr/bin/env bash
# A fixed camera on the actual cave mesh. Use a display or Xvfb, never --headless.
# Run from the repository root with tools/measure-picture.sh OUTPUT_DIRECTORY.
set -euo pipefail
cd "$(dirname "$0")/.."
godot=$(command -v "${GODOT_BIN:-godot}")
[[ $("$godot" --version) == 4.8.stable.* ]] || {
  echo "This measurement requires Godot 4.8 stable." >&2
  exit 1
}
mkdir -p "${1:?Supply an output directory}"
out=$(cd "$1" && mktemp -d "$PWD/picture.XXXXXXXX")
echo "Picture measurements in $out"
export MESA_SHADER_CACHE_DIR="${MESA_SHADER_CACHE_DIR:-$out/mesa}"
export LIBGL_ALWAYS_SOFTWARE=1 LP_NUM_THREADS=2
export WAR_GROUND_PLATES=0 WAR_REGION_STONE=0
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
if ! grep -q PictureQuality client/.godot/global_script_class_cache.cfg 2>/dev/null; then
  HOME="$out" XDG_CONFIG_HOME="$out/config" XDG_DATA_HOME="$out/import" XDG_CACHE_HOME="$out/cache" \
    "$godot" --headless --editor --quit --path client >"$out/import.log" 2>&1
fi

measure() {
  local prefix="$out/$1-$2"
  local profile="$prefix-profile"
  mkdir "$profile"
  HOME="$profile" XDG_CONFIG_HOME="$profile/config" XDG_DATA_HOME="$profile/data" XDG_CACHE_HOME="$profile/cache" \
    "$godot" --path client --resolution 800x450 --rendering-method gl_compatibility \
    --audio-driver Dummy --disable-vsync --script res://tools/quality_probe.gd -- "$2" "$prefix" \
    >"$prefix.log" 2>&1
  grep '^PICTURE ' "$prefix.log"
  test -s "$prefix.png" && test -s "$prefix.json"
}

# The same original view as a control, then each preset once in each position.
measure 0 control
for round in 1 2 3; do
  for index in 0 1 2; do
    measure "$round" "$(((round + index - 1) % 3))"
  done
done
