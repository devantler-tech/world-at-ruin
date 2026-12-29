# Two players and one ash hound

[Issue #1620](https://github.com/devantler-tech/world-at-ruin/issues/1620) follows
[the release frame from #812](../issue-812-predicted-body/released.png).
There a capsule sits against a pillar just behind the wanderer. Nothing on
the capsule tells us that it is the third scripted actor.

Here the local wanderer stands beside the fire. Watch the two shapes coming
in from the sides. The live counter stays at **two** throughout. Both
capsules on main look alike, even though the one on the left belongs to a
second person. With the new wire the person steps in from the left in a
shirt, trousers and cloth shoes. On the right a long back, a muzzle and
four moving legs pick out the ash hound. The colours get closer in the
dark. The outlines still separate them.

## Day

| Zone tick | Main (`c358c82`) | With entity kinds (`b7443e7`) |
| --- | --- | --- |
| 216 | ![Two capsules approaching the shrine](before-day-216.jpg) | ![The player strides in on the left and the hound approaches from the right](after-day-216.jpg) |
| 220 | ![Capsules closer to the fire](before-day-220.jpg) | ![The player lifts a knee as the hound reaches forward](after-day-220.jpg) |
| 224 | ![Capsules passing the stones](before-day-224.jpg) | ![The other foot comes forward and the hound gathers its legs](after-day-224.jpg) |

## Night

| Zone tick | Main (`c358c82`) | With entity kinds (`b7443e7`) |
| --- | --- | --- |
| 216 | ![A capsule on either side of the fire](before-night-216.jpg) | ![An upright figure and a low animal in firelight](after-night-216.jpg) |
| 220 | ![Both capsules move towards the wanderer](before-night-220.jpg) | ![The fire catches the shirt and the hound's face](after-night-220.jpg) |
| 224 | ![The two markers near the fire](before-night-224.jpg) | ![The person takes the next step as the hound trots in](after-night-224.jpg) |

## What the camera proves

Godot `4.8.stable.official.6b1d9928d` drew the main scene at 1280 × 720
on virtual Xorg with the Compatibility renderer and Mesa llvmpipe. The
shipping HUD, terrain, shrine and local wanderer stay in view. These are
JPEGs saved directly from the viewport. The renderer lacks volumetric
fog here. Day uses the scene lights. Night is a controlled lighting test
with a blue key at 0.42 energy, a cooler sky and fog, and background
energy at 0.58. The harness changes the lights for each pair. The game
does not gain a clock or a night switch.

Both builds ran their own local TLS zone with `-movement-intents` and
the default three-tick hold. Two separate Godot connections used temporary
admissions for actors 1 and 2. The first runs the game with
`WAR_ZONE_MOVEMENT=1` and `WAR_PREDICTED_MOVEMENT=1`. The second sends
movement through `ZoneConnection`. Main uses v3, the change uses v4.
The harness uses isolated saves and a temporary certificate authority.

A temporary Go build overlay advances the normal zone tick on request
and allows ten minutes for socket idle while the software renderer draws.
It leaves the simulation, interest rules and frame encoding intact. The
clients join after tick 45. Actor 1 moves east for 22 ticks after tick 47
and stops at (−2.074, 0.985) metres in X and Z. Actor 2 sprints along
(0.45, 0.89) from tick 201. Actor 3 follows its own route. At tick 220 the
player is at (−2.220, −1.460) and the creature is at (0, 4.680).

The follow camera looks towards (0, 0, 1.1) with a spring pitch of −0.34
radians. Its origin is (−6.404019, 3.119147, 0.744907). The harness steps
Godot at a fixed 120 Hz, waits for the server states and draws at the named
ticks. Each shot checks active prediction, two replicas and the absence of
the observer. The zone finishes both runs at tick 224 with the same world
hash, `ebfdd85f1125044b`. These frames show pose changes. They cannot establish live pacing
or obstacle collision.

**Control.** At tick 224 the harness also passed the same positions and
radii to the new view with both kinds replaced by 255. Both shapes went
back to [neutral markers](unknown-night-224.jpg). The decoder tests
exercise unfamiliar bytes on the wire separately.

## Reference and remaining gap

The [character brief](../../art-direction/README.md#characters-clothing-and-equipment-222-224-228)
points to the [Kingmakers armour frame](https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/2109770/ss_d76ac84d00070e687f758926a67a8dca58636e6d.1920x1080.jpg).
It asks the surface to tell you what someone wears at a glance. At tick
220 the fire picks out the shirt. The trouser cuffs and shoes run together
in shadow. We can tell a person from a hound, but two visitors still wear
the same starter outfit. Their chosen appearance awaits #123.

The [motion brief](../../art-direction/README.md) cites
[the Kingmakers announcement trailer at 1:06–1:10](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s)
for a stride that stays readable as the camera follows the action.
The planted leg changes across the three frames. The camera stays still
and the hound's far legs overlap the near ones. The sequence cannot
establish foot contact throughout a stride. This comparison uses the
project's written observations. The external media were unavailable here.

## Originality

The aim is an immediate distinction between a visitor and an animal.
The Reach supplies the cloth outfit, the bone-tinted hound with a diagonal
trot and the firelit ring of standing stones. All meshes, materials and
rigs come from the project's existing character and creature kits. The
poses use its walking solver and the zone's positions. No outside image,
character design, armour, weapon or animation was imported or traced.
The similarity risk is the familiar third-person view of a medieval figure.

## Crowd cost

The [benchmark](../../../client/tools/replica_benchmark.gd) runs on both
trees from the same script. Each pair starts a fresh process for main
and then a fresh process for this change. Each process runs 1, 20 and
100 visible replicas in that order. One replica is a player. Larger
groups alternate players and hounds. All move 50 mm every frame, so the
unchanged-tick shortcut never helps here.

The test loads both kits first, feeds decoded states to the store, and
draws an orthographic grid with a single light. It leaves out networking,
terrain and HUD. The display is 640 × 360 on the same virtual machine
(Intel Xeon Platinum 8370C, Mesa 25.0.7 llvmpipe, two rendering threads,
CPUs 3 and 4). VSync is off. Other tests shared the machine. A fixed
simulation step of 1/30 s leaves wall time free to vary.

Each row covers 20 frame intervals after five warm-ups. Frame and p95
are the 11th and 19th sorted wall times between completed draws.
Sync covers only the view update, also the 11th sample after sorting.
Join measures the first sync for that group. Memory is total Godot
static memory after the group in MiB, excluding driver memory. The last column
records the last frame's draw call count.

| Run | Build | Bodies | Frame ms | p95 ms | Sync ms | Join ms | MiB | Draws |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | before | 1 | 38.24 | 81.45 | 0.049 | 0.98 | 58.62 | 1 |
| 1 | before | 20 | 182.52 | 477.85 | 0.176 | 164.94 | 58.76 | 20 |
| 1 | before | 100 | 843.55 | 1035.60 | 0.671 | 117.31 | 59.44 | 100 |
| 1 | after | 1 | 93.62 | 125.10 | 0.284 | 262.56 | 62.05 | 5 |
| 1 | after | 20 | 585.29 | 1092.13 | 2.529 | 246.84 | 63.41 | 70 |
| 1 | after | 100 | 2868.38 | 4373.21 | 10.936 | 578.04 | 69.44 | 350 |
| 2 | before | 1 | 34.64 | 151.38 | 0.051 | 0.96 | 58.62 | 1 |
| 2 | before | 20 | 103.62 | 163.65 | 0.220 | 6.57 | 58.76 | 20 |
| 2 | before | 100 | 384.77 | 462.42 | 0.697 | 35.04 | 59.44 | 100 |
| 2 | after | 1 | 93.44 | 163.43 | 0.311 | 275.88 | 62.05 | 5 |
| 2 | after | 20 | 563.16 | 1266.35 | 3.054 | 363.22 | 63.41 | 70 |
| 2 | after | 100 | 2762.46 | 3049.46 | 12.130 | 421.70 | 69.44 | 350 |
| 3 | before | 1 | 37.95 | 65.02 | 0.053 | 0.43 | 58.62 | 1 |
| 3 | before | 20 | 98.48 | 208.95 | 0.208 | 7.82 | 58.76 | 20 |
| 3 | before | 100 | 555.94 | 747.97 | 0.966 | 50.49 | 59.44 | 100 |
| 3 | after | 1 | 101.56 | 197.08 | 0.334 | 292.59 | 62.05 | 5 |
| 3 | after | 20 | 508.25 | 724.76 | 1.801 | 185.95 | 63.41 | 70 |
| 3 | after | 100 | 2489.73 | 3106.93 | 7.586 | 345.58 | 69.44 | 350 |

The 100-body group adds 10 MiB of static memory and takes the draw count
from 100 to 350. The median of the three frame readings rises from 556 ms
to 2,762 ms. Even the original capsules are too slow for real-time play
on this software renderer. These runs cannot establish a hardware GPU
budget. The client fits clothes once for the first visitor. Later visitors
reuse those meshes and keep separate skeletons.

### Separating updates from drawing

A second set of three pairs runs in headless mode. It measures the time
between process frames. The first three readings are **milliseconds per
moving frame**. The last three are **microseconds per unchanged sync**,
averaged over 200 more calls on the final tick after ten settling calls.
They measure how much work the view repeats between packets.

| Run | Build | Moving 1 | Moving 20 | Moving 100 | Same tick 1 | Same tick 20 | Same tick 100 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | before | 0.056 | 0.271 | 0.852 | 7.825 | 130.210 | 703.065 |
| 1 | after | 0.175 | 1.698 | 14.802 | 0.815 | 0.960 | 1.200 |
| 2 | before | 0.078 | 0.270 | 1.007 | 7.375 | 105.300 | 659.580 |
| 2 | after | 0.206 | 2.037 | 13.484 | 0.865 | 2.375 | 1.400 |
| 3 | before | 0.055 | 0.179 | 0.911 | 6.610 | 313.630 | 1836.835 |
| 3 | after | 0.234 | 3.029 | 14.596 | 1.150 | 1.235 | 0.740 |

For 100 bodies the median moving frame rose from 0.91 to 14.60 ms
without drawing. That includes posing the legs of all 100 bodies.
The median unchanged sync fell from 703 to 1.2 microseconds. The view
can skip copying and sorting the table between network updates. A short
pause lets legs return to rest when a quiet zone sends no further changes.
