# Should the stone be on for everyone?

**Keep both switches off.** The player can now stand on the tested stone.
The cost still exceeds the 10% budget on the software renderer. At arm's length
the sides look freshly cut. In low light there is too little separation where
a toe meets a step. A moving-camera check on a supported GPU is still due.

## Matched game views

Each pair shows the ordinary world on the left. On the right the first four use
`WAR_GROUND_PLATES=1`. The last four also set `WAR_REGION_STONE=1`, as in the
worn-stone preview. No trial is enabled in the ordinary game.
The camera, seed 1409, standing wanderer, HUD and time match within each pair.

![Day at foot level with plates](near-day.jpg)

![Day across Bonepale with plates](far-day.jpg)

![Dim light at foot level with plates](near-dim.jpg)

![Dim light across Bonepale with plates](far-dim.jpg)

![Day at foot level with regional stone](regional-near-day.jpg)

![Day across Bonepale with regional stone](regional-far-day.jpg)

![Dim light at foot level with regional stone](regional-near-dim.jpg)

![Dim light across Bonepale with regional stone](regional-far-dim.jpg)

## Comparison

I used the [Bonepale picture from #2046][reference] for the direct comparison.
In that image a strip of darker material breaks up the sandy bowl and leaves
open ash through the middle. Warm and charcoal patches vary across the ground.
The rocks on the right have more convincing depth than the flat slivers by the path.

- **Near in daylight.** Turning on the plates gives a real edge across the walker's
  path. A pale, straight band reads as the side of a tile. The regional version
  gives that band a warmer colour. There is still little contact shadow under it.
- **Far in daylight.** The broken groups lead the eye towards the ruins much as
  they do in the reference. The foreground at lower right reads as a cluster of
  polygons. The left slope has a particularly long, clean join.
- **Near in dim light.** The side ahead still separates from the ground, but
  neighbouring tops flatten into the ash. The dark line beside the left shoe
  stands out more than the change in height.
- **Far in dim light.** The open middle still gives a route through the bowl.
  The right slope reads as a pattern of dark islands. The height of an individual
  step is hard to infer. This comparison uses fixed dim lighting.

The [art direction][direction] and [earlier comparison][previous] describe
[Fatekeeper screenshot 02][art] as the target for irregular stone and earth
that stay distinct. These views meet that description better at a distance than
near the feet. The external image returned HTTP 403 here. I used the project's
description for that cue and did not store or claim a fresh view of the image.

[reference]: https://github.com/devantler-tech/world-at-ruin/blob/d2edac29d31bfe3c0750edfa5d88c967790c6af5/docs/evidence/issue-548-worn-stone/bonepale-after.jpg
[direction]: ../../art-direction/README.md
[previous]: ../issue-548-worn-stone/README.md
[art]: https://fatekeeper.thqnordic.com/game-sites/fatekeeper/content/screenshots/screenshot-02.png

## Rendering cost

| Setting | Frame ms | Calls | Live MiB | Peak MiB | Ready s | First draw s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| d2edac2 off | 2231.135 | 780 | 106.87 | 126.55 | 18.422 | 32.296 |
| d2edac2 plates | 3768.431 | 786 | 151.88 | 197.53 | 24.392 | 41.055 |
| Patched off | 2140.211 | 780 | 107.02 | 126.69 | 14.932 | 26.803 |
| Patched plates | 3026.405 | 786 | 131.46 | 198.65 | 19.462 | 32.023 |
| Plates / off | 1.414× | 1.008× | 1.228× | 1.568× | 1.303× | 1.195× |
| Patched regional | 3775.277 | 786 | 125.12 | 166.53 | 19.289 | 36.791 |
| Regional / off | 1.764× | 1.008× | 1.169× | 1.314× | 1.292× | 1.373× |

The allowed median is 2354.2 ms for a frame. The patched plates miss by 672.2 ms.
The regional preview misses by 1421.0 ms. Calls remain inside the target.
The ordinary view draws 3,349,445 primitives. Plates draw 3,431,628 and regional stone draws 3,419,288.
Live memory with plates fell by 20.42 MiB from the old build. Peak memory rose by 1.12 MiB.
Time to build, time to first draw and frame time are separate measures.

Use the [per-run samples](timings.csv). These are medians across three fresh boots
per setting. Each frame result is the median of eleven forced draws after four warm-ups.
The camera looks from (−68, ground + 1.7, −2) towards (−72, ground + 0.05, −4) at 60°.
The far view moves to (−58, 5.5, 2). The pictures follow timing at ticks 500, 503,
506 and 509. Dim light uses a cooler sky and a sun at 0.42 energy.
The side-by-side pictures join two unscaled Godot frames.

Godot 4.8 stable 6b1d9928d ran at 1280 × 720 with the OpenGL compatibility renderer,
Mesa 25.0.7 llvmpipe and two software threads on logical CPUs 3 and 4 of a Xeon
Platinum 8370C. Volumetric fog is unavailable. The machine was shared. Timings vary
with other work and the CPU quota. These are measurements, never test thresholds.
Ready time starts at the isolated game boot inside Godot. First draw includes that
time and the first rendered frame. Memory is Godot's tracked static allocation.
It excludes driver memory. The camera holds still for timing.

The table uses three runs per setting. The upright standing
view does not exercise the final change to falling from a platform.
The two latest neutral runs were captured after that change. Even the fastest
neutral run exceeds the 10% limit. The older build also had slower off timings,
so the full change in the on median cannot be attributed to the optimisations.

## What changed the cost

- Building a second triangle tree for the visible mesh kept 21,589,452 extra bytes
  alive. Passing the actual corners directly to physics saved that memory. The
  collision shape alone still holds 20,227,428 bytes in the neutral world.
  This exceeds the entire extra memory allowance of about 10.7 MiB.
  Temporary arrays during generation still raise the peak.
- Emission repeated the terrain palette and scorch calculations. It now reuses
  the baked colours. The exposure test skips work only when its answer is already
  determined. The vertex, top and rubble hashes match the old build in both layouts.
- The shader stops visiting grid rows and columns too far away to affect the four
  closest cells. It recovers identities from cell centres. All 5,529,600 checks
  of distances, centres and identities agreed with the original. The isolated
  search went from 95.59 to 82.27 ms per draw. The full scene still shades both
  the ground and the added stone. Six additional draw calls understate that work.

Cutting collision to a coarse hull would cover some open gaps. A cheaper rendering
path needs a new moving-camera comparison for seams and shimmer. These measurements
do not establish the cost on the supported renderer.

## Originality

The aim is legible depth over broken ground. The Reach supplies all the assets.
The seed determines the slab groups, Bonepale supplies the colours and the existing
wind-worn ground shows between the plates. Our camera stays at one bend in the path
for both lighting setups. No third-party scenery, image, layout or material entered the game.
Broken ground is a common motif. The larger risk here is a uniformly tiled appearance.
