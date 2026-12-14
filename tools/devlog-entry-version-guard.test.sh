#!/usr/bin/env bash
# Proves tools/devlog-entry-version-guard.sh refuses exactly the mislabelling it
# claims to, and nothing else.
#
# Three layers, kept apart on purpose. Comparison logic is driven through the
# sourced functions; the decision is driven end-to-end against real commits and
# real tags, because that is where a wrong diff mode or an unfetched tag list
# would hide; and the CI wiring is asserted separately, since a guard that is
# correct but unwired passes every one of its own tests.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$ROOT/tools/devlog-entry-version-guard.sh"
WORKFLOW="$ROOT/.github/workflows/ci.yaml"

failures=0

t_fail() {
  printf 'dev-log entry version guard test: FAIL — %s\n' "$1" >&2
  failures=$((failures + 1))
}

# --- Layer 1: comparison logic --------------------------------------------
# Exercise the production functions rather than a copy, so drift is impossible.
# shellcheck source=/dev/null
source "$GUARD"

expect_gt() {
  version_gt "$1" "$2" || t_fail "expected $1 > $2"
}
expect_not_gt() {
  ! version_gt "$1" "$2" || t_fail "expected $1 to NOT be > $2"
}

expect_gt 0.61.5 0.61.4
expect_gt 0.62.0 0.61.9
expect_gt 1.0.0 0.99.99
# The distinction a lexical compare gets wrong. Corrections and pre-release
# declarations are judged by it, so 0.9.0 must not outrank 0.10.0.
expect_gt 0.10.0 0.9.0
expect_not_gt 0.9.0 0.10.0
# Equality is not "ahead".
expect_not_gt 0.61.4 0.61.4
expect_not_gt 0.59.0 0.60.0

[ "$(printf '0.58.0\n0.61.4\n0.9.0\n' | newest_version)" = '0.61.4' ] ||
  t_fail 'newest_version did not pick the highest version'
# A tag list carrying nothing usable must come back empty so the caller can fail
# closed, rather than silently choosing a bogus baseline.
[ -z "$(printf 'not-a-version\n\n' | newest_version)" ] ||
  t_fail 'newest_version accepted a non-version'

is_version 0.61.4 || t_fail 'is_version rejected a valid version'
! is_version 'v0.61.4' || t_fail 'is_version accepted a leading v'
! is_version '0.61' || t_fail 'is_version accepted a two-component version'

# oldest_version picks the FIRST release containing a change, so the same
# numeric comparison has to hold in the other direction: lexically "0.10.0"
# sorts below "0.9.0", which would name the wrong release as the one that
# shipped a change.
[ "$(printf '0.61.4\n0.9.0\n0.10.0\n' | oldest_version)" = '0.9.0' ] ||
  t_fail 'oldest_version did not pick the lowest version'
[ "$(printf '0.10.0\n0.60.0\n' | oldest_version)" = '0.10.0' ] ||
  t_fail 'oldest_version compared lexically rather than numerically'
[ -z "$(printf 'not-a-version\n\n' | oldest_version)" ] ||
  t_fail 'oldest_version accepted a non-version'

# --- Layer 2: the decision, against real commits and tags -----------------
# Builds a repository whose newest release is v0.61.4 and whose history already
# holds a long-shipped entry, then runs the guard as CI runs it.
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

# Fixtures carry realistic prose on purpose. A stub entry is small enough that
# the version string dominates it, so git scores a move between two versions
# below the rename threshold and reports delete-plus-add — which would make the
# rename case below pass no matter how the guard asks for its diff. Real entries
# are several sentences, and at that size a move IS detected as a rename, which
# is the condition that case has to reproduce.
entry() {
  printf '{\n\t"date": "2026-07-27",\n\t"notes": [\n\t\t"%s",\n\t\t"%s"\n\t],\n\t"title": "The wanderer gains a visible improvement",\n\t"version": "%s"\n}\n' \
    'The ground under the Reach used to read as a single flat sheet of noise, with nothing to tell one stretch of it apart from another as you walked.' \
    'Stone now breaks into slabs with seams between them, so the surface has edges to catch the light and a sense of scale underfoot.' \
    "$1"
}

repo="$scratch/repo"
mkdir -p "$repo/client/devlog"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name t
# The same entry with a shipped_in declaration, for the pre-release cases.
declared_entry() {
  entry "$1" | jq -S --tab --arg s "$2" '. + {shipped_in: $s}'
}

entry 0.58.0 >"$repo/client/devlog/0.58.0.json"
# A second base entry on a version no tag ever names. The declaration cases edit
# this one IN PLACE: a declaration lands on an entry that shipped long ago, which
# the added-only rule leaves unchecked, so adding a fresh file instead would test
# the new-entry rule rather than the declaration.
entry 0.58.5 >"$repo/client/devlog/0.58.5.json"
git -C "$repo" add -A
git -C "$repo" commit -qm 'base'
base="$(git -C "$repo" rev-parse HEAD)"
for t in v0.58.0 v0.59.0 v0.61.4; do git -C "$repo" tag "$t"; done

# Runs the guard over a working tree that has `$1` staged on top of the base.
# Each case commits, so the guard sees a real added-file diff.
run_case() {
  local out rc=0
  out="$(cd "$repo" && BASE_SHA="$base" bash "$GUARD" 2>&1)" || rc=$?
  printf '%s' "$out"
  return $rc
}

reset_tree() {
  git -C "$repo" reset -q --hard "$base"
  git -C "$repo" clean -qfd
}

commit_all() {
  git -C "$repo" add -A
  git -C "$repo" commit -qm "$1"
}

expect_pass() {
  local out rc=0
  out="$(run_case)" || rc=$?
  [ "$rc" -eq 0 ] || t_fail "$1: expected a pass, got rc=$rc: $out"
}

# A control that fails for the wrong reason proves nothing, so every refusal is
# matched on its message and not merely on a non-zero status.
expect_fail_matching() {
  local label="$1" needle="$2" out rc=0
  out="$(run_case)" || rc=$?
  if [ "$rc" -eq 0 ]; then
    t_fail "$label: expected a refusal, but the guard passed"
  elif ! printf '%s' "$out" | grep -qF "$needle"; then
    t_fail "$label: refused for the wrong reason — wanted '$needle', got: $out"
  fi
}

# GREEN: what a correct author writes — a file named for the change, carrying the
# placeholder the release build stamps.
reset_tree
entry next >"$repo/client/devlog/slabs-hold-weight.json"
commit_all 'a placeholder entry'
expect_pass 'a new entry carrying next'

# The refusal every numbered new entry gets. Matched on the command that fixes
# it: a refusal that does not say what to do is not actionable.
NUMBERED_REFUSAL='then set its "version" to "next"'

# RED, and the case that retires the old rule. 0.61.5 is above every release —
# exactly what the guard used to accept — and is still a prediction a sibling
# release can overtake before this merges (#467).
reset_tree
entry 0.61.5 >"$repo/client/devlog/0.61.5.json"
commit_all 'a numbered entry above every release'
expect_fail_matching 'a numbered entry above every release' "$NUMBERED_REFUSAL"

# RED: the observed #427 failure — the predicted version was cut while the
# branch was in flight, so the entry names a build that shipped without it.
reset_tree
entry 0.61.4 >"$repo/client/devlog/0.61.4.json"
commit_all 'entry equal to newest release'
expect_fail_matching 'entry equal to the newest release' "$NUMBERED_REFUSAL"

# RED: the observed #412 failure — a sibling released ahead, leaving the entry
# below. The refusal names the exact rename to run.
reset_tree
entry 0.59.0 >"$repo/client/devlog/0.59.0.json"
commit_all 'entry below newest release'
expect_fail_matching 'refusal names the fix' \
  'git mv client/devlog/0.59.0.json client/devlog/<words-for-the-change>.json'

# RED, and the reason rename detection must be off. Entry files are
# near-identical in shape, so git reports a moved entry as R rather than A; with
# detection on, a shipped entry moved onto another number is never examined.
reset_tree
git -C "$repo" mv client/devlog/0.58.0.json client/devlog/0.59.0.json
entry 0.59.0 >"$repo/client/devlog/0.59.0.json"
commit_all 'rename a shipped entry onto another number'
expect_fail_matching 'renamed entry landing on another number' "$NUMBERED_REFUSAL"

# RED: the one way a placeholder can lie. Converting a shipped entry to "next"
# makes the stamp date it by THIS change, a later release than the one that
# carried it.
REDATE_REFUSAL='also removes an existing entry'
reset_tree
git -C "$repo" mv client/devlog/0.58.0.json client/devlog/slabs-hold-weight.json
entry next >"$repo/client/devlog/slabs-hold-weight.json"
commit_all 'convert a shipped entry to a placeholder'
expect_fail_matching 'a shipped entry converted to a placeholder' "$REDATE_REFUSAL"

# GREEN control for that rule: an exact rename is the one move the stamp follows
# back to the original add, so a placeholder already on main may be renamed as
# long as its bytes are untouched. Measured against its own base, where the
# placeholder already exists.
reset_tree
entry next >"$repo/client/devlog/slabs-hold-weight.json"
commit_all 'a placeholder lands'
placeholder_base="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" mv client/devlog/slabs-hold-weight.json client/devlog/slabs-bear-weight.json
commit_all 'rename it, bytes untouched'
exact_out='' exact_rc=0
exact_out="$(cd "$repo" && BASE_SHA="$placeholder_base" HEAD_SHA="$(git -C "$repo" rev-parse HEAD)" bash "$GUARD" 2>&1)" ||
  exact_rc=$?
[ "$exact_rc" -eq 0 ] ||
  t_fail "an exact rename of a placeholder was refused: $exact_out"

# RED: the same rename with an edit is a new add, dated by this change.
git -C "$repo" reset -q --hard "$placeholder_base"
git -C "$repo" mv client/devlog/slabs-hold-weight.json client/devlog/slabs-bear-weight.json
entry next | sed 's/catch the light/catch the evening light/' >"$repo/client/devlog/slabs-bear-weight.json"
commit_all 'rename it and edit it'
edited_out='' edited_rc=0
edited_out="$(cd "$repo" && BASE_SHA="$placeholder_base" HEAD_SHA="$(git -C "$repo" rev-parse HEAD)" bash "$GUARD" 2>&1)" ||
  edited_rc=$?
if [ "$edited_rc" -eq 0 ]; then
  t_fail 'a placeholder moved and edited was accepted, so the stamp would re-date it'
elif ! grep -qF "$REDATE_REFUSAL" <<<"$edited_out"; then
  t_fail "a placeholder moved and edited was refused for the wrong reason: $edited_out"
fi

# RED: a placeholder's release is stamped, so a shipped_in on one has no
# never-cut number to explain.
reset_tree
declared_entry next 0.59.0 >"$repo/client/devlog/slabs-hold-weight.json"
commit_all 'a placeholder declaring shipped_in'
expect_fail_matching 'a placeholder declaring shipped_in' 'declares shipped_in — its release is stamped'

# GREEN control, and the reason only ADDED files are checked: correcting the
# prose of an entry that shipped long ago must stay legal. Under a rule that
# looked at every changed entry, this would be refused.
reset_tree
entry 0.58.0 | sed 's/catch the light/catch the light, and a corrected typo/' >"$repo/client/devlog/0.58.0.json"
commit_all 'edit a shipped entry'
expect_pass 'editing an already-released entry'

# GREEN control: a validation-only PR adds no entry by contract and must not be
# made to.
reset_tree
printf 'x\n' >"$repo/unrelated.txt"
commit_all 'no entry at all'
expect_pass 'a change with no dev-log entry'

# GREEN, and the case that pins WHICH commit the diff runs from. A forge builds
# a merge commit for the PR, and BASE_SHA is the base as of the event — so once
# the base moves on, every entry a sibling landed since reads as "added by this
# change". Measured against BASE_SHA directly, this correct PR is refused for
# somebody else's already-released entry. Entries land on most player-visible
# PRs, so that misfire would be routine rather than rare.
reset_tree
git -C "$repo" checkout -q -b sibling
entry 0.61.4 >"$repo/client/devlog/0.61.4.json"
commit_all 'a sibling lands an entry for a release that has since been cut'
git -C "$repo" checkout -q -B pr "$base"
entry next >"$repo/client/devlog/slabs-hold-weight.json"
commit_all 'our own placeholder entry'
git -C "$repo" checkout -q sibling
git -C "$repo" merge -q --no-ff pr -m 'forge merge commit'
expect_pass 'a stale base, with a sibling entry landed since'
git -C "$repo" checkout -q main
git -C "$repo" branch -qD sibling pr

# RED, and the shape that distinguishes a contributor's own merge from the
# forge's merge ref. The current base already carries a released sibling entry;
# the contributor's branch adds only a placeholder, then merges current
# main. HEAD^1 is the contributor's PREVIOUS commit, so blindly diffing from it
# reports the sibling entry as this branch's addition and refuses it.
reset_tree
git -C "$repo" checkout -q -b current-main
entry 0.61.4 >"$repo/client/devlog/0.61.4.json"
commit_all 'a released sibling entry on current main'
current_base="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" checkout -q -B pr "$base"
entry next >"$repo/client/devlog/slabs-hold-weight.json"
commit_all 'our own placeholder entry'
git -C "$repo" merge -q --no-ff current-main -m 'contributor merges current main'
own_head="$(git -C "$repo" rev-parse HEAD)"
own_merge_out=''
own_merge_rc=0
own_merge_out="$(cd "$repo" && BASE_SHA="$current_base" HEAD_SHA="$own_head" bash "$GUARD" 2>&1)" ||
  own_merge_rc=$?
if [ "$own_merge_rc" -ne 0 ]; then
  t_fail "a contributor's own merge should diff from current main, not HEAD^1: $own_merge_out"
fi

# GREEN control for merge_group. Its event head identifies the whole synthetic
# group rather than one PR head, so the shared resolver deliberately falls back
# to merge-base(BASE_SHA, HEAD). In this fixture that is current-main, exactly
# the same base the old HEAD^1 path used; the full group contribution remains
# checked without mistaking the group's head for a PR head.
git -C "$repo" checkout -q -B merge-group "$current_base"
git -C "$repo" merge -q --no-ff pr -m 'merge group'
group_head="$(git -C "$repo" rev-parse HEAD)"
group_out=''
group_rc=0
group_out="$(cd "$repo" && BASE_SHA="$current_base" HEAD_SHA="$group_head" bash "$GUARD" 2>&1)" ||
  group_rc=$?
if [ "$group_rc" -ne 0 ]; then
  t_fail "a merge_group checkout should retain its base-to-group diff: $group_out"
fi
git -C "$repo" checkout -q main
git -C "$repo" branch -qD current-main pr merge-group

# --- Fail-closed cases ----------------------------------------------------
# A checkout that cannot see the tags would make every comparison vacuously
# true. That is what a shallow fetch produces, so it must be an error and not a
# pass — the failure mode this guard would otherwise share with a broken scanner.
reset_tree
entry next >"$repo/client/devlog/slabs-hold-weight.json"
commit_all 'correct entry'
saved_tags="$(git -C "$repo" tag)"
while IFS= read -r t; do [ -n "$t" ] && git -C "$repo" tag -d "$t" >/dev/null; done <<<"$saved_tags"
expect_fail_matching 'no visible release tags' 'refusing to pass vacuously'
while IFS= read -r t; do [ -n "$t" ] && git -C "$repo" tag "$t" "$base"; done <<<"$saved_tags"

# An entry whose version cannot be read is unverifiable, not acceptable.
reset_tree
printf '{ this is not json' >"$repo/client/devlog/0.61.5.json"
commit_all 'unreadable entry'
expect_fail_matching 'unreadable entry' 'declares no readable version'

# A base commit that is absent means the added-file set cannot be computed; a
# guard that shrugged here would pass every PR on a shallow checkout.
missing_base_out=$( (cd "$repo" && BASE_SHA=0000000000000000000000000000000000000000 bash "$GUARD" 2>&1) || true)
printf '%s' "$missing_base_out" | grep -qF 'is not present in the checkout' ||
  t_fail "an absent base commit was not refused: $missing_base_out"

unset_base_out=$( (cd "$repo" && BASE_SHA='' bash "$GUARD" 2>&1) || true)
printf '%s' "$unset_base_out" | grep -qF 'BASE_SHA is unset' ||
  t_fail "an unset BASE_SHA was not refused: $unset_base_out"

# --- Pre-release declarations ---------------------------------------------
# `shipped_in` is how an entry whose version was never cut stops presenting that
# number as a build. It is a claim about a release, so it is proved rather than
# trusted — these pin each way it can be false, because a declaration that is
# merely believed would re-create the mislabelling it exists to remove.
#
# Deliberately placed while `$repo` is still the first fixture: these
# edit a base entry IN PLACE, and the corrections repo below rebinds both `$repo`
# and `$base`, so a case appended after it would silently run against a tree that
# has no 0.58.5 entry and a different tag set.

# GREEN: the entry names the first release cut above its own never-cut version.
reset_tree
declared_entry 0.58.5 0.59.0 >"$repo/client/devlog/0.58.5.json"
commit_all 'declare where a pre-release entry shipped'
expect_pass 'a pre-release entry naming the first release above it'

# RED: a later release also CONTAINS the change, so "some release that has it"
# would accept a whole tail of true-but-wrong answers. Only the first dates it.
reset_tree
declared_entry 0.58.5 0.61.4 >"$repo/client/devlog/0.58.5.json"
commit_all 'declare a later release'
expect_fail_matching 'a declaration naming a later release than the first' 'the first release cut after 0.58.5 is v0.59.0'

# RED: the entry shipped as itself, so there is nothing to redirect a reader to
# and the declaration is false however plausible its target looks.
reset_tree
declared_entry 0.58.0 0.59.0 >"$repo/client/devlog/0.58.0.json"
commit_all 'declare on an entry that was released'
expect_fail_matching 'a declaration on an entry that was itself released' 'was itself released'

# RED: pointing at another version that was never cut moves the false claim
# rather than removing it.
reset_tree
declared_entry 0.58.5 0.58.7 >"$repo/client/devlog/0.58.5.json"
commit_all 'declare a release that was never cut'
expect_fail_matching 'a declaration naming a version that was never released' 'no such release exists'

# RED: a freshly authored entry has not shipped at all, so it cannot know where
# it landed. Without this, declaring shipped_in would be a way around the
# new-entry rule rather than a record of an already-released change.
reset_tree
declared_entry 0.62.0 0.61.4 >"$repo/client/devlog/0.62.0.json"
commit_all 'declare on a brand-new entry'
expect_fail_matching 'a declaration on an entry that has not shipped' 'has not shipped at all'

# --- Corrections: the containment proof -----------------------------------
# A correction names a release that has already happened, so the new-entry rule
# above necessarily refuses it unless it is listed. These cases pin that the alternative proof
# is a REAL check and not an exemption: the same listing that lets a correct
# number through must refuse a wrong one, and an entry that is not listed must
# be unaffected.
#
# Needs its own history. In the repo above every tag sits on the base commit, so
# every commit is contained in every release and containment cannot discriminate.
# Here the feature commit is reachable from v0.60.0 onward but not from v0.58.0,
# which is the shape a real correction is measured against.
repo="$scratch/corrections"
mkdir -p "$repo/client/devlog" "$repo/tools"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com
git -C "$repo" config user.name t
entry 0.58.0 >"$repo/client/devlog/0.58.0.json"
git -C "$repo" add -A
git -C "$repo" commit -qm 'before the feature'
git -C "$repo" tag v0.58.0
printf 'the feature\n' >"$repo/client/feature.txt"
git -C "$repo" add -A
git -C "$repo" commit -qm 'the change an entry describes'
feature="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" tag v0.60.0
printf 'later work\n' >"$repo/client/later.txt"
git -C "$repo" add -A
git -C "$repo" commit -qm 'later, released work'
git -C "$repo" tag v0.61.4
base="$(git -C "$repo" rev-parse HEAD)"
# A commit no release contains — the state a change is in before it ships.
printf 'unreleased\n' >"$repo/client/unreleased.txt"
git -C "$repo" add -A
git -C "$repo" commit -qm 'unreleased work'
unreleased="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" reset -q --hard "$base"

corrections() {
  # reset_tree's `git clean -fd` takes the directory with it, since an empty
  # tools/ is not tracked — so recreate it rather than assuming it survived.
  mkdir -p "$repo/tools"
  printf '# a comment line, and a blank line, are not listings\n\n%s\t%s\tbecause\n' "$1" "$2" \
    >"$repo/tools/devlog-entry-corrections.tsv"
}

# GREEN: the correction this mechanism exists for. 0.60.0 is below the newest
# release 0.61.4 — refused by the ordinary rule — but it is exactly the release
# that first contains the change, which is the stronger property.
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.60.0.json"
corrections client/devlog/0.60.0.json "$feature"
commit_all 'correct a mislabelled entry'
expect_pass 'a correction naming the release that contains its change'

# RED, and the ablation that proves the listing is not an exemption. Same
# listing, same anchor — only the declared version is wrong. If the containment
# comparison were dropped, this would pass and the mechanism would be a hole.
reset_tree
entry 0.59.0 >"$repo/client/devlog/0.59.0.json"
corrections client/devlog/0.59.0.json "$feature"
commit_all 'a correction onto the wrong release'
expect_fail_matching 'a listed correction naming the wrong release' 'first shipped in v0.60.0'

# RED: an anchor whose change has not shipped cannot support a correction —
# there is no release to name, so it is a new entry and carries "next".
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.60.0.json"
corrections client/devlog/0.60.0.json "$unreleased"
commit_all 'a correction anchored to unreleased work'
expect_fail_matching 'a correction anchored to an unreleased commit' 'no release contains that commit'

# RED: an anchor that is not a commit is unverifiable, so it fails closed rather
# than being taken on trust.
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.60.0.json"
corrections client/devlog/0.60.0.json 0000000000000000000000000000000000000000
commit_all 'a correction anchored to a missing commit'
expect_fail_matching 'a correction anchored to a missing commit' 'is not a commit in this checkout'

# RED, and the non-weakening control: a corrections file EXISTS and is valid,
# but it lists a different entry. A listing must cover the one path it names and
# must not read as a general licence for the directory.
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.60.0.json"
corrections client/devlog/0.59.0.json "$feature"
commit_all 'an unlisted entry alongside a valid corrections file'
expect_fail_matching 'an entry that is not the listed one' "$NUMBERED_REFUSAL"

# RED: a listing with no anchor is unusable. Without this it would read as "not
# listed", and the entry would be refused by the ordinary rule — a message about
# renaming, for a listing that actually just needs finishing.
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.60.0.json"
mkdir -p "$repo/tools"
printf 'client/devlog/0.60.0.json\n' >"$repo/tools/devlog-entry-corrections.tsv"
commit_all 'a listing with no anchor commit'
expect_fail_matching 'a listing with no anchor commit' 'with no anchor commit'

# RED: symbolic commit-ish values can resolve successfully, but they do not
# identify the immutable commit the correction describes. In particular, using
# the target release tag would make containment prove only that a release
# contains itself and turn the correction listing into an exemption.
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.60.0.json"
corrections client/devlog/0.60.0.json v0.60.0
commit_all 'a correction anchored to a release tag'
expect_fail_matching 'a correction anchored to a release tag' 'is not a full 40-character commit SHA'

# RED: abbreviated SHAs are commit-ish too, but can become ambiguous as history
# grows and violate the corrections file's full-SHA contract.
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.60.0.json"
corrections client/devlog/0.60.0.json "${feature:0:12}"
commit_all 'a correction anchored to an abbreviated SHA'
expect_fail_matching 'a correction anchored to an abbreviated SHA' 'is not a full 40-character commit SHA'

# GREEN control: an ordinary placeholder entry still passes with a
# corrections file present, so the lookup itself has not broken authoring.
reset_tree
entry next >"$repo/client/devlog/slabs-hold-weight.json"
corrections client/devlog/0.60.0.json "$feature"
commit_all 'a placeholder entry with corrections present'
expect_pass 'a placeholder entry while a corrections file exists'

# --- Corrections that OVERWRITE an existing entry path --------------------
# A bulk correction is a permutation: entries move onto release numbers that
# other entries vacate in the same change, so a destination that already existed
# in the base is MODIFIED rather than added. Checking only added paths let those
# through while the corrections file claimed they were verified by containment —
# 6 of the 27 listed corrections in #452 were invisible to the guard that way.
#
# client/devlog/0.58.0.json exists in this repo's base, so rewriting it is the
# overwrite case. The guard reads the DECLARED version, not the filename, which
# is what lets these cases vary one without the other.

# RED: the case that used to escape entirely. The path is modified rather than
# added, it IS listed, and its declared version is not the release containing its
# anchor. Ablating candidate_entry_files back to --diff-filter=A makes this pass.
reset_tree
entry 0.58.0 >"$repo/client/devlog/0.58.0.json"
printf '\n' >>"$repo/client/devlog/0.58.0.json"
corrections client/devlog/0.58.0.json "$feature"
commit_all 'overwrite a listed correction with the wrong release'
expect_fail_matching 'a listed correction overwritten onto the wrong release' 'first shipped in v0.60.0'

# GREEN: the same overwrite naming the release that DOES contain the anchor.
# Without this the case above could be satisfied by refusing every modification.
reset_tree
entry 0.60.0 >"$repo/client/devlog/0.58.0.json"
corrections client/devlog/0.58.0.json "$feature"
commit_all 'overwrite a listed correction with the right release'
expect_pass 'a listed correction overwritten onto the release containing it'

# GREEN, and the non-weakening control that bounds the tightening: an UNLISTED
# entry modified in place is still not checked. Editing the prose of an entry
# that shipped long ago stays legal — this is the freedom the added-only rule
# protected, and it must survive. Its declared version (0.58.0) is far below the
# newest release, so if modifications were checked indiscriminately it would be
# refused here.
reset_tree
entry 0.58.0 >"$repo/client/devlog/0.58.0.json"
printf '\n' >>"$repo/client/devlog/0.58.0.json"
corrections client/devlog/0.59.0.json "$feature"
commit_all 'edit the prose of a shipped, unlisted entry'
expect_pass 'an unlisted entry modified in place is still unchecked'

# --- Containment index: one walk per tag set, never a stale answer --------
# first_release_containing answers from an index built by one history walk and
# keyed to the tag refs it saw (#602). Three properties are pinned here, driving
# the sourced function directly. Equivalence: on every commit the index gives
# exactly what `git tag --contains` piped through oldest_version gives — the
# property every caller relies on — including across a fork in the history.
# Freshness: a tag created, deleted or moved between two lookups in ONE shell is
# seen by the second, so a release cut while a run is under way is never
# answered from the walk that predates it. Safety: a lookup while the index
# cannot be built still answers, from the tags directly, and caches nothing. A
# private clone keeps these tags out of the corrections fixture the cases above
# share.
index_repo="$scratch/containment"
git clone -q "$repo" "$index_repo"
git -C "$index_repo" config user.email t@example.com
git -C "$index_repo" config user.name t
old_first_release_containing() {
  git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --contains "$1" 2>/dev/null |
    sed 's/^v//' | oldest_version
}
expect_containment() {
  local got
  got="$(first_release_containing "$2")"
  [ "$got" = "$3" ] || t_fail "$1: first_release_containing gave '$got', want '$3'"
}
expect_index_matches_old_lookup() {
  local sha
  while IFS= read -r sha; do
    [ "$(first_release_containing "$sha")" = "$(old_first_release_containing "$sha")" ] ||
      t_fail "$1: index and \`git tag --contains\` disagree on $sha"
  done < <(git rev-list --all)
}
pushd "$index_repo" >/dev/null
# Priming resolves the index once for the process and exports its path under
# the common git directory; a primed lookup answers exactly as an unprimed one.
unset DEVLOG_CONTAINMENT_INDEX_FILE
prime_containment_index
[ -f "${DEVLOG_CONTAINMENT_INDEX_FILE:-}" ] ||
  t_fail "priming did not export an existing index file: '${DEVLOG_CONTAINMENT_INDEX_FILE:-}'"
case "${DEVLOG_CONTAINMENT_INDEX_FILE:-}" in
"$(git rev-parse --path-format=absolute --git-common-dir)/devlog-containment-index/"*) ;;
*) t_fail "the primed index is not under the common git directory: '${DEVLOG_CONTAINMENT_INDEX_FILE:-}'" ;;
esac
# The anchored change is in v0.60.0 AND v0.61.4; the lowest wins, as before.
expect_containment 'a primed lookup: the lowest of several containing releases' "$feature" 0.60.0
unset DEVLOG_CONTAINMENT_INDEX_FILE
expect_containment 'the lowest of several containing releases' "$feature" 0.60.0
expect_index_matches_old_lookup 'the fixture history as cloned'
# A second child on the feature commit, tagged lower than anything on the main
# line: containment follows every child of a fork, not only the first.
main_branch="$(git branch --show-current)"
git checkout -q -b side "$feature"
git commit -q --allow-empty -m 'side'
git tag v0.59.5
git checkout -q "$main_branch"
expect_containment 'a lower release on a second child' "$feature" 0.59.5
expect_containment 'a commit the side branch does not reach' "$base" 0.61.4
# While the index cannot be built, a lookup answers from the tags directly for
# that call and leaves no cache file behind, so a broken build is never
# remembered as an answer.
index_dir="$(git rev-parse --path-format=absolute --git-common-dir)/devlog-containment-index"
rm -rf "$index_dir"
# shellcheck disable=SC2329 # invoked indirectly: it shadows git for the lookups below
git() {
  [ "${1:-}" != rev-list ] || return 128
  command git "$@"
}
expect_containment 'a lookup while the index cannot be built' "$feature" 0.59.5
unset -f git
[ -z "$(ls -A "$index_dir" 2>/dev/null)" ] || t_fail 'a failed index build left a cache file behind'
expect_containment 'the lookup once the index builds again' "$feature" 0.59.5
# A commit no release contains, then a lightweight tag cut on it after the
# index was already built for this shell.
git commit -q --allow-empty -m 'pending'
pending="$(git rev-parse HEAD)"
expect_containment 'an unreleased commit' "$pending" ''
git tag v0.61.5
expect_containment 'a tag created after the first lookup' "$pending" 0.61.5
# An annotated tag names a tag object; the index must peel it to the commit.
git commit -q --allow-empty -m 'annotated'
annotated="$(git rev-parse HEAD)"
git tag -a v0.61.6 -m 'release'
expect_containment 'an annotated tag, peeled' "$annotated" 0.61.6
# A prerelease matches the tag glob and must still not count, exactly as
# oldest_version refuses it in the old lookup.
git commit -q --allow-empty -m 'candidate'
candidate="$(git rev-parse HEAD)"
git tag v0.61.7-rc.1
expect_containment 'a prerelease tag is not a release' "$candidate" ''
git tag v0.61.7
expect_containment 'the stable tag beside the prerelease' "$candidate" 0.61.7
# Deleting a tag re-answers from the next release that contains the commit.
git tag -d v0.61.5 >/dev/null
expect_containment 'a tag deleted after a lookup' "$pending" 0.61.6
# Moving a tag is a delete plus a create: v0.61.6 pulled back onto the base no
# longer contains the commits after it, so they fall through to v0.61.7.
git tag -f v0.61.6 "$base" >/dev/null
expect_containment 'a tag moved after a lookup' "$annotated" 0.61.7
expect_containment 'a tag moved after a lookup, earlier commit' "$pending" 0.61.7
expect_containment 'a tag moved onto a commit already released' "$base" 0.61.4
expect_containment 'a name that is not a commit' not-a-commit ''
expect_index_matches_old_lookup 'the fixture history after every tag change'
popd >/dev/null

# --- Layer 3: wiring ------------------------------------------------------
# A correct guard that CI never runs passes all of the above and protects
# nothing, so the wiring is asserted rather than assumed.
grep -Fq 'tools/devlog-entry-version-guard.sh' "$WORKFLOW" ||
  t_fail 'CI does not run the dev-log entry version guard'
grep -Fq 'tools/devlog-entry-version-guard.test.sh' "$WORKFLOW" ||
  t_fail 'CI does not run this guard test'
# shellcheck disable=SC2016  # literal source expression, must not expand
grep -Fq '. "$GUARD_DIR/pr-diff-base.sh"' "$GUARD" ||
  t_fail 'the dev-log guard does not source the shared PR diff-base resolver'
if grep -q '^diff_base()' "$GUARD"; then
  t_fail 'the dev-log guard still carries a second diff-base implementation'
fi
# shellcheck disable=SC2016  # literal workflow expression, must not expand
grep -Fq 'HEAD_SHA: ${{ github.event.pull_request.head.sha || github.event.merge_group.head_sha }}' "$WORKFLOW" ||
  t_fail 'CI does not pass the pull_request or merge_group head identity to the dev-log guard'

if [ "$failures" -ne 0 ]; then
  printf 'dev-log entry version guard test: %d failure(s)\n' "$failures" >&2
  exit 1
fi
printf 'dev-log entry version guard test: PASS\n'
