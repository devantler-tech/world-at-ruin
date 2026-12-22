#!/usr/bin/env bash
# Apply the released-byte contract and ordinary formatting in one JSON lint run.
set -euo pipefail

if [[ $# == 1 && ($1 == --version || $1 == --help) ]]; then
  exec prettier "$@"
fi
if [[ $# -lt 4 || ($1 != --check && $1 != --write) || $2 != --config ]]; then
  echo 'usage: check-json-format.sh --check|--write --config FILE JSON...' >&2
  exit 2
fi
mode=$1
config=$3
shift 3

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
cd "$root"
manifest=tools/retained-json.sha256
retained_paths=$(awk '
  NF != 2 || length($1) != 64 || $1 !~ /^[0-9a-f]+$/ ||
  $0 != $1 "  " $2 || $2 !~ /^server\/([a-z0-9_-]+\/)+testdata\/golden_[a-z0-9_]+[.]json$/ ||
  seen[$2]++ { exit 1 }
  { print $2 }
  END { if (NR == 0) exit 1 }
' "$manifest") || {
  echo "Invalid retained JSON manifest: $manifest" >&2
  exit 1
}

while IFS= read -r path; do
  if [[ ! -f $path || -L $path ]]; then
    printf 'Missing or nonregular retained JSON fixture: %s\n' "$path" >&2
    exit 1
  fi
done <<<"$retained_paths"

if ! checksum_report=$(sha256sum -c "$manifest"); then
  printf '%s\n' "$checksum_report" >&2
  exit 1
fi

normal_files=()
for arg; do
  if [[ $arg == -* || $arg != *.json ]]; then
    printf 'Expected a JSON path, got %s\n' "$arg" >&2
    exit 2
  fi
  path=${arg#"$root/"}
  path=${path#./}
  if [[ $'\n'$retained_paths$'\n' != *$'\n'"$path"$'\n'* ]]; then
    normal_files+=("$arg")
  fi
done

printf 'Verified exact bytes for %s retained JSON fixtures.\n' "$(wc -l <"$manifest" | tr -d ' ')"
if [[ ${normal_files[0]+present} ]]; then
  exec prettier "$mode" --config "$config" -- "${normal_files[@]}"
fi
