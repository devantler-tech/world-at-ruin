# Start picture

- **What:** `start.png` is the picture the window shows while the game loads (#1997).
- **Origin:** first-party. It is the game's own icon, `client/icon.svg`, drawn three times larger in the
  middle of a 1600×900 picture filled with the icon's own background colour `#120f0d`. The icon's
  rounded corners are left out so that no frame shows. No other artwork, font or tool output is in it.
- **Made:** 2026-12-25 with Godot's own SVG reader. To make it again after the icon changes, load the
  icon without `rx="16"` with `Image.load_svg_from_string(svg, 3.0)` and centre it on that colour.

## Tracked repository outputs

`tools/provenance-guard.sh` checks these checksums. `start.png.import` is Godot's import setting for the
picture and holds no art.
Its checksum changed with the move from Godot 4.7.2 to 4.8 (#1623): the new importer writes three more
settings into it, all at their default values. The picture did not change.

```text
df3791c856df338809b97af54c55c84133a4c168515e0903c53c17e6f8753e5c  start.png
220ed8eaa0941405e6a51e8d013b6dacbff540f79bfb0bdb9798a43a35dede79  start.png.import
```
