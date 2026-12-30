# A wardrobe beside the wanderer

Part of #1985. The wardrobe is an opt-in preview: launch with `WAR_WARDROBE=1`.
Ordinary launches keep the creator as it was.

Open **Wardrobe** on the first morning or when reshaping a character.
Use Up and Down to move between body parts, Right to reach their pictures and Enter
to try a piece. A second press removes it. Escape goes back to the body controls.
The same buttons take mouse clicks and D-pad input with A to choose and B to go back.

## The same outfit at both sizes

Both captures show **Torso** with the saved Ragged shirt worn and the
Cinder jack and Kiln mantle available to try. At the smallest size, all
twelve groups, three choices and the full action row fit beside the figure.

### 800 × 450

![Compact wardrobe with all three torso pieces beside the character](torso-800x450.jpg)

### 1920 × 1080

![Full-size wardrobe with the same torso selection and character](torso-1920x1080.jpg)

The wardrobe borrows the creator's garment pictures. A larger card can redraw
the same model at double resolution. **Inspect** frames the worn mesh in its
actual pose so even a ring can be examined. The portrait stands in its own lit
space because the cave backdrop can block a camera as it turns around a player.

**Saved** marks gear stored in the character recipe. **Session** marks new gear
that covers a saved layer and lasts until the player quits. This keeps the
[rollback reader](../../design/save-data.md) able to read every save.
Cancel restores the look from before reshaping. The existing Saved Outfit menu
remains available for editing the underlying layers.

## Against the reference

The [UI art direction](../../art-direction/README.md#ui-and-ux-227) names Guild
Wars 2 character creation. The 1920 × 1080 capture was compared with
[this frame of its hair and colour step](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg)
from the public [character creation guide](https://wiki.guildwars2.com/wiki/Character_creation).
The frame is linked, not stored here.

| What the frame does | The wardrobe |
| --- | --- |
| The person stands free of every panel | The same: nothing covers the figure |
| Pictures show each choice, and an outline marks the current one | The same, and each piece also has a name, its kind and the word Worn |
| The person fills half the screen, close to the part being changed | The whole figure is small. **Inspect** moves close, but only when asked |
| Painted backdrop, brushed panel edges and lettering of its own | Flat slate, straight lines and plain lettering |
| Colours are chosen below the pictures | There is no dye step yet |

The layout reads as clearly as the frame. Its look does not reach it: the frame
and the lettering are the largest gap, then how close the view stands.

## Originality

The target taken from the reference is a clear order of choices with an
unobstructed view of the person being dressed.
The amber focus outline stays
separate from the diamond and word telling you what is worn. The warm, grainy
slate behind the garments contrasts with the cool light around the figure.
Graduations on a bronze ring frame the space where the wanderer turns.

The [frame metrics](../../../client/tools/frame_metrics.gd) for the two
JPEGs measure the entire frame, including the background. At 800 × 450
the luminance range is 67.1% and the hue span is 185.2°. At 1920 × 1080
they are 65.1% and 184.2°.

All rendering uses the project's own models, Godot controls, drawing commands
and shader arithmetic. No external images, layouts, characters, fonts, textures
or symbols were imported or traced. Remaining resemblance is the familiar
convention of a list beside a rotatable figure.

The group names, selection states and single action row fit at 800 × 450.
The view is ready for opt-in comparison, so it stays behind `WAR_WARDROBE=1`. The gap to a fully illustrated creator
is most visible in the simple lettering and the oldest, smoother equipment
icons. A later compatible reader is needed for the Session choices to persist.

The [later creator comparison](../issue-1985-creator/README.md) shows the
worked-metal panels and wedge-cut title. For the current checkout, the native
source capture pairs the normal Torso screen with a frame in which the title
is transparent at 800 × 450 and 1920 × 1080. The capture checks for a difference
inside the title bounds. The two pairs let a reviewer judge the lettering and
the panel at both sizes without treating movement in the portrait as evidence.

## Reproduce

Run from the repository root using Godot `4.8.stable.official.6b1d9928d`.
The last Godot command requires a display. These views used virtual Xorg,
Mesa llvmpipe and OpenGL Compatibility.

```bash
godot --headless --editor --quit --path client
./tools/run-client-test.sh wardrobe_view_test
shots=$(mktemp -d)
WAR_WARDROBE_SHOT_DIR="$shots" godot --path client \
  --rendering-method gl_compatibility --resolution 800x450 --disable-vsync \
  --fixed-fps 60 --audio-driver Dummy res://tests/wardrobe_view_test.tscn
```

The test drives the actual creator and player with input events. It uses
`SaveIsolation` for the save and reload check. The keyboard route visits each
group and every card, equips and removes a piece, reaches Apply and returns to
the creator at each size. The controller and mouse route checks layering,
inspection, turning and cancel. Wake, reopen and cancel also check the session
look on the player and the saved clothing on disk. Controller events are synthetic.

Keep the intermediate PNGs outside the repository. The two retained views
use their native dimensions. These commands encode the matching frames in
the temporary directory using ImageMagick 7.1.1-43. Other renderers or
encoders can produce different bytes.

```bash
for size in 800x450 1920x1080; do
  quality=80
  if [ "$size" = 800x450 ]; then quality=85; fi
  convert "$shots/torso-$size.png" -strip -sampling-factor 4:4:4 \
    -interlace Plane -quality "$quality" "$shots/torso-$size.jpg"
done
(cd docs/evidence/issue-1985-wardrobe && sha256sum --check SHA256SUMS)
```
