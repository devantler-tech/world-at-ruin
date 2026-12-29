# Held forward at the Wardens’ Shrine

Part of #1463. Read each strip from top to bottom. In the middle frame the
wanderer on main has entered the pillar. In the last frame the wanderer has
walked through it toward the hearth. With collision enabled the runner reaches
the east face and stays there with forward and sprint held.

| Main at `8bdea98` | Matched zone and prediction |
| --- | --- |
| ![Approach, entry into stone and emergence toward the fire](before.jpg) | ![Approach, contact and sustained stop on the near side](after.jpg) |

## Reproduce the run

Use the [private trial](../issue-812-predicted-body/README.md) with a local
TLS zone, observer 1, `-movement-intents` and the default three-tick hold.
Both runs use `WAR_ZONE_MOVEMENT=1 WAR_PREDICTED_MOVEMENT=1`. On the patched
zone add [the shared layout option](../../../server/README.md#opt-in-collision-with-ruins).
Use matching builds. The client cannot detect a flat server from v3 packets.
Ordinary launches and either switch off leave local physics in charge.

The normal launch scene loaded a disposable copy of `golden_recipe_v3.json`.
Once `PREDICTED_MOVEMENT_ACTIVE` appeared, an external driver steered to
approximately (10.16, 0) m east of the shrine, facing west with camera pitch
−0.9 radians. It sampled the approach, held `move_forward` and `sprint` for
about one second (30 zone ticks), then kept them pressed for the last sample.
The white capsules are other trial replicas. The HUD is unchanged.

| Run | HUD tick | Server X (m) | Predicted X (m) | Drawn X (m) |
| --- | ---: | ---: | ---: | ---: |
| Main, Z = 0 m | 3609 | 10.159 | 10.159 | 10.159 |
| Entering | 4232 | 6.302 | 6.036 | 6.187 |
| Through | 4678 | 3.908 | 3.642 | 3.743 |
| Patched, Z = 0.005 m | 3475 | 10.159 | 10.159 | 10.159 |
| Contact | 3869 | 6.559 | 6.559 | 6.559 |
| Still held | 4239 | 6.559 | 6.559 | 6.559 |

The first monolith ends at X = 6.259 m. Observer 1 has a 0.300 m radius.
The contact centre is therefore 6.559 m. Each strip stacks three complete
960 × 540 game viewports captured in Godot 4.8.stable.official.6b1d9928d,
OpenGL Compatibility on llvmpipe under virtual Xorg. On-demand drawing and
readback stalled polling during capture, so the HUD tick intervals include
those stalls. The only image processing was vertical stacking and JPEG
encoding at quality 70. Verify with `sha256sum -c SHA256SUMS` here.

## Prediction and checks

The explicit `ruins_v1` mode extends the isolated step from
[ADR 0026](../../adr/0026-keep-client-ground-prediction-explicit.md).
The first snapshot identifies the demo actor. Actors 1, 2 and 3 use the
zone's respective speeds of 4, 6 and 2.5 m/s and radii of 300, 300 and
400 mm. Unknown actors or unusable geometry refuse prediction. The old
flat fixtures stay flat. Correction decay retains its timing and clips
visible movement at stone. Transport, input ownership and lead are unchanged.

Run the server checks linked above, then from the repository root run
`./tools/run-client-test.sh ruin_step_golden_test`. The two tiers check 81
positions across walking, sprinting, a corner, a roughly 590 mm gap, a wall
slide, an embedded start and a negative grid cell. Only the test bounds
expand to reach the real wall. Moving one pillar 200 mm east on one side
breaks the walk at tick 7 (6,759 mm instead of 6,738 mm). The client also
checks replay from an earlier acknowledgement and a delayed join.

## Visual review

The [character-motion reference](../../art-direction/README.md) is the
[Kingmakers announcement trailer, 1:06–1:10](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s).
The cue is how clearly a follow camera shows the runner's movement relative
to scenery. The near-side stop reads clearly, but the high angle hides the
feet against the stone and the plain replica capsules distract from the runner.
Keep this trial opt-in. The frames cannot establish smoothness under latency
or two-player crowd behaviour. Those still need hands-on play.

**Originality note.** The contact point comes from our seeded shrine
collider. The route follows the line from our hearth to the eastern stone.
Our own follow camera and live trial HUD show the result. No reference media,
models or animation were imported.
