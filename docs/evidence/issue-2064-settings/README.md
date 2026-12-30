# The settings trial

Part of [#2064](https://github.com/devantler-tech/world-at-ruin/issues/2064).
These frames show the original trial. Settings now opens with F10 or Start
or a click on Settings. In the world, Escape and right click work too.

## The page at 800 × 450

| What | Frame |
| --- | --- |
| Controls: camera speed, inverted look and every key and button | ![Controls](controls.jpg) |
| A key that is already in use | ![Conflict](conflict.jpg) |
| Picture: window, quality, frame limit and field of view | ![Picture](picture.jpg) |
| Reading at the largest text size, with stronger contrast and less motion | ![Reading](reading.jpg) |
| Save and quit asks first | ![Quit](quit.jpg) |
| The standard choices | ![Standard](standard.jpg) |

The frames come from Godot 4.8 with software rendering. They show layout, not speed.

## Larger text in the character screens

![The character screen and the wardrobe with standard and with larger text](larger-text.jpg)

This is the character trial (`WAR_WARDROBE=1`) at 800 × 450. In the wardrobe all
twelve regions, the worn mark and the buttons stay on the screen at the largest
size: the heading is large already, so it keeps its size and the rows close up.
On the first screen the last sections scroll, and Wake always stays in view.

These four frames come from Godot 4.7 on a Mac.

## The camera with less motion

The same 170 recorded controller steps, once with the standard choices and once
with **Less motion**. Read each row from left to right.

![The camera with standard and with less motion](camera.jpg)

| While moving | Standard | Less motion |
| --- | --- | --- |
| Field of view when sprinting | Widens from 70° to about 78° | Stays at 70° |
| Camera over a short rise | Moves 7.0 cm | Moves 2.8 cm |

The land's name is still on the screen because the walk starts at once. In the
last row the hills and the people stand closer on the right: that is the view
that does not widen.

The moving reference is the [Kingmakers announcement trailer, 1:06 to
1:10](https://www.youtube.com/watch?v=OvezgDni8z4&t=66s): the camera follows
the whole running body. Our land banner can cover the torso, so these frames show
the camera and not the stride. The game has no separate camera shake. The steps
are recorded, so nothing here says how comfortable the view is for a person.

## What each picture quality costs

The same view of the cave at 800 × 450, in three rounds with a new process for
each level. The time is the middle of the three rounds.

| Level | Frame time (ms) | Render memory (bytes) | What it does |
| --- | --- | --- | --- |
| Low | 729.5 | 13,954,315 | Half of each dimension, no edge smoothing |
| Balanced | 995.2 | 18,087,115 | 75% of each dimension, 2× edge smoothing |
| Full | 1,595.3 | 24,754,315 | As before, 4× edge smoothing |

Low softens edges and distant lettering most. Menus stay sharp at every level.
Software rendering on a shared computer gives these times, so only the
comparison counts. Repeat it with `tools/measure-picture.sh OUTPUT`.

### On a real graphics card

The open world in Bonepale on an Apple M2 Pro (Godot 4.7, Metal). Each time covers a whole
frame, including reading the picture back, so it ends only when the card is done. The number
is the middle of three rounds of 80 frames, in changing order. No round was more than 0.3 ms
from its middle.

| Window | Low | Balanced | Full |
| --- | --- | --- | --- |
| 960 × 540 | 6.3 ms | 6.7 ms | 7.6 ms |
| 1280 × 720 | 7.0 ms | 7.7 ms | 9.4 ms |
| 1843 × 1018 | 8.4 ms | 10.4 ms | 13.4 ms |
| Memory on the card, largest window | 824 MB | 894 MB | 1,031 MB |

| Other choice | What it costs or saves |
| --- | --- |
| Field of view, 60° / 70° / 90° | 13.2 / 13.3 / 14.5 ms at Full in the largest window |
| Frame limit, 30 fps | The processor works 32% of the time instead of 47%, at 56 frames a second |
| Full screen | Costs what a window with the same number of pixels costs. It was not switched on here |

The limits of 60 and 120 fps save nothing on this screen, because it stops at 56 by itself.
AMD, Intel and NVIDIA cards were not measured.

## Two ten-minute walks

`tools/first-walk.sh settings-small` uses the keyboard at 800 × 450 and moves
Interact to K. `tools/first-walk.sh settings-wide` uses a virtual controller at
2400 × 800 and moves it to LB. Both change text size, contrast, motion, picture,
sound and camera, attune the shrine with the new binding, save and quit, and find
every choice again after a restart. The character and the shrine are unchanged.

A missing, damaged, read-only or newer settings file starts the game with the
standard choices and one message. The character and world files kept their
checksums in all four cases.

## Reference and remaining gaps

The reference is the
[Guild Wars 2 hair and colour screen](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg),
through the notes in the [wardrobe comparison](../issue-1985-wardrobe/README.md#against-the-reference).

| Check | Reference | This page |
| --- | --- | --- |
| Focus | The chosen picture has an outline, and the subject is clear of the panel | The section, the focused value and the heading share one amber |
| Material | Painted backdrop, brushed edges, distinctive lettering | A warm rim with fine scratches; the corners and faces still look flat |
| At a glance | Pictures tell the choices apart | Names and arrows are readable, but the sections have no symbols |
| Small size | The figure and the panel are separate regions | The bright Back button draws the eye before the current choice |

The trial stayed off by default while those gaps were open.

## After the forged plates

The page now uses the character screen’s iron plates and carved title. These
pictures are 800 × 450 windows, drawn by the game.

![Controls, Picture, Sound and Reading with their signs](forged-sections.jpg)

![The largest text and the key picker, before and after](forged-large.jpg)

| Check | Before | Now |
| --- | --- | --- |
| Focus | Section, value and heading shared one amber | A notch marks the section. Only the focused control has the bright rim, with a diamond beside its name |
| Material | Flat corners and faces | Worn iron plates with brass edges, the same as in the character screen |
| At a glance | No symbols | Arrows, a mountain, a bell and a book |
| Small size | Back was the brightest thing on the page | Back is an ordinary plate until it is reached |

Still open: Sound has one control and much empty space, and shows the volume as
a number without a level.

## Originality

The sun, the cut corners and the scratches are drawn by code in the colours the
game already has. Tabs, rows and a question before quitting are ordinary
conventions. No outside picture, font, sound or layout is part of the game.
