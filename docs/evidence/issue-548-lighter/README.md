# Raised stone without the extra light passes

Left is `7231450`, right is this change. Camera, person, light and game tick match.
Both stone settings are on. They stay off by default.

![Near, day](near-day.jpg)

![Near, dim](near-dim.jpg)

![Middle distance, day](middle-day.jpg)

The patches, cracks and lips keep their places. The ground close to the camera is
a little lighter: the mean difference is less than half a step of 255 per channel.
In dim light the side of a low lip still almost disappears into the ash. That was
so before, and it is why the settings stay off.

## Cost of one frame

Each number is the middle of three fresh runs of Godot 4.8 at 1280 × 720 on a
software renderer. The ratio compares with ordinary ground in the same build.
The limit in the issue is 1.10.

| Setting | Before | After |
| --- | ---: | ---: |
| Raised stone | 1.447 | 0.970 |
| Regional stone alone | 0.926 | 1.036 |
| Both | 1.804 | 1.053 |

Ordinary ground itself moved by 6 % between the two builds, so read 0.970 as
"about the same as ordinary ground". A real graphics card was not measured.

| Setting | Peak memory before | After |
| --- | ---: | ---: |
| Raised stone | 198.84 MiB | 151.37 MiB |
| Both | 166.72 MiB | 145.03 MiB |

Loading is not faster in every case. With raised stone alone the first frame
came 1.65 s later, and with both settings 3.57 s earlier.

## Where the time went

Three torches deep inside the cave each made the renderer shade the whole outdoor
ground again. Rock encloses them, so no light of theirs reaches it. They now leave
the outdoor ground out. The torches at the entrance, the shrine and the sun still
light it, and the cave itself keeps every light.

The shader measures the distance to each region once instead of twice. It stops
looking for cells when the first nine already give the answer.

## Reference and originality

The look does not change here, so the reference is the one the raised stone already has:
damp, worn stone under low key light, as in [Fatekeeper](https://fatekeeper.thqnordic.com/),
the visual target of the [art guide](../../art-direction/README.md). The earlier pages for
[worn stone](../issue-548-worn-stone/README.md) and [footing](../issue-548-footing/README.md)
show how it got there. No picture, texture or layout from another game was used. The shapes
come from the Reach's own fracture cells and its wind-driven ash.
