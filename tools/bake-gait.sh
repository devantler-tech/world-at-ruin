#!/usr/bin/env bash
# Run with Godot 4.8 and the unmodified Quaternius Standard archive. No network access.
set -euo pipefail
if [[ $# != 1 || ! -f $1 ]]; then
  echo "Usage: $0 /path/to/universal_animation_librarystandard.zip" >&2
  exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
source_zip=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
exec "${GODOT:-godot}" --headless --path "$root/client" --script res://tools/bake_gait.gd -- "$source_zip"
