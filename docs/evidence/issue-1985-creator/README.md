# The wanderer at the breach

Part of #1985, based on main at `943919446bfc83c2f2e26c14ea8214a88feb68c6`.
Its tree is identical to the final head of #2057 at
`f944969799e8e5479e6797affb20777cbbab672f`. Start with `WAR_WARDROBE=1`.
Without it the creator, HUD and dev log retain their original styling.

## The same start, before and after

Both runs use the first-run Wanderer and the same ragged shirt.
The release stays opt-in. The controls read as worked metal and the camera
keeps the subject clear. The smooth face, flat eyes and coarse shadow on
the old shirt still give the close view a mannequin quality.

| Screen | Before | After |
| --- | --- | --- |
| First morning | ![Before, cave and partly obscured body](before-creator-800x450.jpg) | ![After, four portraits and the whole figure](after-creator-800x450.jpg) |
| Torso | ![Before, distant torso](before-wardrobe-800x450.jpg) | ![After, framed shirt and visible hands](after-wardrobe-800x450.jpg) |

The two rows below follow the change from Torso to Head and the return to
the body screen. Each reads left to right at steps 0, 3, 6 and 12 from the
first post-input draw at a simulated 60 Hz. Each tile shows the entire
352 × 390 portrait area. The last column is past the 180 ms transition.
There is no reduced-motion preference in this client. Moving focus again
interrupts the previous trip at the current pose.

![Head close-up and return, four frames in each direction](travel.jpg)

## Using it

Pick a portrait with Left or Right and Enter. Selecting a preset replaces
the shape and outfit as before. Saved Outfit, Skin and Advanced open in
that order. The exit stays pinned while the contents scroll. The two turn
buttons remain below the model. In Wardrobe, move up or down through the
regions and right to a picture. Choose a worn item again to remove it.
Inspect moves closer to an equipped piece. Full view steps back. Escape
returns to the body. The D-pad, A and B follow the same route. Every choice
also takes a click.

An amber edge tracks focus. The chosen region keeps its brass plate when
focus leaves it. A filled diamond with Worn and an open diamond with Hidden
distinguish the two layer states. The disabled inspection button says
No item. Saved and Session retain the meanings in the
[wardrobe guide](../issue-1985-wardrobe/README.md). Nothing in the recipe,
writer vocabulary, equipment registry or save format changes.

## Reference and remaining gaps

The visual reference is the [Guild Wars 2 Sylvari hair and colour step](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg)
in the [character creation guide](https://wiki.guildwars2.com/wiki/Character_creation).
The host returned HTTP 403 here. The left column uses the
[existing frame review](../issue-1985-wardrobe/README.md#against-the-reference).
Direct side-by-side confirmation remains for a reviewer with access.

| What the reference does | What this build does | Remaining gap |
| --- | --- | --- |
| Gives the character clear space beside the choices | A single turntable in a separate world excludes the cave, HUD and labels | Only Inspect holds the pose still for comparison |
| Brings the edited region into view | All twelve regions have an automatic shot, plus closer inspection and a return to the whole body | Plain eyes and the old shirt's rough shading show at this distance |
| Uses a painted environment and brushed edges | Broken bridge spans recede into ash behind a warm key and blue rim. Pitted iron, dark recesses and chipped brass frame the plates | The backdrop is a fixed painting. Its layers have no parallax |
| Gives the headings distinctive lettering | Original wedge-cut capitals and a split sun flank the title. Heavier mixed-case labels keep small words readable | The running text still uses the engine's bundled face |
| Shows pictures and the current choice | Four portraits, individual clothing pictures and distinct focus and layer states | Some dark pieces still lack fine relief |
| Places colours below the options | Keeps the existing skin control and garment choices | No dye step |

For camera tracking, use the [character editor turn at 7:00–7:10](https://www.youtube.com/watch?v=F3G9bl1U-TE&t=420s)
identified in the [eye study](../issue-2024-eyes/README.md). Its documented
cue is a face kept readable while turning from the side to the front.
Here the model stays lit as it turns and inspection follows the posed mesh.
The reference does not establish a zoom duration. The short travel is our
own choice. The linked clip was not independently replayed here.

## Measurement

Godot 4.8 stable, virtual Xorg, Mesa 25.0.7 llvmpipe with three raster
threads, OpenGL Compatibility. Both builds use the enable switch. The
instrument places Player and CharacterCreator on the same isolated floor.
The expensive cave is absent from both runs. First opening costs, including
building the portraits and etching the plates, are outside the samples.
The display reported that it could not change VSync. Simulation advances
at 60 Hz. The readings are elapsed milliseconds per frame on the host.

Each cell lists three runs, each covering 32 consecutive post-draw intervals
after a warm-up. Move down to the first portrait and up to Wardrobe, or go
from Torso to Neck and back. Hold for 16 frames per stop, including travel.
Compare the mean of the three runs with the +2 ms budget. The host is noisy.
These results do not bound an individual frame or predict hardware FPS.

| Pixels | Screen | Before (ms) | After (ms) | Mean change (ms) |
| --- | --- | --- | --- | --- |
| 800 × 450 | Creator | 84.165, 142.352, 179.820 | 56.865, 54.471, 63.475 | −77.175 |
| 800 × 450 | Wardrobe | 122.647, 159.450, 238.311 | 66.544, 63.657, 100.174 | −96.678 |
| 1920 × 1080 | Creator | 253.442, 184.584, 304.811 | 130.770, 153.679, 204.326 | −84.687 |
| 1920 × 1080 | Wardrobe | 451.214, 376.483, 401.769 | 249.096, 351.626, 260.323 | −122.807 |
| 3840 × 2160 | Creator | 394.247, 357.026, 384.194 | 340.647, 289.154, 259.745 | −81.974 |
| 3840 × 2160 | Wardrobe | 828.027, 736.253, 802.110 | 425.574, 537.242, 756.450 | −215.708 |

The first 4K creator pass used a 1690 × 1872 multisampled portrait and
missed the budget (636.237, 332.094 and 378.596 ms, mean change +70.487 ms).
The new 4K run renders the figure into an 845 × 936 target. The interface,
control geometry and lettering stay native. The backdrop is painted once.
While the studio is opaque the world still ticks but does not draw underneath
it. A turn or change redraws immediately. The existing breathing idle is
sampled at 20 Hz between edits. Inspect holds the piece steady.

| Pixels | Smallest font (px) | Capital H (px) | Lowercase x (px) | Lowest contrast |
| --- | --- | --- | --- | --- |
| 800 × 450 | 13 | 9 | 7 | 5.798:1 |
| 1920 × 1080 | 31 | 22 | 17 | 6.149:1 |
| 3840 × 2160 | 62 | 44 | 33 | 5.960:1 |

For letter height, render H and x at each visible control's actual font and
size and count rows at half coverage. For contrast, compare the normal image
with a transparent-text pass at the same position, using the ratio of
linear sRGB luminances after adding 0.05. Opposite black and white passes
select strokes with at least 95% coverage. This excludes antialiased edges.
Samples cover the opening controls, Torso, Head with no item and a hat
hiding goggles. The figures describe the raw frames before JPEG encoding.

On the four full-frame JPEG pairs, the project's FrameMetrics probe
reported a 1st-to-99th percentile value span of 61.1–67.8% before and
76.7–80.3% after. Hue span went from 18.9–26.8° on the old body screen
and 175.2–181.1° on the old wardrobe to 216.9–223.6° across both new
screens. At thumbnail size the warm figure separates from the blue
distance and the main action stays visible. These frame-wide spans cannot
tell whether a particular label is legible or a face convincing.

The original camera is a negative control for automatic framing. On #2057
moving between regions without Inspect leaves the full figure unchanged.
The travel guard samples the camera midway, checks each new target, interrupts
a move and verifies the return to full height. With the opted-in stage
removed, the compact first morning also loses part of the body behind its
panel, as the before frame shows.

As a second control, make a disposable copy of the patched client. Replace
`_slot = slot` in `WardrobePortrait.inspect` with `_slot = ""` there and run
`wardrobe_portrait_test`. The unmodified build passed. With automatic
framing disabled the same test exited 1 with “camera never approached
the feet”. The return check compares two shots of the same breathing pose.

## Originality

The brief was to frame a choice and the body it affects in a single view.
The independent choices are the eroded causeway and warm breach against
blue ash, the split sun and cut capitals, and a patinated setting for
each garment with separate focus and layer marks. No reference-specific
layout, framing artwork, text, character or symbol was traced or imported.
The client renders its own models. The shader, contour alphabet, enamel,
marks and plates are first-party code under the repository licence.
Running labels use Godot's bundled face. No new external typeface, art,
model or reference file enters the project. The residual similarity is
the familiar device of comparing pictures beside a rotatable figure.

## Reproduction

Use Godot `4.8.stable.official.6b1d9928d`. The two regression scenes exercise
the production controls and camera. The first uses isolated saves and tests
a return from 4K. The second samples interrupted travel and the projection
of real posed vertices at eight angles on the lightest and heaviest bodies.

```bash
godot --headless --editor --quit --path client
./tools/run-client-test.sh wardrobe_view_test
./tools/run-client-test.sh wardrobe_portrait_test
(cd docs/evidence/issue-1985-creator && sha256sum --check SHA256SUMS)
```

The review bundle includes the capture and measurement scripts. The pictures
use a displayed first run through IsolatedBoot on virtual Xorg and OpenGL
Compatibility. Open Wardrobe with Enter, press Up twice to frame Head and
Escape to return. Native 1920 × 1080 captures accompany the review bundle
only. The retained pictures use the compact window. Keep raw images and
readback masks outside the repository.
