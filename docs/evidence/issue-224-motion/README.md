# Standing and moving like a person · #224

Every picture shows the same four starting characters: the Wanderer, the
Villager, the Elder and the Brute. "Before" is main at
`2e1401df1733b331b03562062c73584f0654b312`. "After" is this change. Both use
the same camera, light and inputs. The change is on by default, because it
improves how existing people already move.

## Moving pictures

| Clip | What it shows |
| --- | --- |
| [walk.gif](walk.gif) | 1.6 m/s, a gently pushed stick. One frame per 1/20 s. |
| [run.gif](run.gif) | 6 m/s, the normal keyboard speed. |
| [drive.gif](drive.gif) | The real player: start, stop, run, turn back, stop, jump and land. |

![Walking, before in the upper row](walk.gif)
![Running, before in the upper row](run.gif)
![Starting, stopping, turning back and jumping, before in the upper row](drive.gif)

## Frames to look at closely

| Sheet | Before | After |
| --- | --- | --- |
| [stand.jpg](stand.jpg) | Feet wide apart, arms held away with straight fingers. | The weight rests on one leg, the arms hang and the hands are relaxed. |
| [walk.jpg](walk.jpg) | A lunge with both knees bent. | The body rises over a nearly straight leg and the heel lands first. |
| [run.jpg](run.jpg), [sprint.jpg](sprint.jpg) | The walk played faster, with straight arms. | Both feet leave the ground, the knee comes through and the bent arms drive. |
| [stop.jpg](stop.jpg) | The legs fade to standing. | The knees take the load, then the body rises. |
| [turn.jpg](turn.jpg) | The body spins upright. | It sinks over the front foot and leans into the new direction. |
| [jump.jpg](jump.jpg) | The legs trail behind. | Push off, tuck, reach for the ground and absorb the landing. |

![Standing, before on the left](stand.jpg)
![Eight frames of a walk](walk.jpg)
![Eight frames of a run](run.jpg)
![Eight frames of a sprint](sprint.jpg)
![Eight frames of a stop](stop.jpg)
![Eight frames of turning back](turn.jpg)
![Eight frames of a jump](jump.jpg)

## What the tests hold

| Scene in `client/tests/` | Rule |
| --- | --- |
| `standing_weight_test` | The weight changes leg over fixed feet, with bent fingers and separate glances. |
| `gait_support_test` | 36 walks and runs keep the foot still on the ground. See [the measurements](SUPPORT.md). |
| `hands_beside_clothes_test` | Hands hang and swing beside the hips on seven body shapes, never in them. |
| `motion_edges_test` | Starts, stops, turns and jumps move the body under real input. |
| `pivot_step_test` | A reversal loads one foot, which stays within 2 mm while the body is slowest. |
| `body_weight_test` | A broad body runs about 23 mm lower than a slim one. |
| `moving_trousers_test` | No skin shows through the wool when the knee comes up. |
| `gait_curves_test` | The source angles stay within what a body can do. |

The four saved characters keep their look and identity. Speed, controls,
camera and collision are unchanged.

## Originality

### Intent

A small figure should have a readable centre of gravity at the normal play
distance, and different bodies should carry themselves differently.

### Reference

Watch the [Kingmakers announcement, 1:06–1:10](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s)
for how the shoulders and arms answer the legs in a sprint. The Elden Ring
overview trailer shows the quiet weight of a standing figure at
1:01.3–1:04.6 and the gather before a corner at 2:41.2–2:42.6.

### Independent choices

The joint angles come from a [CC0 library](../../../client/scripts/PROVENANCE-motion.md).
Stride lengths, timing, the path of the hips, the base width of each body, the
43-second weight and 37-second glance clocks, and the response to our
controller are made for this game's own characters and speeds.

### Boundary

No costume, character, frame, place, camera move or animation was taken from
the references. The shared part is ordinary human movement.

### Remaining gap

- The eyes follow the head, and the face does not react to effort.
- Outside the slowest moment of a sharp reversal, a shoe can still slide.
- Feet read the ground, not moving platforms.
- Loose hems and stacked armour were not judged in motion.
- The pictures use a plain studio, not the game's own light.
