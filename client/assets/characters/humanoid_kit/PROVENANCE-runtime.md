# Humanoid kit material sources

The [baked kit record](PROVENANCE.md) identifies the original CC0 MakeHuman meshes
by culturalibre and gives the checksums of the original GLBs.
The following finishes are first-party code applied when the client loads those meshes.

| Saved piece | Procedural finish |
| --- | --- |
| `shirt_ragged` | Frayed binding, sagging cloth and a hand-mended split |
| `pants_wool` | Thick yarn, a patched knee and folds above the cuffs |
| `shoes_cloth` | Bound openings and reinforced toes |
| `boots_worn` | Scuffed leather, turned cuffs, stitched welts and ankle creases |
| `ruin_drake_helm` | Scuffed iron scales with rolled lips, rust and a brass border |
| `relic_goggles` | Pressed brass rims, dark seals and curved reflections on green glass |
| `ashen_bindings` | Creased leather, raised stitched panels and brass rivets |

[work_cloth.gd](../../../scripts/work_cloth.gd) follows the seams and openings of
the four starter meshes and projects the boot leather from its rest pose.
It draws the small turned waist on the shirt using its own 144 original
anchors, keeping the kit weights and all morphs. It generates colour,
two-channel normal and roughness maps from these cuts and seeded
Godot noise. [wardrobe_gear.gd](../../../scripts/wardrobe_gear.gd) shares a
finished copy per piece, preserving the original kit and dyes.

[garment_fit.gd](../../../scripts/garment_fit.gd) adjusts the shirt and trouser
bindings in our code. Godot simplifies the cloth around the original shoulder,
collar, knee and calf triangles for the distant view. No new asset is imported.

[worn_gear.gdshader](../../../shaders/worn_gear.gdshader) uses the kit's UV coordinates and
[noise.gdshaderinc](../../../shaders/noise.gdshaderinc) to vary colour, roughness, metalness
and surface relief. These finishes use no external images or additional baked assets.

[tailoring.gd](../../../scripts/tailoring.gd) follows the shirt opening with a
rolled binding and forms both leather toe caps from mirrored cross sections.
These original close-up meshes reuse the kit's skin weights and shape changes
and the existing cloth and leather materials. No new asset files are required.
