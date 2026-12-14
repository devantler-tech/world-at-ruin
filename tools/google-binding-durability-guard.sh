#!/usr/bin/env bash
# Preserve every server schema ledger and its historical fixtures against the
# reviewed base, then execute each family's registered production-reader test
# against every historical fixture. Shared by local validation and Server CI.
set -euo pipefail
export LC_ALL=C

ADDRESS_CONTRACT='server/nakamaauth/testdata/golden_google_identity_address_v1.json'
FORMAT_LOCK='tools/retained-json.sha256'
SCRATCH_DIR=''
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/file-inspection.sh
source "$SCRIPT_DIR/file-inspection.sh"

# fail prints the supplied refusal reason to stderr and exits unsuccessfully.
fail() {
  printf 'Server save durability guard: FAIL — %s\n' "$1" >&2
  exit 1
}

# cleanup removes only this invocation's temporary comparison files on exit.
cleanup() {
  if [ -n "$SCRATCH_DIR" ] && [ -d "$SCRATCH_DIR" ]; then
    rm -rf "$SCRATCH_DIR"
  fi
}

# require_file refuses missing paths and symbolic links in any path component.
require_file() {
  local path="$1"
  case "$(inspect_regular_file "$path")" in
  ok) return ;;
  missing) fail "$path was deleted or is missing" ;;
  symlink) fail "$path must not depend on a symbolic link" ;;
  *) fail "$path could not be inspected" ;;
  esac
}

# read_versions emits a ledger's consecutive versions or refuses it by label.
read_versions() {
  local file="$1" label="$2"
  # One canonical positive decimal version per line, starting at one. Reject
  # malformed input instead of silently filtering it into an empty history.
  awk '
		$0 !~ /^[1-9][0-9]*$/ || $0 != NR { exit 1 }
		{ print }
		END { if (NR == 0) exit 1 }
	' "$file" || fail "$label has an empty, malformed or non-contiguous schema ledger"
}

# ledger_paths selects conventionally named server ledgers from stdin paths.
ledger_paths() {
  awk '/^server\/([a-zA-Z0-9_-]+\/)+testdata\/shipped_[a-z0-9_]+_versions\.txt$/ { print }'
}

# validate_fixture requires one object or a nonempty object array at the given schema.
validate_fixture() {
  local golden="$1" version="$2"
  require_file "$golden"
  # A fixture is exactly one document, or a nonempty set of shapes for the
  # same schema. Domain validity and zero-loss reads belong to the store tests.
  jq -e -s --argjson version "$version" '
		def document: type == "object" and .schema == $version;
		length == 1 and (.[0] |
			if type == "array" then length > 0 and all(.[]; document)
			else document end)
	' "$golden" >/dev/null 2>&1 || fail "$golden is not a complete schema-$version fixture"
}

# guard_family validates one ledger's fixtures and preserves its base history.
guard_family() {
  local base="$1" ledger="$2" stem prefix version golden
  require_file "$ledger"
  read_versions "$ledger" "$ledger" >"$SCRATCH_DIR/head-versions"
  stem="${ledger##*/shipped_}"
  stem="${stem%_versions.txt}"
  prefix="${ledger%/*}/golden_${stem}_v"
  while IFS= read -r version; do
    validate_fixture "${prefix}${version}.json" "$version"
  done <"$SCRATCH_DIR/head-versions"

  if ! grep -Fxq "$ledger" "$SCRATCH_DIR/base-ledgers"; then
    return
  fi
  git show "$base:$ledger" >"$SCRATCH_DIR/base-ledger" ||
    fail "could not read $ledger at base commit $base"
  read_versions "$SCRATCH_DIR/base-ledger" "$ledger at base" >"$SCRATCH_DIR/base-versions"
  while IFS= read -r version; do
    grep -Fxq "$version" "$SCRATCH_DIR/head-versions" ||
      fail "$ledger removed shipped schema $version"
    golden="${prefix}${version}.json"
    git show "$base:$golden" >"$SCRATCH_DIR/base-golden" ||
      fail "$golden is missing or unreadable at base commit $base"
    cmp -s "$SCRATCH_DIR/base-golden" "$golden" ||
      fail "$golden changed after it shipped — historical fixtures are immutable"
  done <"$SCRATCH_DIR/base-versions"
}

# register_persisted_families binds each collection literal to its own ledger.
# A sibling mapping names the collection explicitly because collection names and
# family names differ. Mappings become immutable once present in the reviewed base.
register_persisted_families() {
  local base="$1" file dir name ledger mapping scanner
  : >"$SCRATCH_DIR/registrations"
  while IFS= read -r ledger; do
    mapping="${ledger%_versions.txt}_collection.txt"
    require_file "$mapping"
    name="$(awk '
			NR != 1 || $0 !~ /^world_at_ruin_[a-z0-9_]+$/ { exit 1 }
			{ print }
			END { if (NR != 1) exit 1 }
		' "$mapping")" || fail "$mapping has an empty or malformed collection mapping"
    if grep -Fxq "$mapping" "$SCRATCH_DIR/base-paths"; then
      git show "$base:$mapping" >"$SCRATCH_DIR/base-mapping" ||
        fail "could not read $mapping at base commit $base"
      cmp -s "$SCRATCH_DIR/base-mapping" "$mapping" ||
        fail "$mapping collection mapping changed after it shipped"
    fi
    dir="${ledger%/testdata/*}"
    printf '%s\t%s\n' "$dir" "$name" >>"$SCRATCH_DIR/registrations"
  done <"$SCRATCH_DIR/head-ledgers"

  # Decode actual Go string tokens, including interpreted escapes. Comments and
  # collection-looking substrings inside larger strings are data. This lexical
  # check does not evaluate constructed names; store review still covers those.
  scanner="$SCRATCH_DIR/collection-literals"
  go build -o "$scanner" "$SCRIPT_DIR/server-collection-literals/main.go" ||
    fail 'collection literal scanner did not compile'
  while IFS= read -r file; do
    [ -f "$file" ] || continue
    dir="${file%/*}"
    # Capture the scanner in the foreground so lexical/read errors cannot be
    # hidden by process substitution and mistaken for an empty inventory.
    "$scanner" "$file" >"$SCRATCH_DIR/collection-names" ||
      fail "could not scan collection literals in $file"
    while IFS= read -r name; do
      grep -Fxq "$(printf '%s\t%s' "$dir" "$name")" "$SCRATCH_DIR/registrations" ||
        fail "$dir names Nakama collection $name but registers no schema ledger for that collection ($dir/testdata/shipped_<family>_collection.txt) — every persisted server family must join this gate"
    done <"$SCRATCH_DIR/collection-names"
  done < <(awk '/^server\/.*\.go$/ && !/_test\.go$/ { print }' "$SCRATCH_DIR/head-paths")
}

# register_write_sites inventories persistence references independently of
# collection spelling. The manifest binds each site to its declared schemas;
# multiple families may share a physical collection or one atomic batch.
register_write_sites() {
  local manifest='server/persisted-write-sites.txt' scanner file site ledger
  require_file "$manifest"
  awk '
		/^[[:space:]]*(#|$)/ { next }
		NF < 2 || $1 !~ /^server\/([A-Za-z0-9_-]+\/)*[A-Za-z0-9_.-]+\.go\|[A-Za-z0-9_.]+\|(StorageWrite|RecordWrite)\|[1-9][0-9]*$/ || seen[$1]++ { exit 1 }
		{
			for (i = 2; i <= NF; i++) {
				if ($i !~ /^server\/([A-Za-z0-9_-]+\/)+testdata\/shipped_[a-z0-9_]+_versions\.txt$/ || pair[$1 SUBSEP $i]++) exit 1
				print $1 "\t" $i
			}
		}
	' "$manifest" >"$SCRATCH_DIR/write-registrations" || fail "$manifest has malformed or duplicate write-site registrations"
  while IFS=$'\t' read -r site ledger; do
    grep -Fxq "$ledger" "$SCRATCH_DIR/head-ledgers" || fail "$site registers missing schema ledger $ledger"
  done <"$SCRATCH_DIR/write-registrations"
  scanner="$SCRATCH_DIR/write-sites"
  go build -o "$scanner" "$SCRIPT_DIR/server-write-sites/main.go" || fail 'write-site scanner did not compile'
  : >"$SCRATCH_DIR/write-sites-found"
  while IFS= read -r file; do
    [ -f "$file" ] || continue
    "$scanner" "$file" >>"$SCRATCH_DIR/write-sites-found" || fail "could not scan persistence write sites in $file"
  done < <(awk '/^server\/.*\.go$/ && !/_test\.go$/ { print }' "$SCRATCH_DIR/head-paths")
  sort -u "$SCRATCH_DIR/write-sites-found" >"$SCRATCH_DIR/write-sites-sorted"
  awk '{ print $1 }' "$SCRATCH_DIR/write-registrations" | sort -u >"$SCRATCH_DIR/write-sites-registered"
  comm -23 "$SCRATCH_DIR/write-sites-sorted" "$SCRATCH_DIR/write-sites-registered" >"$SCRATCH_DIR/write-sites-missing"
  [ ! -s "$SCRATCH_DIR/write-sites-missing" ] || fail "unregistered persistence write site: $(head -n 1 "$SCRATCH_DIR/write-sites-missing")"
  comm -13 "$SCRATCH_DIR/write-sites-sorted" "$SCRATCH_DIR/write-sites-registered" >"$SCRATCH_DIR/write-sites-stale"
  [ ! -s "$SCRATCH_DIR/write-sites-stale" ] || fail "stale persistence write-site registration: $(head -n 1 "$SCRATCH_DIR/write-sites-stale")"
}

# main anchors discovery to BASE_SHA and checks every base or candidate family.
main() {
  local base="${BASE_SHA:-}" ledger count=0
  [ -n "$base" ] || fail 'BASE_SHA is unset — cannot anchor shipped server schemas'
  base="$(git rev-parse --verify "$base^{commit}" 2>/dev/null)" ||
    fail 'base commit is not present in the checkout'
  SCRATCH_DIR="$(mktemp -d)"
  trap cleanup EXIT

  # The base inventory survives deletion of an entire candidate package.
  # Include untracked additions for the same local pre-commit validation path.
  git ls-tree -r --name-only "$base" -- server "$FORMAT_LOCK" >"$SCRATCH_DIR/base-paths"
  # Only the pre-existing legacy fixtures use released formatting instead of Prettier.
  if grep -Fxq "$FORMAT_LOCK" "$SCRATCH_DIR/base-paths"; then
    require_file "$FORMAT_LOCK"
    git show "$base:$FORMAT_LOCK" >"$SCRATCH_DIR/base-format-lock" ||
      fail "could not read $FORMAT_LOCK at base commit $base"
    cmp -s "$SCRATCH_DIR/base-format-lock" "$FORMAT_LOCK" ||
      fail "$FORMAT_LOCK changed after adoption — the legacy JSON format contract is immutable"
  fi
  git ls-files --cached --others --exclude-standard -- server >"$SCRATCH_DIR/head-paths"
  ledger_paths <"$SCRATCH_DIR/base-paths" >"$SCRATCH_DIR/base-ledgers"
  ledger_paths <"$SCRATCH_DIR/head-paths" >"$SCRATCH_DIR/head-ledgers"
  sort -u "$SCRATCH_DIR/base-ledgers" "$SCRATCH_DIR/head-ledgers" >"$SCRATCH_DIR/ledgers"
  [ -s "$SCRATCH_DIR/ledgers" ] || fail 'no server schema ledgers were discovered'
  while IFS= read -r ledger; do
    guard_family "$base" "$ledger"
    count=$((count + 1))
  done <"$SCRATCH_DIR/ledgers"

  # A persisted family is registered by the code that persists it, so a store
  # without a ledger is refused instead of never being discovered.
  register_persisted_families "$base"
  register_write_sites

  # Identity addressing has its own immutable fixture outside a version ledger.
  require_file "$ADDRESS_CONTRACT"
  if grep -Fxq "$ADDRESS_CONTRACT" "$SCRATCH_DIR/base-paths"; then
    git show "$base:$ADDRESS_CONTRACT" >"$SCRATCH_DIR/base-address" ||
      fail "could not read $ADDRESS_CONTRACT at base commit $base"
    cmp -s "$SCRATCH_DIR/base-address" "$ADDRESS_CONTRACT" ||
      fail "$ADDRESS_CONTRACT identity address contract changed after it shipped"
  elif grep -Fxq 'server/nakamaauth/testdata/shipped_google_binding_versions.txt' "$SCRATCH_DIR/base-ledgers"; then
    fail "$ADDRESS_CONTRACT is missing at base — the shipped identity contract was unanchored"
  fi
  while IFS= read -r ledger; do
    bash "$SCRIPT_DIR/server-reader-contract.sh" "$ledger" "$SCRATCH_DIR" ||
      fail "$ledger does not have a verified historical reader contract"
  done <"$SCRATCH_DIR/ledgers"
  printf 'Server save durability guard: PASS — %d schema families retain their complete history\n' "$count"
}

main "$@"
