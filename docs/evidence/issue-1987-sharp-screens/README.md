# The world on large, sharp screens (#1987)

In windows with more pixels than 1920×1080, the 3D world is drawn with that many pixels and scaled
up to the window. At 2560×1440 that is 75% of the width and height. Smaller windows are unchanged.

## Pictures

Godot 4.7.1, Apple M2 Pro, Metal Forward+, 2560×1440, 2026-12-26. Both sides come from revision
`f2ac0665`. "Before" is the same code without the line in `main.gd` that starts the limit. Each
picture is an 800×540 cut from the full frame at its own pixel scale, neither resized nor retouched.
The exact bytes are listed in `docs/first-party-captures.sha256`.

| Before | After |
|---|---|
| ![Shrine before](shrine-before.png) | ![Shrine after](shrine-after.png) |
| ![Open field before](crossfield-before.png) | ![Open field after](crossfield-after.png) |

**What it costs:** fine edges in the world are slightly softer, and thin lines show small steps. The
name above a character is part of the 3D world, so it gets slightly softer too. The first-run menu
looked the same in both full frames, because menus are drawn at the full size of the window.

## Speed

GPU time per frame from `plate_geometry_budget` at 2560×1440, with Vulkan on the same Mac, looking at
the ground near the shrine without the optional raised stones, as players see it. 600 frames per
round, with the two versions taking turns.

| | Middle frame | 95% of frames within |
|---|---:|---:|
| Before | 21.4–21.5 ms | 22.4–22.8 ms |
| After | 13.8–14.0 ms | 14.5–14.8 ms |
| Limit for 60 frames a second | | 16.67 ms |

The ranges cover four rounds. A fifth was left out for both versions: the timer had stopped, so
its middle, 95% and highest readings were one and the same number. Other programs were running on the
Mac at the same time.

With the optional raised stones (`WAR_GROUND_PLATES=1`), 95% of frames took 21.0 to 21.1 ms after the
change and 31.6 to 32.0 ms before it. That preview is off by default and still misses the limit, so
the tool's own verdict was "FAIL" in every round.

## Reference and remaining gap

The reference is [Fatekeeper](https://fatekeeper.thqnordic.com/), the named visual target in
[the art direction](../../art-direction/README.md): stone and worn edges that stay readable at
walking distance. This change adds no detail. It gives up a little edge sharpness for a steady 60
frames a second.

Still missing are a graphics setting for players with a stronger card, scaling that keeps edges
sharper, and measurements on slower graphics cards. FSR was tried first. It was slower here and
showed a mesh pattern on stone.

### Originality note

- **Abstract target:** stone and worn edges that stay readable at walking distance. Only this quality
  is compared. The scene in the pictures is the game's own and existed before this change.
- **Independent expressive choices:** none are new, because this change only sets how many pixels the
  world is drawn with. The scene keeps its own standing stones and brazier, its domed cave in ash
  dunes, and its own dusk light and camera.
- **Excluded expression:** no picture, scene, model, material, palette, text or interface from
  Fatekeeper was used, traced or rebuilt.
- **Input provenance:** the game's existing assets, original GDScript arithmetic, Godot's built-in
  scaling and first-party captures. No third-party files or new dependencies.
- **Remaining similarity risk:** none added, because no shape, colour or composition changes.
