# The helm, goggles and gloves in the standing pose

The left column shows `8bdea98`. The right shows the same views after the change.
Beside each glove, the upper close-up shows the thumb and the lower one shows the
little finger. The bright flecks of skin on the left are covered on the right.

![Ruin drake helm, Relic goggles and Ashen bindings before and after the change](overview.jpg)

## What changed in the frame

The [Kingmakers](https://www.playkingmakers.com/) armour reference in the
[art guide](../../art-direction/README.md#characters-clothing-and-equipment-222-224-228)
asks whether you can read the material at a glance. Light catches the helm's iron
scales and the brass around the green lenses. The glove leather stays dull, with
worn patches and stitching around the cuff. The fingertips still look angular up
close, the cuffs lack deep folds and the lenses are opaque.
The [material sources](../../../client/assets/characters/humanoid_kit/PROVENANCE-runtime.md)
cover all three pieces.

## Capture and control

Godot 4.8 Forward+ on Mesa llvmpipe, 1024 × 1024, 4× MSAA, 22° field of view.
Both columns use the same camera, lighting, crop and scale for each view.
The creator's `ArchetypePortrait.light_studio` supplies the main light.
`CharacterFactory.build` wears the wanderer outfit with boots, gloves and one head
piece. The standing pose is active and `BreathingIdle.freeze_at()` holds the same instant.

The fill uses RGB (0.68, 0.82, 1), energy 1 and rotation (−15°, −50°, 0°).
The rim uses RGB (1, 0.75, 0.45), energy 2.3 and rotation (−25°, 150°, 0°).
Aim at the target from the direction shown. Distance is the framed height divided by
`2 × tan(11°)`. Positions and heights are in metres.

| View | Target | Direction from target to camera | Height |
| --- | --- | --- | --- |
| Helm | (0.02, 1.556, 0.04) | (0.56, 0.28, 1) | 0.38 |
| Goggles | (0.02, 1.546, 0.07) | (0.46, 0.14, 1) | 0.27 |
| Glove | (0.285, 0.825, 0.12) | (1, 0.05, 0.62) | 0.47 |
| Fingertips | (0.285, 0.749, 0.185) | (1, −0.25, 0.32) | 0.245 |

Run `tools/run-client-test.sh glove_coverage_test`. The
[coverage test](../../../client/tests/glove_coverage_test.gd) checks both hands
and the first 40% of each forearm for intersections in both directions. The arms meet
the open cuffs farther up. The test fails on the original client and finds zero
crossings on all five builds after the fix, including the thinnest and heaviest.
Restoring the bare hand triangles at the same pose and inset brings the crossings
back on both sides.
