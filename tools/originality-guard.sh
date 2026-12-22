#!/usr/bin/env bash
# Originality guard — named games are view-only references, never source data.
#
# Copyright protects original expression, not the abstract game idea, rule or
# method of play. That boundary still requires human judgment; this script
# enforces only repository facts that are objective:
#
#   R1  docs/art-direction contains link-only UTF-8 Markdown. Downloaded
#       screenshots, clips, audio and other reference media do not enter the
#       repository, even with a misleading .md extension or text encoding.
#   R2  tools/artgen contains only reviewed source/configuration types. A
#       generator may consume owned/CC0 inputs under client/assets with
#       provenance, but never a copied screenshot, model or encoded media.
#   R3  the player-facing dev log does not expose internal third-party game
#       comparisons listed by the canonical reference-title inventory.
#   R4  the canonical originality policy is linked from both agent and art
#       direction contracts, and the currently high-risk story proposal stays
#       explicitly quarantined until an independent rewrite.
#   R5  every tracked media file outside client/assets, including the
#       first-party app icon, is exact-byte-bound in the first-party manifest.
#
# This guard cannot decide substantial similarity, fair use, trade mark
# confusion or legal clearance. docs/design/originality-boundary.md owns those
# human review gates.

set -euo pipefail

ART_DIRECTION="docs/art-direction"
POLICY="docs/design/originality-boundary.md"
STORY_PROPOSAL="docs/design/story-and-progression.md"
DEV_LOG="client/scripts/devlog.gd"
# Entry prose lives one file per release here, so the scan below must cover the
# directory as well as the script: the script now holds only the loader.
DEV_LOG_ENTRIES="client/devlog"
ARTGEN_ROOT="tools/artgen"
REFERENCE_TITLES="tools/originality-reference-titles.txt"
CAPTURE_MANIFEST="docs/first-party-captures.sha256"
REQUIRED_STORY_HOLD="ORIGINALITY HOLD (#359): DO NOT IMPLEMENT THE UNDYING WORK OR FORMER LIVES CONCEPT."

is_binary() {
  local file="$1" mime_type
  [ -s "$file" ] || return 1
  mime_type=$(file -b --mime-type -- "$file")
  case "$mime_type" in
  text/* | application/json | application/xml | application/yaml | application/x-yaml)
    return 1
    ;;
  *)
    return 0
    ;;
  esac
}

# Prints where the first encoded payload sits — the line of an inline marker,
# or the START-END line range of a wrapped block — and returns 0. Prints
# nothing and returns 1 when the file is clean. The location is part of the
# diagnostic: a report naming only the file leaves the reader to
# reverse-engineer the heuristic (#768).
has_encoded_media() {
  local file="$1" match

  if match=$(grep -Enm1 \
    '(<[sS][vV][gG]([[:space:]>])|<[cC][oO][lL][lL][aA][dD][aA]([[:space:]>])|<[xX]3[dD]([[:space:]>])|[dD][aA][tT][aA]:(image|audio|video|model)/[^;,]+;base64,|^[[:space:]]*(v|vn|vt|f)[[:space:]]+(-?[0-9]+([.][0-9]+)?[[:space:]]+){2}|^[[:space:]]*(ply|#[uU][sS][dD][aA]([[:space:]]|$)|OFF([[:space:]]|$)))' \
    "$file"); then
    printf '%s\n' "${match%%:*}"
    return 0
  fi

  # Encoders commonly wrap base64 at 64 or 76 columns. Accumulate adjacent
  # base64-only lines so wrapping cannot turn one payload into safe fragments.
  #
  # A wrapped line is ONE run of alphabet characters: no encoder breaks a line
  # with spaces, so internal whitespace is what separates a payload from prose,
  # and only the surrounding whitespace is trimmed before the test. A
  # punctuation-free sentence must never match the alphabet — Go doc comments
  # here open with a long CamelCase test name, and two adjacent lines of that
  # shape are longer than the threshold (#768). One leading comment marker is
  # dropped so the line is judged on its own text: prose stays prose, and a
  # payload commented out line by line is still a payload.
  awk '
		{
			line = $0
			sub(/^[[:space:]]+/, "", line)
			sub(/[[:space:]]+$/, "", line)
			sub(/^(\/\/|#|--|;)[[:space:]]*/, "", line)
			if (line ~ /^[A-Za-z0-9+\/=]+$/ && length(line) >= 32) {
				if (block_length == 0) {
					block_start = NR
				}
				block_length += length(line)
				if (block_length >= 128) {
					printf "%d-%d\n", block_start, NR
					found = 1
					exit
				}
			} else {
				block_length = 0
			}
		}
		END { exit found ? 0 : 1 }
	' "$file"
}

non_markdown_references=()
binary_references=()
binary_artgen_inputs=()
encoded_documentation_media=()
unsupported_artgen_inputs=()
unreviewed_media=()
invalid_capture_entries=()
missing_contracts=()
player_reference_lines=()

if [ ! -d "$ART_DIRECTION" ]; then
  missing_contracts+=("$ART_DIRECTION is missing")
else
  while IFS= read -r -d '' file; do
    case "$file" in
    *.md) ;;
    *) non_markdown_references+=("$file") ;;
    esac
    if is_binary "$file"; then
      binary_references+=("$file")
    fi
  done < <(git ls-files -z -- "$ART_DIRECTION")
fi

# A copied payload remains reference media when moved into another source,
# documentation, test or configuration path. Scan every tracked text file
# rather than trusting a directory name or source-file extension.
while IFS= read -r -d '' file; do
  if [ "$file" = "client/icon.svg" ] && [ -f "$CAPTURE_MANIFEST" ]; then
    hash=$(shasum -a 256 "$file" | awk '{print $1}')
    grep -Fqx "$hash  $file" "$CAPTURE_MANIFEST" && continue
  fi
  if ! is_binary "$file" && location=$(has_encoded_media "$file"); then
    encoded_documentation_media+=("$file:$location")
  fi
done < <(git ls-files -z)

if [ -d "$ARTGEN_ROOT" ]; then
  while IFS= read -r -d '' file; do
    if is_binary "$file"; then
      binary_artgen_inputs+=("$file")
    fi
    case "$file" in
    *.py | *.sh | *.md | *.json) ;;
    *) unsupported_artgen_inputs+=("$file") ;;
    esac
  done < <(git ls-files -z -- "$ARTGEN_ROOT")
fi

[ -f "$POLICY" ] ||
  missing_contracts+=("$POLICY is missing")

[ -f "$REFERENCE_TITLES" ] ||
  missing_contracts+=("$REFERENCE_TITLES is missing")

[ -f "$CAPTURE_MANIFEST" ] ||
  missing_contracts+=("$CAPTURE_MANIFEST is missing")

if [ ! -f AGENTS.md ] || ! grep -Fq 'docs/design/originality-boundary.md' AGENTS.md; then
  missing_contracts+=("AGENTS.md does not link docs/design/originality-boundary.md")
fi

if [ ! -f "$ART_DIRECTION/README.md" ] ||
  ! grep -Fq '../design/originality-boundary.md' "$ART_DIRECTION/README.md"; then
  missing_contracts+=("$ART_DIRECTION/README.md does not link ../design/originality-boundary.md")
fi

if [ ! -f "$STORY_PROPOSAL" ] || ! grep -Fq "$REQUIRED_STORY_HOLD" "$STORY_PROPOSAL"; then
  missing_contracts+=("story proposal is missing the exact ORIGINALITY HOLD directive")
fi

# Internal comparison terms belong in docs and PR evidence, never in prose
# shown to a player. Keep matching case-sensitive so ordinary words remain
# available. The inventory is reviewed beside the policy's reference audit.
dev_log_targets=()
[ -f "$DEV_LOG" ] && dev_log_targets+=("$DEV_LOG")
if [ -d "$DEV_LOG_ENTRIES" ]; then
  while IFS= read -r -d '' entry_file; do
    dev_log_targets+=("$entry_file")
  done < <(find "$DEV_LOG_ENTRIES" -type f -name '*.json' -print0)
fi
if [ ${#dev_log_targets[@]} -gt 0 ] && [ -f "$REFERENCE_TITLES" ]; then
  while IFS= read -r title || [ -n "$title" ]; do
    case "$title" in
    "" | \#*) continue ;;
    esac
    while IFS= read -r line; do
      player_reference_lines+=("$line")
    done < <(grep -HnF "$title" "${dev_log_targets[@]}" || true)
  done <"$REFERENCE_TITLES"
fi

# The scan above reads the file as bytes, but an entry is JSON, and a JSON
# string can spell any character as a \uXXXX escape. A title written with an
# escaped space reaches the player as ordinary prose while a fixed-string grep
# over the raw bytes sees nothing, so the decoded strings are compared too.
# Reported by file rather than by line: the decoded text has no line
# correspondence to the source.
if [ -d "$DEV_LOG_ENTRIES" ] && [ -f "$REFERENCE_TITLES" ]; then
  while IFS= read -r -d '' entry_file; do
    decoded=$(jq -r '[..|strings]|join("\n")' "$entry_file" 2>/dev/null || true)
    [ -z "$decoded" ] && continue
    while IFS= read -r title || [ -n "$title" ]; do
      case "$title" in
      "" | \#*) continue ;;
      esac
      if printf '%s\n' "$decoded" | grep -qF "$title"; then
        player_reference_lines+=("$entry_file: decoded entry text contains '$title'")
      fi
    done <"$REFERENCE_TITLES"
  done < <(find "$DEV_LOG_ENTRIES" -type f -name '*.json' -print0)
fi

# Asset provenance owns client/assets. The app icon is reviewed source art.
# Every other tracked media/model file must match the first-party capture
# manifest exactly, so adding a screenshot is a visible, reviewable act.
while IFS= read -r -d '' file; do
  lower_file=$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]')
  media_candidate=0
  if is_binary "$file"; then
    media_candidate=1
  fi
  case "$lower_file" in
  *.png | *.jpg | *.jpeg | *.gif | *.webp | *.bmp | *.tif | *.tiff | *.svg | \
    *.mp3 | *.wav | *.ogg | *.flac | *.mp4 | *.mov | *.webm | \
    *.gltf | *.glb | *.fbx | *.obj | *.blend | *.dae | *.ply | *.usd | *.usda | \
    *.usdc | *.stl | *.x3d | *.3ds | *.abc | *.off | *.dxf | *.step | *.stp | \
    *.iges | *.igs)
    media_candidate=1
    ;;
  esac
  [ "$media_candidate" -eq 1 ] || continue
  case "$file" in
  client/assets/*) continue ;;
  esac
  if [ ! -f "$CAPTURE_MANIFEST" ]; then
    unreviewed_media+=("$file")
    continue
  fi
  hash=$(shasum -a 256 "$file" | awk '{print $1}')
  grep -Fqx "$hash  $file" "$CAPTURE_MANIFEST" ||
    unreviewed_media+=("$file")
done < <(git ls-files -z)

if [ -f "$CAPTURE_MANIFEST" ]; then
  while IFS= read -r entry || [ -n "$entry" ]; do
    case "$entry" in
    "" | \#*) continue ;;
    esac
    hash=${entry%%  *}
    file=${entry#*  }
    if [ "$file" = "$entry" ] || [ ! -f "$file" ] ||
      [ "$(shasum -a 256 "$file" | awk '{print $1}')" != "$hash" ]; then
      invalid_capture_entries+=("$entry")
    fi
  done <"$CAPTURE_MANIFEST"
fi

failed=0

if [ ${#non_markdown_references[@]} -gt 0 ]; then
  failed=1
  echo "::error::art-direction references must stay link-only Markdown"
  printf '  - %s\n' "${non_markdown_references[@]}"
  echo
  echo "Link to an official source instead of committing its media. First-party World at"
  echo "Ruin frames belong under docs/evidence or docs/phase-0, never in the reference set."
  echo
fi

if [ ${#binary_references[@]} -gt 0 ]; then
  failed=1
  echo "::error::binary content under docs/art-direction is forbidden, regardless of extension"
  printf '  - %s\n' "${binary_references[@]}"
  echo
  echo "A renamed screenshot is still copied reference media. Keep the source view-only."
  echo
fi

if [ ${#encoded_documentation_media[@]} -gt 0 ]; then
  failed=1
  echo "::error::encoded or inline media in repository text is forbidden"
  printf '  - %s\n' "${encoded_documentation_media[@]}"
  echo
  echo "Tracked text may contain prose, code and external links, never inline SVG, encoded media"
  echo "or text-encoded model data."
  echo "A location is path:line for an inline marker, or path:start-end for the adjacent lines of a"
  echo "wrapped block."
  echo
fi

if [ ${#binary_artgen_inputs[@]} -gt 0 ]; then
  failed=1
  echo "::error::binary reference input under tools/artgen is forbidden"
  printf '  - %s\n' "${binary_artgen_inputs[@]}"
  echo
  echo "Owned and CC0 inputs must use the sanctioned client/assets provenance path. Named-game"
  echo "screenshots, clips, audio, models and textures are never generator inputs."
  echo
fi

if [ ${#unsupported_artgen_inputs[@]} -gt 0 ]; then
  failed=1
  echo "::error::unsupported tracked input under tools/artgen"
  printf '  - %s\n' "${unsupported_artgen_inputs[@]}"
  echo
  echo "Keep generator implementation and configuration here. Models, media and other source"
  echo "inputs belong under the exact-byte-bound client/assets provenance contract."
  echo
fi

if [ ${#unreviewed_media[@]} -gt 0 ]; then
  failed=1
  echo "::error::tracked media is outside a reviewed provenance boundary"
  printf '  - %s\n' "${unreviewed_media[@]}"
  echo
  echo "Use client/assets with asset provenance, or record a first-party World at Ruin capture"
  echo "by exact SHA-256 in $CAPTURE_MANIFEST."
  echo
fi

if [ ${#invalid_capture_entries[@]} -gt 0 ]; then
  failed=1
  echo "::error::first-party capture manifest contains stale or invalid entries"
  printf '  - %s\n' "${invalid_capture_entries[@]}"
  echo
  echo "Each entry must be: <sha256><two spaces><tracked repository-relative path>."
  echo
fi

if [ ${#player_reference_lines[@]} -gt 0 ]; then
  failed=1
  echo "::error::third-party reference term in player-facing dev log"
  printf '  - %s\n' "${player_reference_lines[@]}"
  echo
  echo "Describe World at Ruin's own target or remaining gap without exposing the comparison title."
  echo
fi

if [ ${#missing_contracts[@]} -gt 0 ]; then
  failed=1
  echo "::error::originality contract is incomplete"
  printf '  - %s\n' "${missing_contracts[@]}"
  echo
  echo "The policy, agent link, art-direction link and story hold are one fail-closed boundary."
  echo
fi

[ "$failed" -eq 0 ] || exit 1

echo "originality-guard: OK — references stay external; generator inputs and tracked media are provenance-bound; player prose and policy anchors are clean."
