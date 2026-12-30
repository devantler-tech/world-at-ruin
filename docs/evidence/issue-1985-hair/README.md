# Four hairlines, issue #1985

[Before](heads-before.jpg) and [after](heads-after.jpg) show the Wanderer,
Villager, Elder and Brute in that order. Read across from the front in
quarter turns. The [64 pixel masks](outlines.jpg) show two people per row
in the same order, old above new. Under magnification
the ends would look hard. At icon size the sweep, curls, knot and ridge
should still be legible without colour.

[In the world](world.jpg) a simpler cut with fewer triangles takes over.
The rows show the four looks from six sides, the previous version above
and this one below, at the size of a person standing close by. The fine
fibres are too small to see there, so the shader draws broader locks and
curls instead. Each width fades out before it is finer than two pixels.

## Repeating the view

Godot 4.8, Compatibility, llvmpipe on Xorg. Load each starting JSON in
WardrobePortrait at 432 square with its own lights and no other equipment.
Hold the idle at one second. Centre the lens 90 mm below the mixed crown
at the head joint plus 8 mm in local Z, with a 360 mm field. Capture the
viewport after four draws at each angle. For masks, threshold the original
alpha at half opacity, invert and reduce each to 64 square. No retouching.
The test separately projects the compact world cuts and checks the spacing
of their profiles, shared materials, slider travel, reload and headwear.

## Reference and remaining gap

[Guild Wars 2 creation screen](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg)
shows how a strong outline distinguishes a character before fine details
resolve. Here the four profiles separate, but the knot still has a sharply
cut hairline and the fibres move as one with the head. The world cuts
preserve the masses with fewer locks, and end in a clean line at the neck. Keep the wardrobe opt-in
while these edges are visible.

## Originality

The cue is readability in profile. The off-centre part, uneven curl spacing,
bound silver coil and raked ridge are drawn from our kit measurements by
our own curves and a seeded fibre shader. The reference's botanical anatomy,
colours and interface were excluded. Only game meshes, saved skin names
and new code are inputs. Similarity risk is limited to common haircuts.
