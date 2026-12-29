# Head material sources

[The kit record](PROVENANCE.md#skins-skinspng) records the six CC0 MakeHuman
skins, their authors and sources. The head and sliders come from the same
[CC0 kit](PROVENANCE.md). The original textures and mesh files are unchanged.

- [FaceFinish](../../../scripts/face_finish.gd) reads the kit UVs and vertex
  heights. A second chart holds original brow strokes, stubble, lid and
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
