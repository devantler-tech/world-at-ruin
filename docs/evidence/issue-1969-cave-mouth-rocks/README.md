# Rocks at the cave mouth (#1969)

Raw, ungraded 1600×900 frames from the committed `cave-mouth` camera in
`client/tools/frame_capture.gd`.

| Before | After |
|---|---|
| ![Plain boxes beside the cave mouth](cave-mouth-before.png) | ![Layered, chipped stone beside the cave mouth](cave-mouth-after.png) |

Both runs used Godot 4.7.1, Metal Forward+, seed 42 and the same character
recipe, with redirected save, vault and boot-recovery paths. Each passed all
eight capture vantages.

Building all eight rocks takes about 70 ms at start-up on an Apple silicon Mac
and adds about 35,000 triangles.

## Reference and reading

The brief is the repository's
[structures, caves and blending target](../../art-direction/README.md#structures-caves-and-blending-225).
Its named influence is
[Elden Ring's official world presentation](https://www.bandainamcoent.com/games/elden-ring),
where the stone around an entrance shares the material of the cliff behind it.

Before, two flat boxes stood in front of a banded cave. After, the rocks carry
the same beds as the cave wall, step in and out where one bed wears faster than
the next, and taper to broken tops.

## Remaining gap

The edges are still softer than freshly broken stone, and the cracks are drawn
on the surface rather than cut into it. The dome behind the rocks is smoother
than real rock. No sand or small rubble has gathered against the rocks' feet.

## Originality

- **Abstract target:** entrance stone that looks broken off the rock behind it.
- **Independent choices:** each rock only ever loses material from the box size
  World at Ruin already used; beds wear at seeded, different rates; the colour
  comes from the game's own cave shader and ground regions.
- **Excluded reference-specific expression:** no location, layout, rock shape,
  colour set, texture or model from the named title was reconstructed.
- **Inputs and provenance:** first-party GDScript and the game's own shader. Both
  pictures are first-party captures listed in `docs/first-party-captures.sha256`.
- **Remaining similarity risk:** low, because layered boulders beside a cave are
  generic.
