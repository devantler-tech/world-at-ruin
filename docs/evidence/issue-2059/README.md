# The first ten minutes

From the repository root run `tools/first-walk.sh`. You need Godot 4.8 stable,
Bash and either a display or Xvfb on Linux. Set `GODOT_BIN` to choose a binary.
With no DISPLAY the launcher starts its own Xvfb. Every run creates a private
directory under `first-walk/` or the second argument. Keep that directory out
of Git. It contains the disposable profile, including all four save paths.
The game gets no server address or update check.

The walk creates a Villager, selects goggles, changes Round face and Head,
wakes, walks out, visits an ash hound, finds the shrine and attunes it.
It tries Escape or Start, toggles controls, reads the log, opens the creator
again and cancels. It walks near the shrine for any remaining time and sends
the window close notification. A new Godot process opens the same profile.
There is no quit action in the game. The hound cannot fight, and settings
and death are absent. Those steps record the actual screen and the limitation.
No damage, respawn or private menu action is injected.

The driver feeds key, mouse, stick and button events to Godot through
`Input.parse_input_event`. It reads GUI focus, the player, landmarks and the
live save state to navigate or check results. It never warps the player.
The route assumes the shipped seed. It records a failure if it cannot reach
a target. A rendered run writes a JPEG at each step and `steps.jsonl` with
elapsed microseconds from engine start, camera or interaction notes, position,
save observations and the picture name. The second launch is in `reload/`
with its own clock. Output from the game is in `game.log` and `reload.log`.

## Variants

Choose one first argument. The default uses the Compatibility renderer at
1280×720 and English. Compatibility is the lighter renderer available here.
There is no graphics menu or Danish translation.

| Argument | Exercise |
| --- | --- |
| default | Keyboard and mouse |
| keyboard, pad | Keyboard alone or a virtual controller |
| compact, small, wide | 640×360, 800×450 or 2400×800 |
| plates, regional | Raised ground plates alone or with regional stone |
| da | Request the Danish locale and observe the fallback |
| short-keys | Danish locale, 800×450, plates, keyboard only |
| wide-pad | English, 2400×800, plates and regional stone, controller |
| wardrobe, wardrobe-pad | The wardrobe switch on builds that include #2057 |

For software rendering, `WAR_WALK_FAST=1 tools/first-walk.sh short-keys`
keeps the normal staged loading sequence, advances input at fixed 60 Hz
and draws just the requested checkpoints after loading. It omits the timed
walk at the end. `WAR_WALK_HEADLESS=1` runs without pictures. Neither mode
provides comparable rendered frame timings. Use a separate X display for
each simultaneous rendered walk so they cannot steal the pointer.

## Abrupt stops

Run `WAR_WALK_HEADLESS=1 tools/first-walk.sh recovery` on Linux with jq and
sha256sum. The headless check allows 900 seconds to reach each stop and
another 900 to restart. Omit the environment variable for pictures as well.
That mode allows an hour each for slow software drawing. Each of twenty
fresh profiles runs up to one checkpoint. A supervisor kills that Godot process
with SIGKILL and starts a second one. The script compares the files before
and after restart, the displayed Head value, the preview recipe at Wake,
the assembled character, discoveries, rewards, mastery, quests and return
point. An unconfirmed character must still open in the creator. See
`stops/results.jsonl` and the per-stop logs. `WAR_WALK_PART=1` and
`WAR_WALK_PART=2` split the same cases across two independent runs.

## Timing

Run `tools/first-walk.sh bench` three times on each revision with the same
engine, import cache, CPU allocation and host. Apply the driver alone to
the baseline checkout. This runs the full route headless at a 30 fps cap,
with the normal clock and no image readback. Read the `ten-minutes` record.
First step is the first horizontal displacement over 1 cm after forward input.
Longest frame is the largest interval between consecutive process frames,
including synchronous scene construction. Memory is the engine's tracked
static allocation in bytes. Use rendered walks separately to judge the frame.
