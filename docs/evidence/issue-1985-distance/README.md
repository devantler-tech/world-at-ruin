# The traveller at walking distance

Part of #1985, after the [faces](../issue-1985-faces/README.md) and
[cloth](../issue-1985-cloth/README.md). The wardrobe remains optional.

## Controlled comparison

![Standing and sprint poses with full and automatic detail side by side](distance.jpg)

Left half at full detail, right half with distance selection. Read each
half from front to side, back and other side. The first six rows stand
still. The next six hold one running pose. In each group the rows are
Wanderer, Villager, Elder, Brute, then Wanderer at the slim and heavy
ends of the build slider. The images show the actual posed player in a
test scene, cropped at native resolution. They test the silhouette and
the light on the skin. They do not measure motion quality.

Godot 4.8 Compatibility, llvmpipe, 800 × 450, a 70 degree camera aimed
at 0.88 m from 4.8 m away. The same warm light, same animation phase and
same clothing stay in place for each pair. The control forces the original
triangle list by setting the body mesh's lod_bias to 128. The second view
uses the player's normal setting of 1. The studio stays on the full mesh.

- All 48 distant pairs used fewer triangles. The front standing Wanderer
  went from 31,222 to 11,538 primitives including the outfit.
- The six front views at 1.2 m matched the full-detail controls pixel for
  pixel before JPEG encoding. At 2.85 m, 46 of 48 matched. The standing
  Villager and Elder facing away already used the lighter surface. Godot
  chooses detail based on the projected mesh, including its bounds.
- Check the cheek outline, fingers and back of the trousers. A few skin
  highlights shift at the pixel scale. The patches on the Brute's calves
  and small breaks in the shirt are visible on both sides. A continuous
  camera turn on hardware still needs a human check for a visible step.

## Resources and review

The creator prepares the pictures in Saved Outfit on first expansion.
The wardrobe and this list reuse the same picture. Live wearers share
skin materials. The last wearer can release an unused skin texture when
the other portraits close. The option names, rig, base triangles, slider
targets and saved data stay the same.

Run the repository's client tests for face_finish_test, skin_layer_test
and wardrobe_view_test. In the preview, enter Wardrobe and return to Saved
Outfit. Open the list twice. Check the pictures against the selections.
Enter the world, turn around and bring the camera close to the head.

The [reference assessment](../issue-1985-wardrobe/README.md#against-the-reference)
of the [Sylvari editor](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg)
asks for a readable subject beside the choices. Preserving full detail
in that view keeps the eyes and stitching readable. It leaves the fixed
gaze, smooth hair silhouette and thin collar visible too.

## Originality

Our goal is legibility at two distances. The broken hairline, the
patched knee and the worn boot toes come from this project's code.
Godot simplifies our existing kit. No other game's design, model,
pixels or animation entered the work. Similarity risk is limited to
common presentation conventions. These pictures are first-party
captures. Their digests are in [SHA256SUMS](SHA256SUMS).
