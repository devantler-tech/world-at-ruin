# Default walk and sprint

The standard macOS client booted the Reach with a saved Wanderer. The normal
movement and jump inputs drove the player at 6 m/s walking and 10.5 m/s
sprinting. These frames sample both continuous 60 Hz runs around takeoff,
midair and landing.

![Walk and sprint frames before and after takeoff and landing](gait-transitions.jpg)

The first animation step changed the most affected limb by the following angles
across five approach phases. The test also checks that the pose settles into the
next gait. The planted-foot regression exercises flat ground and uneven terrain.

| Gait | Takeoff | Landing |
|---|---:|---:|
| Walk | 1.27° | 0.84° |
| Sprint | 1.72° | 1.19° |

The [Kingmakers announcement trailer](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s)
at 1:06–1:10 is the movement reference. In the sprint frames, the full stride
remains readable as the follow camera tracks the player. The existing camera
keeps that framing through the jump. Dedicated turn and landing-impact
animations remain tracked in [#224](https://github.com/devantler-tech/world-at-ruin/issues/224).

The [gait-drive evidence](../issue-516-gait-drive/README.md) records sustained
travel and contact. The [planted-feet evidence](../issue-904-planted-feet/README.md)
shows the authored fixed-phase poses.
