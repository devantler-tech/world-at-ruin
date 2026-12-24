# Drifting ash on the standard launch

The 1600 × 900 native client built all six pools on an Apple M2 Pro using Godot
4.7.1 with Vulkan Forward+. The camera stayed 1.70 m above the hollow floor and
faced across the wind. Each capture used the same saved Wanderer. The new capture
ran with the ordinary launch settings.

The sheet shows the previous preview and the standard field at four seconds,
then three frozen controls and the eight new half-second phases in reading
order. These are first-party game frames scaled for the sheet.

![Previous and standard ash, three frozen controls, and eight moving phases](ash-motion.jpg)

The maintainer reviewed this comparison and chose to ship the new version on
[24 December 2026](https://github.com/devantler-tech/monorepo/issues/5595).

The maximum difference between identical frozen controls was 0.0004 mean
absolute RGB. At four seconds the moving field differed from every control by
at least 0.0068, with 25.83% of pixels changing. In the central foreground,
four-pixel luminance differences increased from 0.000183 to 0.001051 across the
eight moving phases. The stones, ground ridges and scrub remain legible as the
lower ash pockets move. Fine billow detail remains limited by the volumetric
grid.

The [Fatekeeper launch trailer at 1:05–1:08](https://www.youtube.com/watch?v=wpShpSfDOSE&t=65s)
and [gallery frame](https://fatekeeper.thqnordic.com/game-sites/fatekeeper/content/screenshots/screenshot-02.png)
are the references for visible gaps between moving pockets and for foreground
silhouettes. The Reach uses fixed local pools, an analytic crosswind field and
its own terrain, ash colour and low settling layer.

| Renderer at the same camera | First pass p95 GPU | Repeat p95 GPU |
|---|---:|---:|
| Shipped whole-pool swell | 11.973 ms | 11.455 ms |
| Standard spatial field | 11.445 ms | 12.288 ms |

Each pass used 180 nonzero samples after warm-up. These are measurements of
this camera and device. Headless checks cover the six placements, the
volumetric capability gate, shared wind, the production clock and the field's
temporal mean.

To reproduce the frame sequence, use the existing windowed `ash_motion`
scenario with isolated player state.

```sh
WAR_SCENARIO=ash_motion \
WAR_SHOT_DIR=/tmp/ash-motion \
WAR_SAVE_PATH=/tmp/ash-motion-character.json \
WAR_VAULT_PATH=/tmp/ash-motion-vault.json \
WAR_BOOT_RECOVERY_PATH=/tmp/ash-motion-recovery.json \
WAR_DISCOVERY_PUBLISH_STATE_PATH=/tmp/ash-motion-discoveries.json \
godot --path client --rendering-driver vulkan --resolution 1600x900 res://tools/frame_capture.tscn
```
