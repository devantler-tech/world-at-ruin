#!/usr/bin/env bash
# Rebuilds addons/godot_characters from a checkout of World at Ruin, the only place where the system is developed.
# Usage: ./update-from-game.sh <path to world-at-ruin>
set -euo pipefail
game=${1:?path to a world-at-ruin checkout}/client
here=$(cd "$(dirname "$0")" && pwd)
out=$here/addons/godot_characters
old=res://assets/characters/humanoid_kit/
new=res://addons/godot_characters/kit/
# These three belong to the game's own world.
game_only=(ashen_bindings relic_goggles ruin_drake_helm)

rm -rf "$out"
mkdir -p "$out/kit"
for script in character_factory kit_assembly breathing_idle standing_arms garment_layers eyes ragged_cloth ragged_drape; do
	sed "s#$old#$new#g" "$game/scripts/$script.gd" >"$out/$script.gd"
	cp "$game/scripts/$script.gd.uid" "$out/"
done
cp -R "$game/assets/characters/humanoid_kit/." "$out/kit/"
rm -f "$out/kit/PROVENANCE.md" "$out/kit/kit_report.txt"
find "$out/kit" -name '*.import' -print0 | while IFS= read -r -d '' file; do
	sed "s#$old#$new#g" "$file" >"$file.new"
	mv "$file.new" "$file"
done
registry=$out/kit/equipment/equipment.json
for piece in "${game_only[@]}"; do
	rm "$out/kit/equipment/$piece.glb" "$out/kit/equipment/$piece.glb.import"
	jq --arg piece "$piece" 'del(.pieces[$piece])' "$registry" >"$registry.new"
	mv "$registry.new" "$registry"
done
cp "$here/LICENSE" "$here/ASSETS.md" "$out/"
if grep -rn "$old" "$out"; then
	echo "error: a script still points into the game" >&2
	exit 1
fi
echo "Add-on rebuilt: $(du -sh "$out" | cut -f1)"
