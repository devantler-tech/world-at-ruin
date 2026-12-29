# The first ten minutes in a small window

Pictures for [issue #2059](https://github.com/devantler-tech/world-at-ruin/issues/2059).
"Before" is `main` at `c358c82`. "After" has the eight fixes.

## The creator at 640 × 360

Before, the menu covered the wanderer. Only a hand showed at its edge. Now the
whole figure stands beside the menu, and the line at the top names the button
in one row.

| Before | After |
| --- | --- |
| ![The menu covers the wanderer](creator-640-before.png) | ![The wanderer stands beside the menu](creator-640-after.png) |

## The creator at 1280 × 720

The larger window keeps its framing. Head, hands and feet stay clear of the
menu.

| Before | After |
| --- | --- |
| ![The wanderer beside the menu](creator-1280-before.png) | ![The same framing after the change](creator-1280-after.png) |

## The walking controls at 640 × 360

Before, the controls ran off both sides and touched the shrine prompt. Now
they wrap onto two rows and the prompt moves up.

| Before | After |
| --- | --- |
| ![The controls are cut off on both sides](controls-640-before.png) | ![The controls wrap below the prompt](controls-640-after.png) |

## After waking, with a controller

Before, the controls still offered "B release mouse", which does nothing on a
controller. Now only buttons that work are shown.

| Before | After |
| --- | --- |
| ![The controls end with B release mouse](controller-1280-before.png) | ![The controls end with the dev log](controller-1280-after.png) |

## How the pictures were made

Godot 4.8 drew the real creator and HUD scenes on a virtual screen with the
Compatibility renderer. The plain background replaces the world, so the
pictures show layout and silhouette and not the final light. They are saved
straight from the viewport, without retouching. Their checksums are in
[`docs/first-party-captures.sha256`](../../first-party-captures.sha256).

## Against the reference

The reference is the hair and colour step of
[Guild Wars 2's creator](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg).
There the character fills the view, and text and choices stay clear of the
silhouette. Ours is now clear of the menu in every window we tested.

**What is still missing:** at 640 × 360 our wanderer is small, so small face
changes are hard to see. The dense grey text and the sharp edges still look
like a development screen.

**Originality:** the menu, colours, clothes and icons are our own. Only the
common idea of a panel beside the figure is shared.
