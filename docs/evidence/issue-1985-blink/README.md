# A change of focus, issue #1985

[Sequence](blink.jpg) from the actual WardrobePortrait in Godot 4.8
Compatibility on Xorg with llvmpipe. The left column is the previous static
gaze. Five frames follow at the times below. The five source frames for each
earlier row matched pixel for pixel. Use a 512 × 384 window, 145 mm vertical
field and a fixed one-second idle. Advance only the eye clock. These samples
show closure and timing independent of the preview refresh rate.

Read the Wanderer, Villager, Elder and Brute from the top. The final
two rows show a double blink and a shift in gaze. With the new stance
in #2075 the Elder crop begins 20 pixels lower, at (128, 154).

The first four sequences start at 2.122, 2.504, 2.452 and 1.135 seconds and add
0, 36, 90, 201 and 275 milliseconds. The double blink starts at 6.942 seconds
and adds 0, 92, 273, 509 and 694 milliseconds. The glance starts at 75.187
seconds and adds 0, 20, 40, 60 and 270 milliseconds. These are inspection
samples, not a recording of how often the preview refreshes.

The rehearsal checks both lids meet at the requested closures. It does not
replace looking at each frame. At ordinary portrait size the motion is small.
At this magnification the eyelid seam is crisp and the skin shading is simpler
than on the cheek. The eyes shift attention without tracking an object.

## Motion reference and gap

[The Elden Ring editor at 7:00–7:10](https://www.youtube.com/watch?v=F3G9bl1U-TE&t=420s)
is the project's [eye reference](../issue-2024-eyes/README.md). A readable
rest between movements keeps attention on the player. Here each shift
takes 52 ms. The two edges meet on the curved eye. We still lack the
softer tissue movement around the socket. Compare the third and fourth
columns on the Elder. Inspect freezes the selected instant.

## Originality

The cue is a brief interruption in an otherwise quiet portrait. A shared
point of attention, a lower curved meeting line and two independently
seeded timing windows are our own choices. Our existing eye chart, six
local skin samples and a recipe hash supply all inputs. No reference
head, shader, animation or timing data was copied. The common mechanics
of a blink are the main similarity risk.
