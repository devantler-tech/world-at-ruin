#!/usr/bin/env bash
# Test the actual job supplied to Actions, not catalogue self-test call counts.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
lint_success_required="\${{ needs.lint.result == 'success' && 'success' || 'failure' }}"
ci_workflow="$root/.github/workflows/ci.yaml"
main_workflow="$root/.github/workflows/validate-main-megalinter.yaml"

# Initial runs may replace work on the same PR. Retries and merge groups are
# keyed by run ID, and the lint job must not create another cancellation lane.
check_pr_concurrency() {
  # shellcheck disable=SC2016 # GitHub expressions are literal configuration data.
  yq -o=json '.' "$1" | jq -e \
    --arg group '${{ github.event_name == '\''pull_request'\'' && github.run_attempt == '\''1'\'' && format('\''war-ci-pr-{0}'\'', github.event.pull_request.number) || format('\''war-ci-run-{0}'\'', github.run_id) }}' \
    --arg cancel '${{ github.event_name == '\''pull_request'\'' && github.run_attempt == '\''1'\'' }}' \
    '.concurrency == {group: $group, "cancel-in-progress": $cancel} and (.jobs.lint | has("concurrency") | not)' >/dev/null
}

# Admit only the complete, unconditional, read-only native lint job declared in $1.
check() {
  # shellcheck disable=SC2016 # GitHub expressions are literal configuration data.
  yq -o=json '.' "$1" | jq -e --arg lint_success_required "$lint_success_required" '
    ([.jobs["client-ordinary"].steps[] | select(.run? == "bash tools/local-lint-workflow.test.sh")] |
      length == 1 and (.[0] |
        (has("if") or has("continue-on-error") or has("shell") | not))) and
    (.jobs["ci-required-checks"].needs | index("lint")) != null and
    (.jobs["ci-required-checks"].steps[-1].with["job-results"] |
      contains($lint_success_required)) and
    (.jobs.lint |
      (has("uses") | not) and ."runs-on" == "ubuntu-latest" and
      .permissions == {contents:"read"} and (has("secrets") | not) and
      (has("if") or has("continue-on-error") | not) and
      ([.steps[] | select(.uses? | strings | startswith("actions/checkout@"))] |
        length == 1 and .[0].with["persist-credentials"] == false) and
      ([.steps[] | select(.uses? | strings | startswith("oxsecurity/megalinter/flavors/go@"))] |
        length == 1 and (.[0] |
          .uses == "oxsecurity/megalinter/flavors/go@f2fe8c1cba37091848df3e524066c8c23ef353ed" and
          (has("if") or has("continue-on-error") | not) and
          .env.DEFAULT_WORKSPACE == "." and .env.VALIDATE_ALL_CODEBASE == true and
          .env.MEGALINTER_CONFIG == "${{ github.workspace }}/.mega-linter.yml" and
          .env.ACTION_ACTIONLINT_ARGUMENTS == "-ignore code-quality" and
          .env.APPLY_FIXES == "none" and .env.GOTOOLCHAIN == "local")) and
      ([.steps[] | (.env // {}) | keys[] | select(test("TOKEN|SECRET|PRIVATE_KEY"))] | length) == 0) and
    ([((.env // {}), .jobs.lint) | .. | strings |
      select(test("(?i)\\bsecrets\\b|\\bgithub[[:space:]]*(\\.[[:space:]]*token|\\[)|tojson[[:space:]]*\\([[:space:]]*github\\b"))] | length) == 0
  ' >/dev/null
}

check_queue_config() {
  yq -o=json '.' "$1" | jq -e \
    --arg message 'unexpected key "queue" for "concurrency" section' \
    '. == {paths:{".github/workflows/**":{ignore:[$message]}}}' >/dev/null
}

check_main() {
  local lint_job
  lint_job=$(yq -o=json -I=0 '.jobs.lint' "$ci_workflow")
  # shellcheck disable=SC2016 # GitHub expressions are literal configuration data.
  yq -o=json '.' "$1" | jq -e --argjson lint_job "$lint_job" \
    --arg group 'lint-${{ github.repository }}-${{ github.ref }}-${{ github.workflow }}-false' '
    ($lint_job + {concurrency: {group: $group, "cancel-in-progress": true}}) as $main_lint_job |
    del(.name) == {on: {push: {branches: ["main"]}}, permissions: {}, jobs: {lint: $main_lint_job}}
  ' >/dev/null
}

check_queue_config "$root/.github/actionlint.yaml" || {
  echo 'FAIL: actionlint must retain only the workflow-scoped queue exception in its configuration' >&2
  exit 1
}

check_pr_concurrency "$ci_workflow" || {
  echo 'FAIL: CI concurrency must isolate manual retries, merge groups and different pull requests' >&2
  exit 1
}

check "$ci_workflow" || {
  echo 'FAIL: local lint must cover the complete repository without fixes or write credentials' >&2
  exit 1
}
check_main "$main_workflow" || {
  echo 'FAIL: pushes to main must run the same read-only lint job as CI' >&2
  exit 1
}

for mutation in \
  'del(.concurrency)' \
  '.concurrency["cancel-in-progress"] = true' \
  '.concurrency.group |= sub("github.event.pull_request.number", "github.workflow")' \
  '.concurrency.group |= sub(" && github.run_attempt == '\''1'\''", "")' \
  '.concurrency.group |= sub("github.run_id", "github.ref")' \
  '.jobs.lint.concurrency = .concurrency'; do
  yq "$mutation" "$ci_workflow" >"$scratch/workflow.yaml"
  if check_pr_concurrency "$scratch/workflow.yaml"; then
    echo "FAIL: accepted CI concurrency mutation: $mutation" >&2
    exit 1
  fi
done

# shellcheck disable=SC2016 # GitHub expressions remain literal mutant data.
for mutation in \
  'del(.jobs.lint)' \
  '.jobs.lint.permissions.contents = "write"' \
  '.jobs.lint.secrets.APP_PRIVATE_KEY = "secret"' \
  '.jobs.lint.if = "false"' \
  '.jobs.lint["continue-on-error"] = true' \
  '(.jobs.lint.steps[] | select(.env.APPLY_FIXES)).env.APPLY_FIXES = "all"' \
  '(.jobs.lint.steps[] | select(.env.DEFAULT_WORKSPACE)).env.DEFAULT_WORKSPACE = "server"' \
  '(.jobs.lint.steps[] | select(.env.MEGALINTER_CONFIG)).env.MEGALINTER_CONFIG = "server/.mega-linter.yml"' \
  '(.jobs.lint.steps[] | select(.env.APPLY_FIXES))["continue-on-error"] = true' \
  '(.jobs.lint.steps[] | select(.env.APPLY_FIXES)).if = "false"' \
  '(.jobs.lint.steps[] | select(.env.APPLY_FIXES)).env.ACTION_ACTIONLINT_ARGUMENTS = "-ignore .*"' \
  '.jobs.lint.env.PAT = "${{ secrets.APP_PRIVATE_KEY }}"' \
  '.jobs["ci-required-checks"].steps[-1].with["job-results"] |= (split(strenv(lint_success_required)) | join(""))' \
  '.jobs["ci-required-checks"].steps[-1].with["job-results"] |= (split(strenv(lint_success_required)) | join("${{ needs.lint.result }}"))' \
  '(.jobs.lint.steps[] | select(.env.APPLY_FIXES)).env.PAT = "${{ secrets.APP_PRIVATE_KEY }}"' \
  '.env.PAT = "${{ secrets.APP_PRIVATE_KEY }}"' \
  '.jobs.lint.env.PAT = "${{ GITHUB.TOKEN }}"' \
  '.jobs.lint.env.PAT = "${{ github[format('"'"'tok{0}'"'"', '"'"'en'"'"')] }}"' \
  '.jobs.lint.env.PAT = "${{ github['"'"'token'"'"'] }}"' \
  '.jobs.lint.env.PAT = "${{ toJson(Secrets) }}"' \
  '.jobs["client-ordinary"].steps |= map(select(.run != "bash tools/local-lint-workflow.test.sh"))' \
  '(.jobs["client-ordinary"].steps[] | select(.run == "bash tools/local-lint-workflow.test.sh")).if = "false"' \
  '(.jobs["client-ordinary"].steps[] | select(.run == "bash tools/local-lint-workflow.test.sh"))["continue-on-error"] = true' \
  '(.jobs["client-ordinary"].steps[] | select(.run == "bash tools/local-lint-workflow.test.sh")).shell = "true {0}"' \
  '.jobs["ci-required-checks"].needs |= map(select(. != "lint"))'; do
  lint_success_required="$lint_success_required" yq "$mutation" "$ci_workflow" >"$scratch/workflow.yaml"
  if check "$scratch/workflow.yaml"; then
    echo "FAIL: accepted lint boundary mutation: $mutation" >&2
    exit 1
  fi
done

for mutation in \
  '.on.push.branches = ["next"]' \
  '.on.push.paths = ["server/**"]' \
  '.permissions.contents = "write"' \
  '.jobs.lint.if = "false"' \
  '(.jobs.lint.steps[] | select(.env.APPLY_FIXES)).env.VALIDATE_ALL_CODEBASE = false'; do
  yq "$mutation" "$main_workflow" >"$scratch/main-workflow.yaml"
  if check_main "$scratch/main-workflow.yaml"; then
    echo "FAIL: accepted main lint mutation: $mutation" >&2
    exit 1
  fi
done

for mutation in '.paths = {}' '.paths[".github/workflows/**"].ignore += [".*"]'; do
  yq "$mutation" "$root/.github/actionlint.yaml" >"$scratch/actionlint.yaml"
  if check_queue_config "$scratch/actionlint.yaml"; then
    echo "FAIL: accepted queue exception mutation: $mutation" >&2
    exit 1
  fi
done
echo 'TEST PASS -- local lint retains scope, read-only credentials and required routing'
