# Head material sources

[The kit record](PROVENANCE.md#skins-skinspng) records the six CC0 MakeHuman
skins, their authors and sources. The head and sliders come from the same
[CC0 kit](PROVENANCE.md). The original textures and mesh files are unchanged.

- [FaceFinish](../../../scripts/face_finish.gd) reads the kit UVs and vertex
  heights. A second chart holds original brow strokes, stubble, socket shading,
  lip edges and local colour. Seeded Godot FastNoiseLite modulates the
  pigment and height. Gradients provide the small normal deviations.
  The original chart carries the roughness and age masks.
- [Eyes](../../../scripts/eyes.gd) generates the two fitted spheres and the
  brown iris and sclera texture. Bent shading normals over the cornea
  and the lower roughness place a reflection of the real lights. Skin
  and eyes use the same material features to share the shader program.

These runtime additions are first-party code under the repository licence.
No generated image is loaded from disk and no new asset file is shipped.
The screenshots in the [review](../../../../docs/evidence/issue-1985-faces/README.md)
are outputs only.

For the local player at a distance, FaceFinish asks Godot's ImporterMesh to
simplify the same kit in its rest pose. Only an alternate list of indices
is retained, using existing vertices. A body with covered areas uses its
own cut surface as the input. This adds no outside geometry or textures.

Haircut builds tapered locks in the kit's head space. A fixed sequence
places each curl and wisp. Four measured anchors give each shape its fit.
The locks shader derives alternating fibres from the coordinate along each
curve. For the simple cut in the world it adds three widths of strands, or
rounded curls, from sine waves of our own. The shared eye surface carries both the original iris and the new
hair. No scans, textures, models or character designs were imported.

- [EyeMotion](../../../scripts/eye_motion.gd) times blinks and small changes
  of gaze from a body recipe and the idle clock. The [shared eye shader](../../../shaders/locks.gdshader)
  uses the sphere normals and a second chart of depth and side to raise
  the moving lid and shift the iris. The six lid
  colours are sRGB averages of an eight-pixel square on the kit skins,
  rounded to three decimal places. For each original PNG, run
  `convert "$png" -crop 8x8+844+492 +repage -resize 1x1 -format "%[pixel:p{0,0}]" info:`.

FaceFinish repeats the existing chart in a two by two sheet. Curves adjust
the brow hairs and lip creases in kit texels. The same seeded pores break
up a taper below the Brute's cheeks. Each skin selects a tile and a resting
lid height. No new source art, motion capture or recipe fields are involved.

The same shader fits the front of the sphere to the kit opening with
different offsets at the nose and temple. `Eyes.lashes()` draws 32 tapered
bundles into one 256 × 64 single-channel mask when creating the shared eye
material. A local generator seeded with 1985 controls length, width and
sweep. The moving upper lid supplies the root position. There is no new
source texture. The [comparison frames](../../../../docs/evidence/issue-1985-lashes/README.md)
come from the game.
