# A crowd in the private trial

[Issue #1620](https://github.com/devantler-tech/world-at-ruin/issues/1620)
asks whether the visitor and the hound still read differently in a crowd.
Look to the left of the fire for the visitor. The hound is on the right
of the fire. The figure in front of the fire is the local player.

## Same instant, three distances

| View | Visitor / hound distance | Before | After |
| --- | --- | --- | --- |
| Near | 5.67 / 8.14 m | [Day][near-day] · [Night][near-night] | [Day][near-day] · [Night][near-night] |
| Middle | 14.16 / 16.68 m | [Day](before-middle-day-220.jpg) · [Night](before-middle-night-220.jpg) | [Day](after-middle-day-220.jpg) · [Night](after-middle-night-220.jpg) |
| Far | 31.00 / 33.47 m | [Day](before-far-day-220.jpg) · [Night](before-far-night-220.jpg) | [Day](after-far-day-220.jpg) · [Night](after-far-night-220.jpg) |

[near-day]: ../issue-1620-replica-bodies/after-day-220.jpg
[near-night]: ../issue-1620-replica-bodies/after-night-220.jpg

The two near links in each light share a file on purpose. Both fresh
captures matched the earlier JPEG byte for byte. The two raw frames
also agreed at all 921,600 pixels. On returning to the near camera, the
two builds again agreed at the same draw. Extra draws affect the night
sky in both builds, so compare like draws.

We repeated the [two connections to a local zone](../issue-1620-replica-bodies/README.md)
on `2fa237a0` with both preceding patches, then with this change.
The capture clock held tick 220. The main scene and shipping HUD ran
at 1280 × 720, 70° field of view, in Godot 4.8 Compatibility.
Night uses the same controlled cool light, sky and fog as the first
comparison. At each step the camera moved back along its axis, by
0, 9 and 26 metres from the original position, then returned.
The zone finished both runs at tick 224 with hash `ebfdd85f1125044b`.
No game clock or trial switch changed.

At the visitor's chest the camera saw 114, 38 and 17 pixels per metre
(16.86 at the last stop). The visitor used levels 0, 2, 4 and 0 again.
All 53 bones kept the same pose within each pass. The stride phase
stayed at 4.09015 radians. Hiding each actor in turn confirmed that both
contributed pixels at all three distances. The hound's footprint in the
image stayed unchanged. Across the whole frame, including shadows,
114 day pixels and 89 night pixels changed by more than 8 levels out
of 255 at middle distance. At the far camera those counts were 43 and 39.

A separate camera sweep held a walking pose against transparency at
480 × 320. We compared the two builds at each integer scale from 120
down to 12 pixels per metre, without another movement packet. All
46 close frames through 75 matched exactly. At the four changes of
detail, 8, 15, 11 and 6 pixels crossed half opacity. In all 109 pairs
every such pixel had an occupied neighbour in the other silhouette
within a 3 × 3 square. This checks the outline in one pose. A few edge
pixels can still change shade and the test cannot rule out every glint in motion.

## Reference and remaining gap

The [character brief](../../art-direction/README.md#characters-clothing-and-equipment-222-224-228)
uses this [Kingmakers armour frame](https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2109770/ss_d76ac84d00070e687f758926a67a8dca58636e6d.1920x1080.jpg)
to ask how quickly a player can read an outfit. This comparison uses
the project's written observation. The external image was unavailable.
Near the fire the light separates the shirt from the upper arm. In the
middle view the raised knee and upright head still read as a person.
At the far stones the low back and tail distinguish the hound. At night
the shoes merge with the trousers and the far paws are hard to pick out.
The neutral clothing still cannot identify an individual visitor.

## Originality

The aim is to recognise a person and an animal quickly. The ragged
shirt, the pale hound's diagonal trot and the fire ring in Ashfall Reach
come from this project. The existing kit meshes, cloth materials and
walking solver supply the images. No outside costume, character,
animation, artwork or shot was copied. The shared convention is the
third-person view of a medieval figure.

## What costs a frame

The [benchmark](../../../client/tools/replica_benchmark.gd) follows the
[original measurement](../issue-1620-replica-bodies/README.md#crowd-cost).
Godot `4.8.stable.official.6b1d9928d` ran on the same Xeon Platinum 8370C,
Mesa 25.0.7 llvmpipe, Compatibility, virtual Xorg, two rendering threads
on CPUs 3 and 4, VSync off, 640 × 360. The simulation advances 1/30 s
per frame. Wall time varies with load. Other tests shared the machine.
The earlier 556 and 2,762 ms describe a different run. All ratios below
use fresh measurements on this machine.

The orthographic grid keeps everyone in view. One actor is a person.
Larger groups alternate people and hounds. Both kits are loaded.
Every actor moves 50 mm each frame. There is one light, no terrain,
no HUD and no network traffic. After five warm-up intervals, the
11th of 20 sorted times between completed draws represents a run.
The 19th gives p95. Each cell below shows three runs in milliseconds.
The controls change one part of the reviewed renderer in a scratch copy.

| Control | 1 | 20 | 100 |
| --- | --- | --- | --- |
| Markers | 13.95 / 12.78 / 42.51 | 75.01 / 74.13 / 153.25 | 348.81 / 401.15 / 338.54 |
| Reviewed | 47.91 / 47.91 / 76.44 | 323.16 / 301.88 / 611.62 | 1513.39 / 3301.81 / 2721.86 |
| One triangle per surface | 19.04 / 20.24 / 20.34 | 85.66 / 83.23 / 99.61 | 467.66 / 407.26 / 368.35 |
| Unlit, one material | 50.28 / 80.15 / 84.15 | 614.08 / 594.34 / 495.62 | 2615.47 / 1451.83 / 1429.41 |
| Frozen pose | 77.45 / 39.79 / 34.36 | 504.37 / 259.57 / 271.42 | 1699.81 / 1226.80 / 1276.72 |
| Hidden, still walking | 30.81 / 14.92 / 31.00 | 41.63 / 15.06 / 28.26 | 23.24 / 22.13 / 38.94 |
| Hidden, frozen | 35.01 / 9.73 / 19.66 | 30.87 / 11.88 / 27.59 | 12.73 / 12.92 / 31.35 |
| Hidden anchors alone | 39.76 / 11.19 / 20.13 | 13.48 / 11.73 / 18.93 | 31.42 / 11.14 / 23.08 |
| Shadow control, off | 41.10 / 44.66 / 40.53 | 330.49 / 325.56 / 294.34 | 1587.78 / 1746.38 / 1487.00 |
| Shadow control, on | 79.70 / 71.69 / 60.97 | 364.88 / 454.00 / 358.32 | 1767.50 / 1983.09 / 1799.82 |

- **Geometry.** One triangle per surface keeps the original vertex
  buffers, blend shapes, poses, materials and 5 / 70 / 350 submissions.
  The medians fall from 47.91 / 323.16 / 2721.86 to
  20.24 / 85.66 / 407.26 ms. This removes most of the work of
  filling pixels along with the triangles. One dressed person submits
  30,262 triangles here. A hound adds 464.
- **Materials and shaders.** Replacing every surface with the same
  unlit material leaves 30,262 / 307,260 / 1,536,300 triangles. It
  does not give a repeatable saving across group sizes. The fitted
  bodies already share their materials.
- **Skeleton and animation.** Freezing keeps translation and skips
  pose changes and automatic animation. It also lets the renderer
  reuse a pose. With drawing disabled, posing changes median view
  update time from 0.060 / 0.275 / 0.957 to
  0.229 / 1.449 / 4.931 ms. This isolates the work in the
  view update. Freezing a visible body also changes the cost of skinning
  it. We kept each moving pose and reduced how many vertices it moves.
- **Nodes.** The frozen hidden trees have 11 / 170 / 850 descendants.
  Reducing them to 1 / 20 / 100 anchors gives view updates of
  0.053 / 0.174 / 0.889 ms. The frame measurements
  for these two hidden cases overlap. They do not establish a separate
  wall time per node.
- **Shadows.** The original benchmark light casts no shadows at any
  count. The last two rows repeat the reviewed grid with only that
  setting changed, alternating the order. Draws double to 10 / 140 / 700.
  The differences between the medians are 30.59 / 39.32 / 212.04 ms.
  The pictures retain the actual shadows of the game.

These tests overlap. Subtracting all the rows from one another would
count the same work more than once. We kept the shaders, normal
animation rate, shadows, rigs and scene tree. Godot already skips draws
outside the view. Poses keep advancing there, so a returning actor and
a shadow cast into view keep their place in the stride.

## Why compact the mesh

Fitting removes covered triangles and loses the distance levels on
the skin and trousers. Restoring only the smaller index lists still
left the renderer processing unused vertices. The medians
across three runs were 158.92 ms for 20 close and 290.75 ms for 100 spread.
In a separate short diagnostic on CPU 2, 100 bodies kept the same
115,100 triangles and 350 draws. Baking the fixed skin blend alone
took 674 ms. Dropping unused skin vertices too took 465 ms.
The unchanged controls on either side took 1,043 and 909 ms.
That five-frame diagnostic guided the choice. The three-run timings
below measure the actual change.

[Replica detail](../../../client/scripts/replica_detail.gd) builds four
reduced levels once per view on the first visitor. It bakes only the
fixed outfit shapes. Each person still has a separate skeleton.
Skin and eyes go from 15,217 vertices to 3,829, 2,010, 1,096 and 610.
Trousers go from 1,540 to 1,540, 596, 332 and 332. Equal levels share
the same mesh. The shirt, shoes and hound keep their imported levels.
The original meshes and blend weights return up close.

The switches use projected size at chest height. Below 75, 51, 31
and 17 pixels per metre the allowed errors are 8, 16, 26 and 50 mm.
Moving back towards the camera needs 6% more pixels to switch back.
Even there the nominal error stays below one pixel. With no camera or
no generated levels the original geometry is available.

## Results

The last two views use a 75° perspective camera at (0, 3.8, 6.1) facing
(0, 0.8, 0). The close group stands five across and four deep with
1.8 m between columns and 1.5 m between rows. All 20 draw.
The spread group occupies ten rows across the 40 m demo square at
4 m spacing. All 100 update and about half are in view. The grid
above also tests the case with all 100 visible. Projected size depends
on resolution. Twenty full-detail foreground portraits would cost more.

Markers use `2fa237a0`. Reviewed adds the first two patches. Compact
adds this one. Each build ran in three fresh processes. Markers and
Compact ran in alternating order. Each ratio divides the two medians.

| View | Marker ms | Reviewed ms | Compact ms | Compact / marker |
| --- | --- | --- | --- | --- |
| 1 grid | 13.68 / 13.83 / 22.44 | 41.61 / 43.60 / 41.80 | 20.31 / 16.88 / 15.14 | 1.22× |
| 20 grid | 72.50 / 85.71 / 73.10 | 302.46 / 300.28 / 293.73 | 69.00 / 68.77 / 67.58 | 0.94× |
| 100 grid | 311.96 / 307.38 / 304.47 | 1649.31 / 1669.04 / 1466.24 | 265.07 / 362.40 / 292.09 | 0.95× |
| 20 close | 100.02 / 96.18 / 101.68 | 392.37 / 370.13 / 404.73 | 114.64 / 124.18 / 133.73 | 1.24× |
| 100 spread | 179.11 / 178.93 / 181.63 | 765.84 / 758.85 / 1041.02 | 198.39 / 183.84 / 178.11 | 1.03× |

The following are medians across the three runs. Sync times the view
update. Join times its first call for a fresh group. Memory is total
Godot static memory in MiB, excluding driver memory. Draws and triangles
come from the final frame.

| View | Build | Frame ms | p95 ms | Sync ms | Join ms | MiB | Draws | Triangles |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 grid | Markers | 13.83 | 28.34 | 0.042 | 0.35 | 58.62 | 1 | 3456 |
| 1 grid | Reviewed | 41.80 | 52.71 | 0.204 | 128.32 | 62.06 | 5 | 30262 |
| 1 grid | Compact | 16.88 | 32.63 | 0.225 | 267.18 | 62.14 | 5 | 2090 |
| 20 grid | Markers | 73.10 | 129.14 | 0.130 | 5.11 | 58.77 | 20 | 69120 |
| 20 grid | Reviewed | 300.28 | 329.25 | 1.119 | 152.92 | 63.42 | 70 | 307260 |
| 20 grid | Compact | 68.77 | 96.67 | 1.203 | 364.23 | 63.50 | 70 | 25540 |
| 100 grid | Markers | 307.38 | 391.78 | 0.487 | 24.87 | 59.44 | 100 | 345600 |
| 100 grid | Reviewed | 1649.31 | 1991.33 | 5.187 | 212.03 | 69.45 | 350 | 1536300 |
| 100 grid | Compact | 292.09 | 381.51 | 5.150 | 668.97 | 69.52 | 350 | 127700 |
| 20 close | Markers | 100.02 | 126.54 | 0.123 | 4.16 | 58.85 | 20 | 69120 |
| 20 close | Reviewed | 392.37 | 521.07 | 1.236 | 88.09 | 63.72 | 70 | 314566 |
| 20 close | Compact | 124.18 | 225.34 | 1.314 | 237.89 | 63.80 | 70 | 51806 |
| 100 spread | Markers | 179.11 | 282.45 | 0.465 | 22.21 | 59.43 | 50 | 172800 |
| 100 spread | Reviewed | 765.84 | 887.52 | 5.096 | 187.98 | 69.39 | 172 | 771306 |
| 100 spread | Compact | 183.84 | 314.34 | 5.834 | 360.94 | 69.47 | 172 | 79510 |

All three close pairs stayed under 1.5× and all three spread pairs
under 1.3×. These targets cover median frame time. Long frames remain,
especially in the close group. Building the shared levels raises first
join time and adds about 0.08 MiB to the single-visitor reading.
There is no mesh construction at a camera threshold. These software
renderer results do not establish real-time play, GPU speed or export
template behaviour.

The [view test](../../../client/tests/replica_view_test.gd) counts visible
kit parts and surface passes without timing a machine. The limits are
four meshes and five colour passes for a player, one mesh and two
passes for a hound. It also checks shared visitor materials, shrinking
vertex buffers, the return fit and stability at the far boundary.
