# World at Ruin

**An open-world role-playing game built almost entirely by AI agents.** Watch it grow, or explore an
early version yourself.

![The ruin field at dusk: dunes, broken stones and a distant shrine under a low sun](docs/media/ruin-field.jpg)

A mystical disaster has laid the world to waste, and it is only now coming back to life. You wake in a
cave with ragged clothes and bare hands, and climb out into a land of ash, ruins and strange
creatures. The style we are building towards mixes medieval and futuristic: iron swords beside laser
blades.

![Torchlight on the layered rock of the starter cave](docs/media/starter-cave.jpg)

*Both pictures come from the running game, December 2026. Code generates the rock, the land and the
creatures.*

## What you can do today

| You can | Still in development |
|---|---|
| Shape your character's body, face, skin and equipment | Combat |
| Explore the starter cave, the ruins and a small settlement | Playing online with others |
| See ash hounds at the wild edges of the land | Quests, rewards and lasting progress |
| Read what changed in each version, inside the game | Finished Windows and Linux versions |

The goal is a full online role-playing game (MMORPG). It gets there issue by issue, on the public
[roadmap](https://github.com/devantler-tech/world-at-ruin/issues?q=label%3Aroadmap).

## Play it

| Your computer | How to get the game |
|---|---|
| macOS 13 or newer on Apple Silicon, macOS 12 or newer on Intel | [Homebrew](#macos) |
| Windows, 64-bit Intel or AMD | [Early version](#windows-and-linux-early-versions) |
| Linux, 64-bit Intel or AMD | [Early version](#windows-and-linux-early-versions) |
| Anything else, or you want to change the game | [Run it from source](#run-it-from-source) |

### macOS

**Homebrew** installs the published macOS build and supplies upgrades. Before installing, decide
whether you trust this publisher: the build is ad-hoc signed, not notarized. The cask checks the
pinned release checksum and then removes macOS quarantine for those bytes. A matching checksum
confirms the downloaded release, but does not replace notarization or your trust decision.

The `brew trust` command below records trust for **this one cask** if Homebrew requires it; it does
not trust every package in the tap. If you prefer not to grant that trust, use the source path below.

```sh
brew tap devantler-tech/tap
brew trust --cask devantler-tech/tap/world-at-ruin
brew install --cask world-at-ruin
```

From then on `brew upgrade --cask world-at-ruin` installs available cask updates.

Manual downloads of the macOS build are not currently supported. The build is ad-hoc signed rather
than notarized, so macOS will quarantine it; do not clear that quarantine yourself on an unverified
download. Use the Homebrew cask above: it verifies the pinned release checksum, then removes
quarantine for those verified bytes. Or run the game from source below.

### Windows and Linux: early versions

Every new release has these two files on the
[releases page](https://github.com/devantler-tech/world-at-ruin/releases/latest):

- **Windows:** download the file ending in `Windows-x86_64.zip`, extract it and open `WorldAtRuin.exe`.
- **Linux:** download the file ending in `Linux-x86_64.tar.gz`, extract it and run `./WorldAtRuin.x86_64`.

**They are early versions.** Each one is started automatically, without a screen, before it is released.
How they look and run on real machines is not proven yet, so please
[tell us what you see](https://github.com/devantler-tech/world-at-ruin/issues/new/choose).

The Windows build is not signed, so Windows may warn that it does not know the publisher. Continue only
if you trust this project; otherwise run the game from source. To update, download the newest release
again. Your character is saved outside the game folder and stays.

### Run it from source

Install [Godot **4.8**](https://godotengine.org/download/archive/)
(the version used by CI), and make its executable available as `godot`. Check `godot --version`
before continuing; a package manager may supply a different version. On macOS you can use
`/Applications/Godot.app/Contents/MacOS/Godot` in place of `godot`.

The bare `godot --path client` launch uses your regular character saves. For development or a
disposable trial, follow the [isolated save setup in CONTRIBUTING.md](CONTRIBUTING.md#run-the-client-with-disposable-saves)
before launching, so a test cannot change your regular character.

Run these commands in a terminal. Importing the project first creates the local asset cache:

```sh
git clone https://github.com/devantler-tech/world-at-ruin.git
cd world-at-ruin
godot --headless --editor --quit --path client
godot --path client
```

The game opens the starter cave and saves your character locally between launches.

To build your own `.app` instead, export with the `macOS` preset in `client/export_presets.cfg`
(needs the 4.8 export templates installed in the Godot editor).

**Controls:** `WASD` move · `Shift` sprint · `Space` jump · `E` interact · mouse look ·
`C` reshape character · `L`/`F1` dev log.

Open Settings with `F10` or Start. In the world, Escape and right click also
open Settings. Choose Back to return or Save and quit to leave the game.

**Watch the world grow:** press `L` in-game. Every player-visible change is a dev-log entry,
newest first — replaying after each build shows exactly what the agents grew.

The [look-and-feel preview page](docs/previews/README.md) lists the available launch settings,
comparison frames and the decisions still open.

**Private server trial:** the owner can watch the developing server through the
[verified localhost tunnel](docs/zone-tunnel.md). Shared play is still in development.

## What this is (and isn't)

- **Everything is text-authored** — scenes, world generation, materials, and characters are code,
  built headlessly in CI. If an agent can't author it in a diff, it doesn't get built.
- **No resets, no silent loss** — the design forbids wipes, seasons, and stat squishes. An early
  character keeps playing as the world evolves: the game can be migrated, but only without breaking
  your character, or through a deprecation that tells you first what is changing or going away.
  Unfinished features are opt-in. The CI guards for this exist before the first player does.
- **Source-available, not open source** — see [LICENSE.md](LICENSE.md). Reading, personal evaluation
  and forks to prepare contributions are permitted within its terms; general redistribution is not.
  Playing a distributed build is governed by the
  [EULA](EULA.md), and contributing requires signing the [CLA](CLA.md) (copyright assignment) —
  the CLA check on your first pull request explains how to sign.

The full settled design — engine choice, art pipeline, server architecture, economy laws, and
combat design — lives in [AGENTS.md](AGENTS.md).

To propose a change, start with [CONTRIBUTING.md](CONTRIBUTING.md): it covers the licence and CLA,
safe local setup, focused checks, and the path from an issue to a reviewed pull request.

World at Ruin is made by [Devantler Tech](https://devantler.tech/), a small software business in Denmark.
We also build [web apps](https://devantler.tech/web-apps/) and
[integrations](https://devantler.tech/integrations/) for others at a fixed price.
