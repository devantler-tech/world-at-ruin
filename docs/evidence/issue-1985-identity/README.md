# The shirt pattern and its worn hem, issue #1985

[Left before, right after](waist.jpg). The upper row shows the outfit.
In the lower row the shirt was hidden **after** both garments had been
fitted. The space above the trousers in this diagnostic view is the body
area hidden by the game under both layers. The upper trouser edge moves
from 0.982 m to 0.936 m in kit coordinates. No poses, textures,
bone transforms or saved fields change between rows.

The lifted fold has two open edges. Using its upper edge to cut the
trousers leaves part of the waistband exposed. It also adds points to
the surface read by the frozen version 4 save comparison. Use the
unextended kit for the fit, including the edge supplied to GarmentLayers.
On entry to the scene, draw the shared one-surface shirt with its 7 mm
turn. Retain the kit vertex count for identifying an already dressed
person. A packed visitor carries the same shared shirt.

## Repeating the view

Godot 4.8 Compatibility, Xorg, llvmpipe. Load the starting Wanderer in
WardrobePortrait at 536 × 360. Hold the idle at zero and frame the waist
at a height of 0.93 m with a 340 mm vertical field. Use the same angle,
lens and lighting twice. For the lower picture hide Equip_shirt_ragged
on the same skeleton. Leave Equip_pants_wool in place. The regression
checks that the topmost drawn trouser corner stays below 0.96 m.
Run shirt_identity_test, garment_layers_test, work_cloth_test,
stature_reader_stage_test and population_generation_test.

## Reference, gap and originality

The [earlier study](../issue-1985-cloth/README.md) compares layering with
[Guild Wars 2](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg).
The cue is a legible overlap. Our kit supplies the cut, our original
pattern sets the hidden edge and our own 7 mm binding carries the dye.
Only repository meshes and code were used. No reference clothing,
imagery or designs entered the game. The remaining similarity risk is
common tailoring. This change addresses the waist. The distant sleeve
and the calves still need separate clearance work.
