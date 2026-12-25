# Every garment in the character creator

Frames from the running game at 1600×900, taken with `client/tools/frame_capture.tscn`
and `WAR_SCENARIO=first_run`. No launch setting is used. For the reshape frame, the creator
was opened in that mode by a temporary local edit that is not part of the change. The state before is
[the first screen with three outfit rows](../issue-227-garment-pictures/first-screen.jpg).

| Frame | What it shows |
|---|---|
| ![First screen](first-screen.jpg) | The first screen a new player sees, with one row for each body part and layer. |
| ![Goggles](goggles.jpg) | Goggles chosen. |
| ![Helm and gloves](helm-and-gloves.jpg) | Helm and gloves chosen. The helm hides the goggles, which stay saved, and their row says so. |
| ![Reshape](reshape.jpg) | The same rows when changing a character you already have. |

**Still missing:** the materials on the helm, goggles and gloves are flat, and fingernails
show through the gloves up close (#1983). There are only one or two pieces for each body part,
and the menus are plain lists instead of a wardrobe.
