#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
guard=$root/tools/native-acceptance-workflow-guard.sh
bash "$guard"
# The fixture's test and executable share one cold compilation graph. A test
# without the executable's path flags recompiles its large Kubernetes graph.
if ! grep -Fxq "    && go -C /source/tools/gameserver-commit-trial test -mod=readonly -trimpath -buildvcs=false ./cmd/nativefixture \\" "$root/server/Dockerfile.nakama-native" ||
  ! grep -Fxq '    && go -C /source/tools/gameserver-commit-trial build -mod=readonly -trimpath -buildvcs=false -o /out/gameserver-fixture ./cmd/nativefixture' "$root/server/Dockerfile.nakama-native"; then
  echo 'FAIL: native fixture test and build must share their reproducible compilation flags' >&2
  exit 1
fi
# CI builds this stage for every check, so nothing in it may go missing.
cat >"$scratch/checks" <<'STAGE'
FROM source AS checks
RUN GOBIN=/out go install golang.org/x/vuln/cmd/govulncheck@v1.7.0
RUN case "$RUNTIME_PROFILE" in \
      native) graph=nakama-runtime/go.mod; tags=war_native_trial ;; \
      issued|issued-spire) cd nakama-issued-runtime; graph=go.mod; tags=war_native_trial,war_issued_trial; \
        if [ "$RUNTIME_PROFILE" = issued-spire ]; then tags="$tags,war_issued_spire"; fi; \
        go test -race -mod=readonly ./cmd/nakama \
        && go vet -tags="$tags" -mod=readonly ./cmd/nakama || exit 1 ;; \
      *) exit 1 ;; \
    esac \
    && GOFLAGS="-mod=readonly -modfile=$graph" /out/govulncheck -tags "$tags" \
      github.com/heroiclabs/nakama/v3 ./cmd/nakama \
    && GOFLAGS="-mod=readonly -modfile=$graph" /out/govulncheck -tags "$tags" -test \
      github.com/devantler-tech/world-at-ruin/server/internal/nakamatrial \
    && go test -mod=readonly -modfile="$graph" -tags="$tags" \
      github.com/devantler-tech/world-at-ruin/server/internal/nakamacapabilityprobe \
      github.com/devantler-tech/world-at-ruin/server/internal/nakamazonecustodyprobe \
    && go vet -mod=readonly -modfile="$graph" -tags="$tags" \
      github.com/devantler-tech/world-at-ruin/server/internal/nakamatrial

STAGE
if ! diff "$scratch/checks" <(sed -n '/^FROM source AS checks$/,/^$/p' "$root/server/Dockerfile.nakama-native"); then
  echo 'FAIL: the native checks changed; review them and update this copy' >&2
  exit 1
fi
if ! grep -Fxq 'COPY --from=build /source/server/nakamalease/testdata/golden_lease_v4.json ./nakamalease/testdata/' \
  "$root/server/Dockerfile.nakama-native"; then
  echo 'FAIL: native acceptance image must include the historical lease fixture' >&2
  exit 1
fi
yq -o=json '.' "$root/.github/workflows/ci.yaml" >"$scratch/base.json"
# shellcheck disable=SC2016 # Mutation expressions, not shell interpolation.
mutations=(
  'del(.jobs["nakama-native"])'
  '.jobs["ci-required-checks"].needs |= map(select(. != "nakama-native"))'
  'del(.jobs["nakama-native-contracts"])'
  '.jobs["ci-required-checks"].needs |= map(select(. != "nakama-native-contracts"))'
  '.jobs["ci-required-checks"].steps[-1].with["job-results"] |= sub("needs.nakama-native-contracts.result[^}]*";"needs.nakama-native-contracts.result ")'
  '.jobs["ci-required-checks"].steps[-1].with["job-results"] |= sub("needs.nakama-native.result[^}]*";"needs.nakama-native.result ")'
  '.jobs["nakama-native-contracts"].strategy.matrix.include |= map(select(.arch == "amd64"))'
  '.jobs["nakama-native-contracts"].if="false"'
  '.jobs["nakama-native-contracts"].steps[1].run="true"'
  '.jobs["nakama-native"].strategy.matrix.arch=["amd64"]'
  '.jobs["nakama-native"].strategy.matrix.profile=["native","issued-spire"]'
  '.jobs["nakama-native"].strategy.matrix.profile=["native","issued"]'
  '.jobs["nakama-native"].strategy.matrix.part=["checks"]'
  '.jobs["nakama-native"].strategy.matrix.part=["acceptance"]'
  '.jobs["nakama-native"].strategy["fail-fast"]=true'
  '.jobs["nakama-native"].if="false"'
  '.jobs["nakama-native"]["continue-on-error"]=true'
  '.jobs["nakama-native"].steps[1].if="false"'
  '.jobs["nakama-native"].steps[1]["continue-on-error"]=true'
  '.jobs["nakama-native"].steps[1].with.target="source"'
  '.jobs["nakama-native"].steps[1].with["cache-from"]="type=gha"'
  '.jobs["nakama-native"].steps[2].if="false"'
  '.jobs["nakama-native"].steps[2].with["cache-from"]="type=gha"'
  '.jobs["nakama-native"].steps[2].with["build-args"]="EXPERIMENTAL=false"'
  '.jobs["nakama-native"].steps[2].with.context="server"'
  '.jobs["nakama-native"].steps[3].env.IMAGE_ID="stale:latest"'
  '.jobs["nakama-native"].steps[3].env.WAR_NATIVE_WORKERS="1"'
  '.jobs["nakama-native"].steps[3].env.NATIVE_PROFILE="native"'
  '.jobs["nakama-native"].steps[3].if="always()"'
  '.jobs["nakama-native"].steps[3]["continue-on-error"]=true'
  '.jobs["nakama-native"].steps[3].run += " || true"'
  '.jobs["nakama-native"].steps[3].shell="true {0}"'
)
for mutation in "${mutations[@]}"; do
  jq "$mutation" "$scratch/base.json" >"$scratch/mutated.json"
  if cmp -s "$scratch/base.json" "$scratch/mutated.json"; then
    echo 'FAIL: no-op native workflow mutation' >&2
    exit 1
  fi
  if bash "$guard" "$scratch/mutated.json"; then
    echo "FAIL: accepted native workflow mutation $mutation" >&2
    exit 1
  fi
done
echo "TEST PASS: complete native workflow rejects ${#mutations[@]} omissions, stale images and masked execution"
