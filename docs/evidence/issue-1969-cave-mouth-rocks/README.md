# Rocks at the cave mouth and stones at the shrine (#1969)

Ungraded frames from the committed `cave-mouth` and `shrine` cameras in
`client/tools/frame_capture.gd`. The cave pictures are the whole 1600×900 frame;
the shrine pictures are a 480×270 cut from it at full size.

| Before | After |
|---|---|
| ![Plain boxes beside the cave mouth](cave-mouth-before.png) | ![Layered, chipped stone beside the cave mouth](cave-mouth-after.png) |
| ![Square pillars around a glowing ball](shrine-before.png) | ![Worn standing stones around a burning hearth](shrine-after.png) |

Both runs used Godot 4.7.1, Metal Forward+, seed 42 and the same character
recipe, with redirected save, vault and boot-recovery paths. Each passed all
eight capture vantages.

Building the cave mouth's eight rocks takes about 70 ms at start-up on an Apple silicon Mac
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

The shrine was seven square pillars with brick lines, a plain cylinder and a
glowing ball. It is now seven worn standing stones, each a single piece, around a
stepped stone hearth with a fire of several flames.

## Remaining gap

The edges are still softer than freshly broken stone, and the cracks are drawn
on the surface rather than cut into it. The dome behind the rocks is smoother
than real rock. No sand or small rubble has gathered against the rocks' feet.
The shrine's fire glows and dims but its flames do not move yet, and the stones
carry no carving.

## Originality

- **Abstract target:** entrance stone that looks broken off the rock behind it, and
  a tended fire inside a ring of old standing stones.
- **Independent choices:** each rock only ever loses material from the box size
  World at Ruin already used; the shrine keeps its own ring of seven, its
  spacing and its hearth size; beds wear at seeded, different rates; the colour
  comes from the game's own cave shader and ground regions.
- **Excluded reference-specific expression:** no location, layout, rock shape,
  colour set, texture or model from the named title was reconstructed.
- **Inputs and provenance:** first-party GDScript and the game's own shader. Both
  pictures are first-party captures listed in `docs/first-party-captures.sha256`.
- **Remaining similarity risk:** low, because layered boulders beside a cave are
  generic, and so are rings of standing stones.
