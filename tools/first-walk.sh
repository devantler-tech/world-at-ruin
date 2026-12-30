#!/usr/bin/env bash
# Each run owns all four saves. Keep the profile for a second, independent boot.
set -euo pipefail
cd "$(dirname "$0")/.."
godot=$(command -v "${GODOT_BIN:-godot}")
[[ $("$godot" --version) == 4.8.stable.* ]] || {
  echo 'Godot 4.8 stable required' >&2
  exit 1
}
arm=${1:-default}
out=$(mkdir -p "${2:-first-walk}" && cd "${2:-first-walk}" && mktemp -d "$PWD/$arm.XXXXXXXX")
echo "Walk records in $out"
mode=mouse
window=1280x720
lang=en
plates=0
wardrobe=0
regional=0
settings=0
options=(--rendering-method gl_compatibility --audio-driver Dummy --disable-vsync)
case "$arm" in
default) ;;
settings-small | settings-wide)
  settings=1
  wardrobe=1
  window=800x450
  mode=keyboard
  if [[ "$arm" == settings-wide ]]; then
    window=2400x800
    mode=pad
  fi
  ;;
keyboard) mode=keyboard ;;
pad) mode=pad ;;
small) window=800x450 ;;
compact) window=640x360 ;;
wardrobe) wardrobe=1 ;;
wide) window=2400x800 ;;
plates) plates=1 ;;
regional)
  plates=1
  regional=1
  ;;
da) lang=da ;;
bench)
  options=(--headless --max-fps 30)
  ;;
recovery) export WAR_WALK_FAST=1 ;;
short-keys)
  window=800x450
  plates=1
  mode=keyboard
  lang=da
  ;;
wide-pad)
  window=2400x800
  plates=1
  regional=1
  mode=pad
  ;;
wardrobe-pad)
  wardrobe=1
  mode=pad
  ;;
*)
  echo "Choose default, keyboard, pad, compact, small, wide, plates, regional, da, wardrobe, short-keys, wide-pad, wardrobe-pad, bench, settings-small, settings-wide or recovery" >&2
  exit 2
  ;;
esac
if [[ ${WAR_WALK_HEADLESS:-0} == 1 ]]; then
  options=(--headless --fixed-fps 60)
  if [[ $settings == 1 && ${WAR_WALK_FAST:-0} != 1 ]]; then
    options=(--headless --max-fps 30)
  fi
elif [[ "$arm" != bench ]]; then
  if [[ -z ${DISPLAY:-} ]]; then
    Xvfb -displayfd 3 -screen 0 2560x1080x24 -nolisten tcp -noreset 3>"$out/display" &
    display_pid=$!
    trap 'kill "$display_pid" 2>/dev/null || true' EXIT
    for _ in {1..100}; do
      [[ -s "$out/display" ]] && break
      sleep .05
    done
    DISPLAY=":$(cat "$out/display")"
    export DISPLAY
  fi
  if [[ ${WAR_WALK_FAST:-0} == 1 ]]; then options+=(--fixed-fps 60); fi
fi
if [[ ! -s client/.godot/global_script_class_cache.cfg ]]; then
  XDG_DATA_HOME="$out/import" "$godot" --headless --editor --quit --path client >"$out/import.log" 2>&1
fi

walk_launch() {
  local profile=$1 dest=$2
  mkdir -p "$profile" "$dest"
  exec env -i PATH="$PATH" HOME="$profile" DISPLAY="${DISPLAY:-}" XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}" \
    XDG_CONFIG_HOME="$profile/config" XDG_DATA_HOME="$profile/data" XDG_CACHE_HOME="$profile/cache" \
    MESA_SHADER_CACHE_DIR="${MESA_SHADER_CACHE_DIR:-$profile/cache}" LP_NUM_THREADS="${LP_NUM_THREADS:-3}" WAR_SAVE_PATH="$profile/character.json" \
    WAR_VAULT_PATH="$profile/vault.json" WAR_BOOT_RECOVERY_PATH="$profile/boot_recovery.json" \
    WAR_UPDATE_HISTORY_PATH="$profile/update_history.json" WAR_UPDATE_CHECK=0 \
    WAR_WALK_REMAP="$settings" WAR_WARDROBE="$wardrobe" WAR_GROUND_PLATES="$plates" WAR_REGION_STONE="$regional" WAR_WALK_PROFILE="$profile" \
    WAR_WALK_WINDOW="$window" WAR_WALK_MODE="$mode" WAR_WALK_DIR="$dest" WAR_WALK_STOP="${WAR_WALK_STOP:-}" \
    WAR_WALK_SPARSE="${WAR_WALK_SPARSE:-0}" WAR_WALK_FAST="${WAR_WALK_FAST:-0}" WAR_WALK_RESUME="${WAR_WALK_RESUME:-0}" \
    "$godot" --path client --resolution "$window" --language "$lang" "${options[@]}" --script res://tools/first_walk.gd
}
walk_finished() {
  if ! grep -q "^BOOT_OK " "$1" || ! grep -Fxq "WALK $2" "$1" || grep -Eq "^(SCRIPT ERROR:|ERROR:|WALK ERROR )" "$1"; then
    echo "Walk failed. See $1" >&2
    return 1
  fi
}

if [[ "$arm" == recovery ]]; then
  source tools/walk-recovery.sh
  walk_recovery "$out"
else
  (walk_launch "$out/profile" "$out") >"$out/game.log" 2>&1
  if [[ "$arm" != bench ]]; then
    walk_finished "$out/game.log" quit
    (
      export WAR_WALK_RESUME=1
      walk_launch "$out/profile" "$out/reload"
    ) >"$out/reload.log" 2>&1
    walk_finished "$out/reload.log" restart
  else
    walk_finished "$out/game.log" ten-minutes
  fi
fi
