#!/usr/bin/env bash
# Every Linux client proof uses this checksum-verified engine installation.
set -euo pipefail
machine="$(uname -m)"
case "$machine" in
x86_64) arch=x86_64 ;;
aarch64) arch=arm64 ;;
*)
  printf 'Unsupported Godot Linux architecture: %s\n' "$machine" >&2
  exit 1
  ;;
esac
asset="Godot_v${GODOT_VERSION:?}-stable_linux.${arch}"
url="https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}-stable/${asset}.zip"
if ! curl --retry 4 --retry-delay 2 --retry-all-errors -fsSL -o godot.zip "$url"; then
  printf 'Could not download %s\n' "$url" >&2
  exit 1
fi
echo "${GODOT_SHA512:?}  godot.zip" | sha512sum -c -
unzip -q godot.zip
sudo mv "$asset" /usr/local/bin/godot
