# The eye corners and the moving lash, issue #1985

Open the [front views](front.jpg) and [both sides](sides.jpg) at 100%.
Each pair shows the same blink before and after the change. Read left
to right for open, halfway down and shut. The upper row starts from
[the single lid fix](../issue-1985-eyelids/README.md). The side sheet
shows the nearer eye at each angle.

- From the front, follow the little spikes where the upper lid meets
  the iris. The roots move with the edge all the way down. There is
  still only one dark line with the eye shut.
- At −78° the blue rim light used to show a notch between the eye and
  the skin next to the nose. Look for its mirror at +78° in warm light.
  The eye now fills the opening. The surface tapers back into the socket
  above the cheek. The 47° views show the transition at both ends.
- The four starting looks keep their different resting lid heights.
  Halfway means half of the travel from that person's resting position.

## Capture and test

Use Godot 4.8 stable, Compatibility, Xorg, Mesa llvmpipe and
`WAR_WARDROBE=1`. The real WardrobePortrait fills a 544 × 300 window.
Hold the idle clock at one second. Aim at the head joint plus the
portrait's face shift and (0, 38, 119) mm. Set a 90 mm vertical field.
At each angle, start the eye clock at 2.122 s for the Wanderer, 2.504 s
for the Villager, 2.452 s for the Elder or 1.135 s for the Brute.
Add 0, 36 and 90 ms. These are selected frames, spaced for comparison.

The front crops are 320 × 88 at (108, 111). The side crops are 104 × 72
at y = 123 and x = 99, 74, 362 and 338 from left to right. Add 26 to y
for the Elder on both sheets. The game pixels are unscaled. Captions
sit in the margins. No retouching.

Run `./tools/run-client-test.sh eyelash_test` to check the shared material
and the roots and taper of the generated hairs. With a display, also run
the following from the repository root.

```bash
godot --path client --resolution 512x384 --fixed-fps 60 \
  --rendering-method gl_compatibility --audio-driver Dummy \
  --disable-vsync res://tests/eyelash_test.tscn
```

The display test isolates the fibres by removing them from a private
copy of the material. Changing the iris to white then locates the
opening independently. The hairs must touch its upper edge within
two pixels, descend through the blink and leave no iris showing at
full closure. Moving the fibres down half their texture fails the check.
The test also compares a black and a white iris in both 78° views.
The cheek and nose hide too much of a recessed eye. At this fixed
scale at least 512 pixels of each opening must respond to the change.
Restoring only the old eye depth fails that check.

## Reference and remaining gap

[The Elden Ring editor at 7:00–7:10](https://www.youtube.com/watch?v=F3G9bl1U-TE&t=420s)
is the project's [eye reference](../issue-2024-eyes/README.md).
The target is a continuous lid margin that follows the eye in motion.
The lashes now stay attached as the opening narrows. At high magnification
the lower lid still looks a little flat during the half-blink. The hairs
lie on the eye surface and have no separate silhouette in profile.

## Originality

We fitted different depths at the nose and temple to the existing kit,
swept uneven clusters of short hairs outwards and tapered the shadow
at both ends of the moving seam. The [source record](../../../client/assets/characters/humanoid_kit/PROVENANCE-face.md)
covers the kit and the generated mask. No reference frame, face design,
shader, motion data or external artwork was used as input. The shared
features are ordinary anatomy and the close camera used to inspect it.
