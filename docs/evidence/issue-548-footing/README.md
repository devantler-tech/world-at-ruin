# Footing in the worn clothes

The left column is `d2edac2`. The right is the same walk with contact corrections.
Read down the pairs. The camera, clothing, light and input ticks match.
The character travels uphill across the edge at seed 5481537. The stone setting is
on in both columns. Both stone settings remain off by default.

![Approach at ticks 9 and 12](steps-09-12.jpg)

![The uphill step at ticks 15 and 17](steps-15-17.jpg)

![Leaving the lip at ticks 20 and 25](steps-20-25.jpg)

## How to read the step

At tick 9 the tip of the old leading shoe is cut off. By tick 12 the stone
hides that shoe up to the ankle. On the right the whole toe clears the lip.
At tick 15 the raised knee still reads against the rock. At ticks 17 and 20
the old rear leg appears to enter the slope. The corrected pose keeps both shoes
visible. By tick 25 the front foot is on the higher surface in both views.

The bent knees at tick 20 still look like a deep crouch. Foot placement alone
does not make the stride natural. There is still a risk of sliding as the walker slows down. Each panel joins two native 832 × 520 views recorded
in Godot 4.8 on a virtual display with the compatibility renderer and the game HUD.

The project uses the [Kingmakers announcement at 1:06–1:10](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s)
for the relationship between the camera and a readable moving body.
This follows the [project's description](../../art-direction/README.md) of that passage.
The fixed side view here exposes the shoes more clearly than a rear view.
It does not establish that the follow camera or sprint is at that standard.

## What the tests measure

`stone_paths.gd` shuffles the actual tops with seed 5481409. Each printed case seed is
that seed plus the route index. Run the scene to repeat the order. The terrain seed is 1409.
Each of 32 paths per feature runs both ways under walk and sprint input.
A path crosses the selected top, open lip, shared boundary or junction of three raised
tops. We reject obstructed paths and require at least 15 mm of grade.
The capsule has to pass within its radius of the target and reach the far end.
The shortest paths start at rest and test acceleration. They do not all reach sprint speed.

`stone_walk_test` drives the real controller at 60 Hz. It includes 512 grounded crossings,
64 jumps and 33 stationary holds. For 32 of those holds the centre starts just outside
a lip. The last starts in bare ground between raised surfaces and must stay there.
At landing the neutral test puts the capsule centre within 15 cm of a lip
on seven walks and six runs.
A jump elsewhere still has to take off, land and finish.
A missing floor, an unfinished crossing or a body passing through the top fails the test.
Each layout also has a flat 200 mm block above the gap to test the floor under a stationary body.

`stone_sole_probe.gd` reconstructs each shoe from the mixed mesh, bone weights,
bind transforms and posed skeleton. A ray from each distinct vertex meets only
the terrain, the solid slab faces and any low solid object the capsule rests on. `ground_plate_surface_test` independently
compares those faces with the draw stream. A sole on a slope can rest on one
edge, so contact is the smallest vertical gap per shoe. The toe and heel need
not both touch. Any shoe may sink at most 15 mm. A planted shoe may float at most
15 mm. This is a quarter of the shortest raised lip. A swinging foot or a jump
can clear the ground by more.

Standard coverage includes regular moving samples, the approach to each target,
the landing and the next tick, braking and rest. The long form reads both shoes
every movement and braking tick. All 556 distinct cloth-shoe vertices count.
The denser leather and armour use a one-centimetre grid in the motion code.
The reported vertex limits apply to these cloth shoes. They do not bound every
point inside a drawn triangle or every combination of body and clothing.

| Layout | Shoe checks | Planted checks | Worst sink, mm | Seed and tick | Worst gap, mm | Seed and tick |
| --- | ---: | ---: | ---: | --- | ---: | --- |
| Neutral | 71,482 | 31,403 | 4.302 | 5481977, 2 | 0.231 | 5481885, 17 |
| Regional | 71,612 | 31,223 | 1.182 | 5481950, 17 | 0.344 | 5481890, 12 |

Each row counts one extended replay. The running total of checks is for both shoes.
The table excludes the extra block. The independent probes tested 39,780,132 vertex positions
over the two layouts. In the regional run the body landed within 15 cm of a lip on
8 walks and 3 runs.

~~~bash
bash tools/run-client-test.sh stone_walk_test
godot --headless --path client --fixed-fps 60 res://tests/stone_walk_test.tscn -- every-stone-tick
godot --headless --path client --fixed-fps 60 res://tests/stone_walk_test.tscn -- regional-stone
~~~

## What went wrong

- The engine's triangle helper rounded corners. At X −60.617386, Z −109.306480,
  a ray just inside the edge missed the step. Using the draw vertices restored the hit.
  A neighbouring point outside another edge lost a false hit.
- Picking the first tolerant footprint returned the lower height near a seam.
  The closed footprint and the highest supporting top give the expected −0.764501 m.
- Following a steep slope after it ended let the pelvis keep dropping. The standing
  regression check holds the height constant for 60 more ticks.
- Thirty ticks lost support on ordinary descents. Increasing floor snap to the full
  step still left thirteen. Sweeping the capsule downward from support removed them.
  A 25° sprint needs gravity to continue if the sweep grazes a wall while braking.
  The sweep follows only terrain and raised stone. Pulling down every wall erased
  the five unsupported ticks when leaving a 400 mm test platform. An extra
  vertical ray under the centre restored that fall but also lost support five
  times on slopes. Restricting the sweep to ground surfaces preserves both.
- Fitting only sixteen points per shoe missed 85 mm of penetration just after landing
  seed 5481719. Testing all distinct cloth-shoe vertices exposed it.
  The regional landing at 5481611 also spans a slope and a raised lip together.
  A limit sized for the slope alone left one planted shoe 408 mm above the ground.
- On a separate 200 mm block, the first shoe correction pulled one foot 192 mm
  into the block. Disabling the correction still left a 53 mm error. The player
  now checks which solid holds up the capsule. If it is a prop, each shoe also
  samples the prop's surface within a step.
- In the regional run at seed 5481500 a sprint carried the player onto a small
  rock while braking. Extending its plane under both shoes left one 179 mm above
  the ground. One foot belongs on the rock and the other on ash. A second sprint
  at 5481792 exposed a 20 mm miss when the rock was close to ground level.
  The test includes the supporting object in its vertical rays at both heights.
- Asking the shrine for the base height put the recovery point 65 mm too low.
  The preview now keeps the same ten centimetres of clearance over the top.

## Prediction and the zone

Replay each set of 609 routes on both sides, plus three walks into monoliths.
The client sends ordinary movement inputs at 30 Hz.
The bounds expand from ±20 m to ±100 m. The test uses immediate acknowledgements. Display interpolation can stop at an
obstacle corner before the fixed position. Both displayed and fixed horizontal
positions must agree between preview settings.

~~~bash
trace=$(mktemp -d)
export WAR_STONE_ROUTES="$trace/paths.json"
bash tools/run-client-test.sh stone_prediction_test
go -C server test -count=1 -v ./zonesock -run '^TestCrossTierRuinPositions$'
export WAR_STONE_ROUTES="$trace/regional.json"
godot --headless --path client --fixed-fps 60 res://tests/stone_prediction_test.tscn -- regional-stone
go -C server test -count=1 -v ./zonesock -run '^TestCrossTierRuinPositions$'
~~~

The maximum horizontal difference was 0 mm over 24,269 neutral and 24,275 regional zone ticks.
The zone owns planar movement and stops at ruins. Ground height and hops are local.
On raised stone there were 16,466 neutral and 16,683 regional display samples.
The largest height error against expected ground plus hop over all points was 0.0036 mm.
In the extra dressed hops the body centre landed 23.699 mm from the neutral lip
and 24.325 mm from the regional lip. One shoe touched within 0.006 mm in each case.
The other remained in the air.
Placing the shoe before applying the displayed position caused 49.275 mm of
penetration on tick 11 of seed 5481537. A one-millimetre edit to a trace also
failed the Go replay. No production networking change is needed.

## Originality

The aim is legible weight on a raised edge. The Reach supplies the slab field,
the wanderer's rig and the worn shoes. The contact solve follows the deformed
sole, uses the height of the actual footprint and keeps the original gait arcs.
No reference pose, scene, costume, camera path or image was imported.
The step is generic. The remaining visual risks are stiffness and sliding when slowing down.
