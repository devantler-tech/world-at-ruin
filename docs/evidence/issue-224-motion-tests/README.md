# Motion checks for #224

Apply the tests first to main at `cc229f6`. The required regression runner
uses its base's scenes against product code. Land this change independently
before evaluating a new gait. There is no change to the player or motion here.

## What changes in the five existing scenes

| Scene under `client/tests/` | Regression being measured |
|---|---|
| `breathing_idle_test` | Sample 36 seconds at 60 Hz. Permit a change of support leg. Check for jumps, motionless channels, collapsed breaths and loss of opposition. Freeze compares the whole pose at the requested clock time, including translation. |
| `walk_locomotion_test` | Check limb excursions, opposed pairs, joint flexion and distinct trajectories on an assembled body. Measure distance in strides, verify subdivision invariance at each settled speed and compare both edges of a speed change with the target poses. |
| `planted_feet_test` | Check both feet at nine points around each midstance, including ankle and ball displacement. Heel and toe roll need a stationary contact point while the ankle moves. Scan the rest of the cycle for lift, contact and continuity. Subtract the level-ground trajectory from the terrain handoff. Keep the shared paw path and leg solver covered. |
| `jump_motion_test` | Verify both knees gather and limbs stay uncrossed. After a real jump allow weight transfer while requiring two grounded feet, relaxed knees and lowered arms. |
| `replica_view_test` | Compare the stationary peer to its own pose, preserve the packet polling check and allow a short stop before requiring a settled human. |

Run each with Godot 4.8 after the editor import. For example,

```bash
godot --headless --editor --quit --path client
for scene in breathing_idle walk_locomotion planted_feet jump_motion replica_view
do
  godot --headless --path client "res://tests/${scene}_test.tscn" || exit 1
done
```

The `before/` folder in the review bundle holds the 60 Hz baseline and
`AUDIT.md`. Read `wanderer-stance.jpg`, `wanderer-walk.jpg`,
`wanderer-sprint.jpg` and `wanderer-jump.jpg` left to right, then down.
The [art guide's moving reference](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s)
is Kingmakers, 1:06–1:10, for readable follow-camera strides. See the review
bundle's `reference.md` for the viewed cuts and limitations. The baseline
still shows hurried pacing, little hip motion and poor arm timing. A check
that passes on it cannot prove the improvements. The subsequent product
change needs separate checks for those gains and fresh moving evidence.

## Originality

The target is legible balance. Measurements use this kit's joint centres,
the controller's distance and the game's own terrain. The contact windows,
clock subdivision experiment and paired slope probes are original test
choices. No external designs, poses or reference media enter the tests.
The remaining overlap is generic biomechanics.
