#!/usr/bin/env bash
# Exercise active inline source capture and its reviewed historical recipe.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
for surface in workflow reference; do
  work="$scratch/$surface"
  mkdir "$work"
  if [[ $surface == workflow ]]; then
    # Normalize only expression names so exactly the same controls execute on
    # both surfaces. The frozen scene suite still reads the real inline YAML.
    yq -o=json '.jobs."frame-capture-head".steps' "$root/.github/workflows/ci.yaml" |
      jq '{steps: .[:20]} | walk(if type=="string" then
        gsub("matrix[.]group";"inputs.group") |
        gsub("needs[.]detect-visual-changes[.]outputs[.]first_run";"inputs.first-run") |
        gsub("needs[.]detect-visual-changes[.]outputs[.]gpu_gated";"inputs.gpu-gated") |
        gsub("needs[.]detect-visual-changes[.]outputs[.]wardrobe";"inputs.wardrobe") |
        gsub("needs[.]detect-visual-changes[.]outputs[.]visual";"inputs.visual")
        else . end)' >"$work/action.json"
  else
    # Data-only regression oracle, reachable from protected main. This recipe
    # is not a runtime dependency; removing its unused action loses no control.
    git --no-replace-objects -C "$root" show \
      '7d411bb93302afde81006c39aaca32a1b541b76f:.github/actions/capture-source-head/action.yaml' |
      yq -o=json '.runs' >"$work/action.json"
  fi
  contract() {
    # Protect group ownership and forwarding, not each capture implementation.
    # shellcheck disable=SC2016 # Literal GitHub expressions are parsed as data.
    jq -e --arg surface "$surface" '
    (.steps|length)==(if $surface=="workflow" then 20 else 19 end) and
    .steps[0].with=={ref:"${{ github.sha }}","fetch-depth":0,"persist-credentials":false} and
    all(.steps[]; (has("continue-on-error")|not)) and
    any(.steps[];.run?=="bash tools/source-capture-inputs.sh" and .env=={
      CAPTURE_GROUP:"${{ inputs.group }}",FIRST_RUN:"${{ inputs.first-run }}",
      VISUAL:"${{ inputs.visual }}",GPU_GATED:"${{ inputs.gpu-gated }}"}) and
    all(.steps[] | select(.name=="Install Godot (pinned, checksum-verified)" or .name=="Headless import + class-name scan" or .name=="Frames actually exist"); (has("if")|not)) and
    any(.steps[]; .run?=="bash tools/install-ci-macos-godot.sh") and
    any(.steps[]; .name=="Capture frames" and .if=="inputs.group == '\''world'\''") and
    any(.steps[]; .name=="Capture the opted-in ground previews" and .if=="inputs.group == '\''world'\''") and
    any(.steps[]; .name=="Capture the first-run UI" and .if=="inputs.group == '\''world'\'' && inputs.first-run == '\''true'\''") and
    any(.steps[]; .name=="Capture the breathing idle" and .if=="inputs.group == '\''activity'\'' && inputs.visual == '\''true'\''") and
    (if $surface=="workflow" then
       any(.steps[]; .name=="Capture the opted-in wardrobe" and .["timeout-minutes"]==3 and
         .if=="inputs.group == '\''world'\'' && inputs.wardrobe == '\''true'\''")
     else true end) and
    all(.steps[] | select((.name // "")|startswith("Capture ")); .shell=="bash" and
      (.if=="inputs.group == '\''world'\''" or .if=="inputs.group == '\''activity'\''" or
      .if=="inputs.group == '\''world'\'' && inputs.first-run == '\''true'\''" or
      (.name=="Capture the opted-in wardrobe" and .if=="inputs.group == '\''world'\'' && inputs.wardrobe == '\''true'\''") or
      .if=="inputs.group == '\''activity'\'' && inputs.visual == '\''true'\''"))
  ' "$1" >/dev/null
  }
  contract "$work/action.json" || {
    echo 'FAIL: source component bypasses selector or capture guards' >&2
    exit 1
  }
  for mutation in '.steps[2].run="true"' '.steps[5].if="false"' '.steps[5]["continue-on-error"]=true' '.steps[5].shell="true {0}"'; do
    jq "$mutation" "$work/action.json" >"$work/changed.json"
    if contract "$work/changed.json"; then
      echo "FAIL: accepted $mutation" >&2
      exit 1
    fi
  done
  # Only the expensive external renderer is replaced. Execute the shipping Bash
  # body and assert its actual refusal/acceptance, never the stub's invocation.
  jq -er '.steps[]|select(.name=="Capture frames")|.run' "$work/action.json" >"$work/capture.sh"
  mkdir "$work/bin"
  printf '%s\n' '#!/usr/bin/env bash' "printf '%s\\n' \"\$FIXTURE_RENDER_LOG\"" "exit \"\${FIXTURE_RENDER_EXIT:-0}\"" >"$work/bin/godot"
  chmod +x "$work/bin/godot"
  for scenario in valid missing-pass missing-boot script-error engine-error metal-retry; do
    dir="$work/$scenario"
    mkdir -p "$dir/temp" "$dir/client/recipes"
    printf '{}\n' >"$dir/client/recipes/wanderer.json"
    log=$'CAPTURE PASS\nBOOT_OK'
    engine_exit=0
    case $scenario in
    missing-pass) log=BOOT_OK ;;
    missing-boot) log='CAPTURE PASS' ;;
    script-error) log+=$'\nSCRIPT ERROR: fixture failure' ;;
    engine-error) engine_exit=17 ;;
    metal-retry) log+=$'\nERROR: timeout waiting for fence' ;;
    esac
    result=0
    (cd "$dir" && PATH="$work/bin:$PATH" RUNNER_TEMP="$dir/temp" \
      FIXTURE_RENDER_LOG="$log" FIXTURE_RENDER_EXIT="$engine_exit" \
      bash -e -o pipefail "$work/capture.sh") >"$dir/output" 2>&1 || result=$?
    case $scenario in
    valid | metal-retry) [[ $result == 0 ]] || {
      echo "FAIL: rejected $scenario" >&2
      exit 1
    } ;;
    *) [[ $result != 0 ]] || {
      echo "FAIL: accepted $scenario" >&2
      exit 1
    } ;;
    esac
  done
  echo "PASS: $surface source routing and actual renderer failure guards"
done
