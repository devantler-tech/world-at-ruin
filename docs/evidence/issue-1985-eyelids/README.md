# A single moving eyelid edge, issue #1985

[Paired blink sequences](eyelids.jpg) show the same character at the
same clock readings before and after the fix. Read each pair left to
right. In the four front views the third column shows full closure.
Before, a dark arch stayed in place above the moving lash. A second
crease also travelled across the lid. Now the stationary face carries
a broad shadow and the eye shader draws one soft edge on the upper
lid. Look at the Villager and the angled view in particular.

## Repeating the comparison

Use Godot 4.8 stable, Compatibility, Xorg and llvmpipe with
`WAR_WARDROBE=1`. The real WardrobePortrait fills a 512 × 384 window.
Hold the idle clock at one second and use a 145 mm vertical field.
Use [the blink study](../issue-1985-blink/README.md) with the resting
expressions installed on both sides.

- Start the Wanderer, Villager, Elder and Brute at 2.122, 2.504,
  2.452 and 1.135 seconds. Add 0, 36, 90 and 201 ms.
- The last pair shows the Wanderer from 32 degrees. Start at 6.942
  seconds and add 0, 92, 273 and 509 ms. The second and fourth frames
  show the two closures.
- Each frame is a 248 × 96 crop at (130, 142). Use (130, 163) for
  the Elder and (186, 142) for the double blink. No scaling or
  retouching. The spacing of columns does not represent playback time.

Run `./tools/run-client-test.sh eyelid_edge_test` to check the pigment
and relief of both sockets on all four tiles. Restoring the previous
face chart fails that check. The headless test cannot see the shader.
In the raw rendered closures, compare the local contrast of the old
upper line with the moving lash. Average nine pixels across the centre
of each eye and compare each minimum with the darker of the rows four
pixels above and below. Across ten eyes the upper line fell from 37.4
to 12.1 grayscale levels out of 255. The lash went from 53.5 to 59.2.
These measurements only cover the centre of each eye. Check the corners
and the half-blink visually as well.

## Reference and remaining gap

[The Elden Ring editor at 7:00–7:10](https://www.youtube.com/watch?v=F3G9bl1U-TE&t=420s)
is the project's [eye reference](../issue-2024-eyes/README.md).
The moving edge should be easy to follow without a second outline.
The four faces now have a single dominant lash. Under magnification
the corners still look a little recessed and catch small highlights.
The surrounding skin stays still during the blink.

## Originality

The curves and gradients use the game's existing eye coordinates and
[kit skin colours](../../../client/assets/characters/humanoid_kit/PROVENANCE-face.md).
The shared anatomical cue is a dark lash against softer skin. No
reference frame, motion data, shader or external art was imported.
