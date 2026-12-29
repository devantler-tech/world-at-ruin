#!/usr/bin/env bash
# Sourced by first-walk.sh. Replay each prefix on a fresh profile, then kill
# just that Godot process. Reopening its exact profile exercises normal boot.

walk_recovery() (
  set -euo pipefail
  local root=$1 pid='' step dir before after profile until status
  local watchdog=900
  # Software rendering can take longer than the whole walk per prefix.
  if [[ ${WAR_WALK_HEADLESS:-0} != 1 ]]; then watchdog=3600; fi
  local stops=(start body outfit face frame applied first-step look cave-bend cave-mouth
    first-land hound fight-unavailable death-unavailable shrine-found shrine-prompt attuned
    hints-off devlog quit)
  # Two independent halves can run in parallel, each with a separate root.
  case "${WAR_WALK_PART:-all}" in
  all) ;;
  1) stops=("${stops[@]:0:10}") ;;
  2) stops=("${stops[@]:10}") ;;
  *)
    echo 'WAR_WALK_PART must be 1, 2 or all' >&2
    exit 2
    ;;
  esac
  trap 'if [[ -n $pid ]]; then kill -KILL "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi' EXIT
  trap 'exit 130' INT TERM
  mkdir -p "$root"
  mkdir "$root/stops"
  for step in "${stops[@]}"; do
    dir="$root/stops/$step"
    before="$dir/before"
    after="$dir/restart"
    profile="$dir/profile"
    mkdir -p "$before" "$after" "$profile"
    printf 'Stopping at %s\n' "$step"
    WAR_WALK_STOP="$step" WAR_WALK_RESUME=0 WAR_WALK_FAST=1 \
      walk_launch "$profile" "$before" >"$before/game.log" 2>&1 &
    pid=$!
    until=$((SECONDS + watchdog))
    # The driver flushes this entry, then holds the game without advancing.
    while [[ ! -s $before/game.log ]] || ! grep -Fxq "WALK $step" "$before/game.log"; do
      if ! kill -0 "$pid" 2>/dev/null || ((SECONDS >= until)); then
        echo "Did not reach $step. See $before/game.log" >&2
        exit 1
      fi
      sleep 0.1
    done
    kill -KILL "$pid"
    status=0
    wait "$pid" 2>/dev/null || status=$?
    pid=''
    [[ $status == 137 ]]
    # Retain hashes before relaunch, so even a successful recovery that
    # silently rewrites a file is distinguishable from ordinary loading.
    (cd "$profile" && sha256sum ./*.json) >"$dir/saves.sha256"
    WAR_WALK_STOP='' WAR_WALK_RESUME=1 WAR_WALK_FAST=1 \
      walk_launch "$profile" "$after" >"$after/game.log" 2>&1 &
    pid=$!
    until=$((SECONDS + watchdog))
    while kill -0 "$pid" 2>/dev/null; do
      if ((SECONDS >= until)); then
        echo "Restart timed out. See $after/game.log" >&2
        exit 1
      fi
      sleep 0.1
    done
    wait "$pid"
    pid=''
    if ! grep -q '^BOOT_OK ' "$before/game.log" || ! grep -q '^BOOT_OK ' "$after/game.log" ||
      grep -Eq '^(SCRIPT ERROR:|ERROR:|WALK ERROR )' "$before/game.log" "$after/game.log"; then
      echo "Game failed at $step. See the logs under $dir" >&2
      exit 1
    fi
    (cd "$profile" && sha256sum ./*.json) | cmp "$dir/saves.sha256" -
    walk_check_reload "$dir" "$step" >>"$root/stops/results.jsonl"
  done
  # Record every case, including a change lost before it even reached disk.
  jq -se --argjson count "${#stops[@]}" 'length == $count and all(.[];
    .reached and .profile and .character and .progression and .head_saved != false)' \
    "$root/stops/results.jsonl" >/dev/null || {
    echo "A saved value did not match. See $root/stops/results.jsonl" >&2
    exit 1
  }
)

walk_check_reload() {
  local dir=$1 step=$2 character='' shown=null saved_head=null
  if [[ -f $dir/profile/character.json ]]; then
    character=$(sha256sum "$dir/profile/character.json" | cut -d' ' -f1)
    shown=$(awk '/^WALK_FRAME slider=/ {sub(/^slider=/, "", $2); print $2; exit}' "$dir/before/game.log")
    saved_head=$(jq -e '.bone_scale.head // 1' "$dir/profile/character.json")
  fi
  jq -nec --arg step "$step" --arg character "$character" \
    --argjson shown "$shown" --argjson saved_head "$saved_head" \
    --slurpfile before "$dir/before/steps.jsonl" --slurpfile after "$dir/restart/steps.jsonl" \
    --slurpfile saved "$dir/profile/vault.json" '
    $before[-1].state as $old | $after[-1].state as $new | $saved[0] as $v |
    ([$before[] | select(.step == "applied")] | length == 1) as $applied |
    ([$before[] | select(.step == "shrine-found")] | length == 1) as $found |
    ([$before[] | select(.step == "attuned")] | length == 1) as $attuned |
    def progress:
      .discoveries == (($v.discoveries // []) | sort) and
      .reward_claims == (($v.reward_claims // []) | sort) and
      .quests == ($v.quests // {}) and
      .mastery == ($v.mastery // {weapons: {}, bloodstain: {}}) and
      .return_point == (if $found then "wardens_shrine" else "starter_cave" end);
    {
      step: $step,
      stop_us: $before[-1].elapsed_us, restart_us: $after[-1].elapsed_us,
      reached: ($before[-1].step == $step and $after[-1].step == "restart"),
      profile: ($old.blocked == false and $new.blocked == false and $new.creating == ($applied | not)),
      head_shown: $shown, head_on_disk: $saved_head,
      head_saved: (if $applied then (($shown - $saved_head) | fabs) < 0.00001 else null end),
      character: (if $applied then
        $character == ([$before[] | select(.step == "frame") | .state.preview_sha256] | last)
        and ($old.body | contains("sha256=")) and $old.body == $new.body
        else $character == "" end),
      progression: (($old | progress) and ($new | progress) and
        ($v.discoveries | contains(["starter_cave"])) and
        ((($v.reward_claims // []) | contains(["wardens_shrine"])) == $found) and
        ((($v.attuned // []) | contains(["wardens_shrine"])) == $attuned))
    }'
}
