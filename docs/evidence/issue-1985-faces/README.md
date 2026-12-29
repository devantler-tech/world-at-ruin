# Eyes in the embers

Part of #1985. Apply this review after the opt-in creator on main at
`d2edac29d31bfe3c0750edfa5d88c967790c6af5`. Both sides have
`WAR_WARDROBE=1`. The client still starts with the switch off.

## What made the head look unfinished

All rows show Wanderer, Villager, Elder and Brute from left to right.
The camera, posed body and light match between the two captures.
The top row faces the viewer. The lower row turns 36 degrees.

![Four original heads in the wardrobe lights](before-heads.jpg)

![The same faces with brows, lid shadows and reflected light](after-heads.jpg)

| Cue | Before | Change and remaining gap |
| --- | --- | --- |
| Proportions | The four jaws and noses really differ. Strong light erased the softer transitions between them. | Keep every vertex and slider. Wrapped light and a cooler socket give the cheek and nose different planes. The ear and jaw outlines still show facets. |
| Eyes and lids | A circular iris sat between two pale wedges with no clear lash line. | A narrower dark iris border, upper lid shade, crease and a wet highlight show which way the head faces. The gaze stays fixed. |
| Brow and expression | Little contrast above the lids left the eyes looking startled. | Asymmetric, tapered hairs follow the moving sockets. The inner ends dip slightly. There is still no blink or change of expression. |
| Mouth | One bright area ran across both lips. | A deeper upper lip, darker corners and a small hollow under the lower lip separate the volumes. The mouth stays at rest. |
| Skin and hair | One roughness value covered both dry cheeks and the nose. The hairline washed out in the key light. | Seeded pigment, warm cheeks, dry and moist zones, small normal changes and a broken edge to cropped hair. Silvering shows through on the Elder. The hair has no projecting strands. |

## In different light

Each pair below shows the same four heads in the Reach daylight and then
in reduced ambient light beside a cave torch. The game has no night clock.
This is a low-light test of the actual meshes and materials. The wardrobe
itself retains its studio lighting.

![Original daylight and torchlight comparison](before-light.jpg)

![Revised daylight and torchlight comparison](after-light.jpg)

## Reference and release decision

The [earlier wardrobe assessment](../issue-1985-wardrobe/README.md#against-the-reference)
compares the player beside the choices with the
[Guild Wars 2 Sylvari editor](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg).
For the eyes the [project's review](../issue-2024-eyes/README.md) identifies
[the Elden Ring editor turn at 7:00–7:10](https://www.youtube.com/watch?v=F3G9bl1U-TE&t=420s).
The comparisons here use the recorded observations. No reference images or
video were imported or played back for this build.

| Recorded target | What the review shows | What is missing |
| --- | --- | --- |
| The edited area stays prominent and clear of the menu. | The camera accounts for the shift of the eye sockets as the player changes shape. The Elder no longer sits low in the Head view. | At 800 × 450 the head reads through the brow and cheek planes. The iris detail needs the larger view. |
| Eyes sit quietly under their lids as a head turns. | The dark rim stays with the iris. The glint moves with the light and disappears in shade. | Even with a softer gaze the head holds a single expression. |
| The materials have the variety required by the [art direction](../../art-direction/README.md#characters-clothing-and-equipment-222-224-228). | Warm, mottled cheeks carry less shine than the nose and lower lip. | The wrapped light approximates soft skin. Ears still lack transmitted light. |

The shared finish is an in-place improvement to the kit used by the game.
Keep the closer wardrobe optional. The still gaze and uniformly cropped
silhouettes are easiest to see when comparing four heads at once.

## One breath in the wardrobe

![A full breath sampled before and after the change](idle.jpg)

The first version asked the studio to draw the more expensive materials
20 times a second between edits. That added 3.86 ms per wardrobe frame
on average on this software renderer. Keep the four-second breath and the
live clock, and reuse each settled portrait a little longer. Turns, changes
and travel still redraw immediately. Inspect still holds the pose.

This sequence shows the starting point above the **combined** result
including the next patch's shirt. The earlier close-ups isolate the face
patch. The [editor turn at 7:00–7:10](https://www.youtube.com/watch?v=F3G9bl1U-TE&t=420s)
is a reference for a quiet, readable face in motion. It does not specify
a rate for breathing.

The review bundle's `faces/idle.sh` compares each of 258 rendered frames
over one 4.3 second breath at a fixed 60 Hz. In the 800 × 450 Torso view
the portrait changed 86 times before and 64 after, every third and
fourth step respectively. Both frozen controls changed zero times.
The traces show vertical shoulder motion at four times its native size.
Ticks mark changed buffers. The greatest step in the projected hands
rose from 0.525 to 0.699 pixels. The projection of the head moved at
most 0.185 pixels per update. A person should check the cadence at a
larger size and under variable frame rates.

## What was checked

The historical stature test pins the old waist fitter byte for byte. The
face chart is added with the eyes, after that fit, on the shared mesh.
The four starter fingerprints, including skin, mixed vertices and skeleton
rests, matched the baseline. The body test compares every writable blend
target directly with the kit, so combinations and slider values between
the endpoints retain their meaning. All six existing skins share the
same detail and the original albedos. There is no new saved field.

The head pivot alone misses a tall combination of body and face sliders.
The camera now tracks the mean position of the two eyes relative to that
pivot. An old-camera control fails with “live sliders cropped the crown”.
The same test passes after live changes and on a restored character.
An external projection check bounded 710,808 vertex and view pairs at
eight angles including the combinations of 29 sliders at three head scales.
The lowest conservative clearances were 24.38% for Head, 11.17% for Torso
and 7.22% for the whole figure, in units of the original viewport.
This checks framing at a fixed pose. It cannot certify anatomical quality
at every combination of extremes.

With Godot 4.8.stable.official.6b1d9928d, run from the project root.

```bash
godot --headless --editor --quit --path client
./tools/run-client-test.sh face_finish_test
./tools/run-client-test.sh eyes_test
./tools/run-client-test.sh skin_layer_test
./tools/run-client-test.sh skin_texture_mipmaps_test
./tools/run-client-test.sh wardrobe_portrait_test
./tools/run-client-test.sh wardrobe_view_test
(cd docs/evidence/issue-1985-faces && sha256sum --check SHA256SUMS)
```

The review bundle includes the capture scripts. Render the four presets
with WardrobePortrait in a 0.34 m high window on virtual Xorg, Compatibility
OpenGL, three llvmpipe threads, frozen at one second of the same idle.
The daylight rig uses the game environment. The torch probe removes the
sun, uses cave atmosphere, cool ambient energy 0.20 and one warm omni
light at the cave's 2.1 energy. The compact sheets use reduced copies
of these shots. The review bundle also includes native-size comparisons.

## Originality

The aim was to read a face as it turns. The irregular crop, offset brow
arches, flecks across the cheek and warm brown iris are independent choices.
The existing kit and the project's own arithmetic supply every input. See
[head provenance](../../../client/assets/characters/humanoid_kit/PROVENANCE-face.md).
No reference character, layout, texture, animation, lighting setup or
symbol was copied. The shared convention is an eye reflecting a light
beneath its upper lid.
