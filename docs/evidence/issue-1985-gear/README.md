# Salvaged gear

Part of #1985. The 29 new pieces bring each of the 12 body regions to three
choices. The seven saved pieces keep their original names. No fitting changes
equipment statistics or combat abilities.

![All 29 new pieces, grouped by body region and labelled with their wardrobe names](overview.jpg)

Open the overview at 100% to compare the shapes. Each icon comes from the
bottom left cell of its own fitting sheet. Left and right rings and the two
trinket slots have separate entries even when their names match. Icons use
different scales so that small details remain visible.

## Starter clothes

![The Wanderer before and after the change, with paired close-ups of the shirt, trousers, shoes and boots](starter-clothes.jpg)

Each pair shows main (`8bdea98`) on the left and this branch (`357c256`) on
the right. Both figures wear cloth shoes. Only the last pair swaps them for
boots. The session wardrobe is empty throughout.

The [Kingmakers character brief](../../art-direction/README.md#characters-clothing-and-equipment-222-224-228)
calls for materials you can recognise at a glance. We used that written
standard because the [armour frame cited below](#originality) was unavailable.
The grain on the cloth shoe and the shine across the boot creases are
clearest up close. At full length, colour still does most of the work.
The trouser seam just below the shirt looks jagged in both versions.

A local extension of `client/tools/wardrobe_fitting.gd` rendered each revision
in Godot `4.8.stable.official.6b1d9928d` on a virtual Xorg display. Each pair
uses the same camera, lights, `wanderer.json` body and frozen standing pose.
With only `WardrobeGear.finish_kit` disabled in a separate run, all five
views matched main again.

## All 36 choices

| Region | First cut | Second cut | Third cut |
|---|---|---|---|
| Head | Relic goggles | Ruin drake helm | Reed hat |
| Neck | Kiln torc | Shard collar | Tide chain |
| Torso | Ragged shirt | Cinder jack | Kiln mantle |
| Hands | Ashen bindings | Bell bracers | Thorn guards |
| Waist | Knot sash | Toll belt | Plate girdle |
| Hips | Ferry apron | Split kilt | Brass tassets |
| Legs | Wool trousers | Fen breeches | Shard chausses |
| Feet | Cloth shoes | Worn boots | Rime greaves |
| Left ring | Slag signet | Thorn band | Moon loop |
| Right ring | Slag signet | Thorn band | Moon loop |
| Trinket I | Sun dial | Rift bell | Fang fan |
| Trinket II | Sun dial | Rift bell | Fang fan |

## Starting wardrobe at `8bdea98`

| Body region | Saved clothing | Saved armour | New choices needed |
|---|---|---|---:|
| torso | shirt_ragged | — | 2 |
| legs | pants_wool | — | 2 |
| feet | shoes_cloth | boots_worn | 1 |
| head | relic_goggles | ruin_drake_helm | 1 |
| hands | — | ashen_bindings | 2 |
| waist | — | — | 3 |
| pelvis | — | — | 3 |
| neck | — | — | 3 |
| ring_l | — | — | 3 |
| ring_r | — | — | 3 |
| trinket_1 | — | — | 3 |
| trinket_2 | — | — | 3 |

The kit supplies a compulsory `loincloth_ragged` at the pelvis beneath both layers.
It counts as zero choices. Left and right rings and the two trinkets have independent slots.

1. The MPFB kit bake in `tools/artgen/humanoid_kit` produces skinned glTFs and
   `equipment.json`. The kit's provenance manifest covers the byte checksums.
2. `CharacterFactory.build` applies bone edits and shapes, resolves the base, clothing
   and armour layers, and attaches the meshes to one skeleton using the original bind
   names. A matching hide shape insets covered skin. The wrap is refitted procedurally
   from the saved morphs by `RaggedDrape`. Live sliders propagate by shape name.
3. `pieces_to_wear` suppresses shoes and goggles under armour in the same slot.
   `GarmentLayers` trims hidden hems and skin below clothing. The same skeleton drives
   the breathing and walking poses. Armour statistics are a separate system.
4. `CharacterCreator` intersects the kit registry with the writer vocabulary, labels
   names through `CreatorNames`, and renders isolated `GarmentPicture` views. Its old
   menus present one slot and layer at a time. `CharacterStore` writes the accepted
   recipe under a lock with a check on the original file identity. Equipment values
   are permanent names from v2 or lists of those names from v4. The layer is derived.

The [save contract](../../design/save-data.md) requires an independently released rollback
reader before new names can enter character saves. The new cuts are session cosmetics on
the player. They cover an existing selection without replacing its saved name. A recipe
remains the complete outfit the next launch restores. This keeps the old rollback client
usable and avoids a second save file or changes to the immutable kit and its provenance.

Trousers or a lined hip piece cover the compulsory wrap. When worn alone,
its old front panel can intersect a raised thigh. The new hip pieces have
their own fitted linings. Seeded noise adds fibre, wear and broken highlights
to the four starter garments. Each uses a copy with the original dye and
new maps, preserving the imported mesh and material.

## How the cuts work

- `SalvagePattern` samples the existing kit and interpolates its morph offsets.
  `SalvageClothes` cuts the linings, bends rows of panels into plates, turns
  edges and binds the moving hems across both thighs. The split pieces have
  short linings when no trousers are worn.
- `JewelBand` intersects a ring of sample rays with the local skin. Each
  station follows its own contact point. The motifs built in `SalvageJewels`
  keep their relief when a finger bends. The two armlets sit above the cuffs.
- The rig, all 29 body morphs and the base shape names come from the kit.
  The procedural cuts use the same live slider updates and skeleton as the
  old equipment. A fitted instance has its own weights. The expensive mesh
  resources are shared. Covered areas use cached trimmed meshes.
- `WardrobeGear` resolves the session layer without feeding it into the save
  writer. `GarmentPicture` uses each model directly. The wardrobe view is in
  the next patch. No change to the kit registry, shipping capability ceiling,
  historical recipes or content hashes is needed.

## Visual review

The clothing artist independently reviewed the jewellery, and the jewellery
artist reviewed the 14 clothing pieces. The view author inspected both sets.
A separate review covered the old pieces and the dressed combinations.
The checks caught a cropped lining moving a whole skirt, a buckle merging
with the chest, a pouch crossing a raised thigh and a second boot in the
greave thumbnail. The fixes separate the source morph arrays, move the
fastenings, reshape the cuff and frame the near boot alone. A ring sharing
a mesh with a moving wearer also needed explicit resting bounds for the icon.

The coarse shapes read well at figure scale. A pointed hat, scalloped mantle
and metal knee plates stay different against a dark background. At full-body
distance the ring motifs occupy too few pixels for reliable identification.
Use the isolated pictures and the wardrobe's Inspect control. Arms hide parts
of the rings in guard. Skinned hems still move more stiffly than free cloth.
The original bindings can show fingertip flecks. The helm, goggles, bindings
and their surface treatment remain with #1983. The fitting sheets support
review of the opt-in outfits. The maintainer's art judgement remains open.

## Originality

- **Abstract target.** The [character art brief](../../art-direction/README.md)
  asks for material separation at a distance. The specific comparison is the
  [Kingmakers armour frame](https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2109770/ss_d76ac84d00070e687f758926a67a8dca58636e6d.1920x1080.jpg)
  already cited in [the bindings review](../issue-544-ashen-bindings-writer/README.md).
  The motion reference is the [announcement trailer, 1:06–1:10](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s).
  This workspace denied access to the external images. This review used the
  written brief, earlier project evidence and the new game frames. Direct
  comparison against the external frames remains unverified.
- **Independent choices.** A flood worker's split apron, a kiln worker's
  madder cloak and a salvager's broken brass fan suggest different trades.
  A drooping reed brim contrasts with straight steel plates. Salt-blue metal,
  oxidised edges and uneven hammered highlights distinguish plate from hide.
- **Excluded expression.** No reference armour shapes, staging, character,
  iconography, palettes, textures or layouts were traced or reproduced.
- **Inputs and provenance.** Only the repository's existing humanoid kit and
  original GDScript and shader arithmetic. No new external asset, mesh,
  music or generator input. The overview combines first-party game icons
  with labels set in Open Sans and Noto Serif Display. Its SHA-256 is in
  `docs/first-party-captures.sha256`.
- **Remaining similarity risk.** Conventional cut and construction of real
  belts, armlets, hats and lamellar armour. No specific third-party character
  or insignia is part of the designs.

## Generate the full fitting sheets locally

Use Godot `4.8.stable.official.6b1d9928d` from the repository root. Import
headlessly, then run the fitting tool with a real or virtual display. These
captures used Xorg, Mesa llvmpipe and OpenGL Compatibility. The tool builds
equipped characters without opening a world or reading a player's save.

```bash
godot --headless --editor --quit --path client
./tools/run-client-test.sh wardrobe_gear_test
sheets=$(mktemp -d)
godot --path client --rendering-method gl_compatibility \
  --resolution 256x256 --audio-driver Dummy --disable-vsync \
  --script res://tools/wardrobe_fitting.gd -- "$sheets"
printf 'Fitting sheets in %s\n' "$sheets"
```

Leave the 41 generated sheets outside the repository. The command writes
36 selectable pieces, the compulsory wrap and four complete outfits. To
render a subset, append IDs such as `reed_hat fen_breeches` after `"$sheets"`.
Use `starter`, `ferryman`, `keeper` and `watch` to check combinations. The
mantle hides a necklace and the bindings hide rings. Removing the covering
piece reveals the selection again.

Read each row from left to right for front, side and back views, first at
`body_slim = 1.2`, then at `body_heavy = 1.2`. The top three rows show standing,
a walk sampled from `WalkLocomotion` at 0.54π and a raised guard posed by the
tool. The guard checks fit on a staggered stance. The client has no playable
melee stance.

Each individual sheet adds a row with the menu icon, whole figure, 17% light,
raking light, isolated silhouette and matte clay under the same raking light.
Compare cells four and six for surface detail. The overview uses the first
240 × 240 cell of this row at offset `+0+720`, labelled using `CreatorNames`.

Verify both the overview and the starter comparison from the repository root.

```bash
(cd docs/evidence/issue-1985-gear && sha256sum --check SHA256SUMS)
```
