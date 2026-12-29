# Mended at the seam

Part of #1985. The left frame in each pair shows the creator on
`d2edac29d31bfe3c0750edfa5d88c967790c6af5` with the previous UI patch.
The right frame includes [the head changes](../issue-1985-faces/README.md)
and this material pass. Both builds use `WAR_WARDROBE=1`.

![Worn garments in four rows with the original on the left of each pair](garments.jpg)

## The older pieces

Each entry links to its row in the picture above. Full-size pairs in
both lighting setups accompany the review. The right-hand image includes
every change, so the face and the shirt behind the gear also change.

| Worn piece | Where to look | What fell short | What changed |
| --- | --- | --- | --- |
| [Ragged shirt](garments.jpg) | Row 1, left | Coarse noise, raw neckline and trousers breaking through at the waist | Sewn binding, a repaired split, tension folds and a turned-out hem. Light wraps around the cloth under the arm. |
| [Wool trousers](garments.jpg) | Row 1, right | Same repeat at ankle and knee | Leg seams, folds at the knee and cuff, a frayed patch and heavier yarn. |
| [Cloth shoes](garments.jpg) | Row 2, left | Strap and toe merged | Bound opening, stitched reinforcement and paired folds at the toe. |
| [Worn boots](garments.jpg) | Row 2, right | A collapsed texture chart left the shaft almost blank | Rest-pose leather coordinates around the calf, scuffed toes, stitched cuffs, welts and ankle creases. |
| [Ruin drake helm](garments.jpg) | Row 3, left | Little separation on the dark side of the scales | Dull cuts and rolled, polished edges catch the cool rim light. |
| [Relic goggles](garments.jpg) | Row 3, right | Dark glass read as a single flat band | An inset seal separates the brass from a curved lens reflection. |
| [Ashen bindings](garments.jpg) | Row 4, left | Flat forearm behind the stitches | Raised panel edges, wrist creases and rougher recesses between the rivets. |
| [Ragged base wrap](garments.jpg) | Row 4, right | Already has an independent drape, bound edge and woven finish | Held unchanged as a control. |

The old shirt, trousers, shoes and boots shared one small surface pattern.
Each now uses its own cut. A first pass lifted the entire shirt to clear
the waist. The 1080p view showed daylight behind the collar. Only the
bottom band now sits 7 mm out, with the original weights and morphs.
The raised strip skins only its 144 used vertices. Its 29 morphs
follow the same shirt anchors. The four pieces share a lighting program
and use two-channel normals. The source maps take 3,424,128 bytes
including mipmaps before the renderer uploads them.
The shoulder stays seated. The finish is shared between worn copies
and wardrobe pictures. No names, rules, stats or saves change.

Four large item pictures were keeping all 29 body shapes alive
after the studio had finished with them. The helm, goggles, gloves
and boots now use just the resting vertices, triangles, texture
coordinates and material for the picture. A live wearer still has
every body shape. The last wearer can release the full boot mesh.
The trousers already have their own cropped pair. The leather
stays available so changing outfits never has to paint it again.

The external probe compares the original picture path with the
lighter one at 112 and 224 pixels. The rest coordinates and triangles
match. The pixels differ slightly between static and skinned drawing.
The largest normalized RMS difference was 0.0156 on the small goggles.
The larger comparison shows both lenses, the rim and the seal.

The newer comparisons are Cinder jack, Fen breeches, Rime greaves and Bell
bracers. Their projecting plates and turned edges still carry farther in
silhouette. Up close, the seams and repairs now identify the four starter
materials, even without the item label. The old neckline still suggests
thickness through shading and the original shoe toe remains angular.

## Relief in low light

For the isolated material test the wardrobe's warm key, cold rim and
ambient energies are 1.62, 2.2, 0.65, then 0.235, 0.62, 0.11. The
lights are identical before and after. The test removes the background
and wearer. It excludes pixels within four samples of an edge along
the measured axes. Mean linear luminance measures overall light.
Contrast is mean absolute deviation of sRGB luma from the average
four pixels up, down, left and right on a scale of 0 to 255.
Noise alone can also increase this value. Look at the worn edges.

| Item | Bright MAD before → after | Dim MAD before → after | Mean linear luminance, bright | Mean linear luminance, dim |
| --- | ---: | ---: | ---: | ---: |
| Shirt | 3.634 → 4.037 | 1.766 → 2.006 | .154593 → .124378 | .023712 → .020982 |
| Trousers | 4.743 → 5.367 | 2.507 → 2.746 | .058916 → .050473 | .009952 → .009405 |
| Shoes | 3.823 → 4.333 | 1.867 → 2.219 | .027771 → .020805 | .004201 → .003672 |
| Boots | 2.348 → 4.145 | 1.132 → 2.023 | .029256 → .025757 | .004731 → .004571 |
| Helm | 7.947 → 11.717 | 3.926 → 5.998 | .035278 → .031238 | .008514 → .007685 |
| Goggles | 10.083 → 11.548 | 4.763 → 4.947 | .035399 → .033587 | .009764 → .008751 |
| Bindings | 4.427 → 5.264 | 2.055 → 2.508 | .022852 → .019214 | .004189 → .003570 |

Dropping the shader's normal perturbation in a temporary build cut the
bright contrast to 6.726 for the helm, 8.138 for the goggles and 3.314
for the bindings. Replacing the closest seam with the farthest in the
generator broke the neckline check. The unmodified version passed.

## Reference and remaining gaps

The [earlier assessment](../issue-1985-creator/README.md#reference-and-remaining-gaps)
describes the [Guild Wars 2 Sylvari hair and colour screen](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg).
This comparison uses those recorded observations and
[the project's material targets](../../art-direction/README.md#characters-clothing-and-equipment-222-224-228).
No external media was stored or imported.

| Target | On this build | Remaining gap |
| --- | --- | --- |
| The edited area stays clear beside the pictures | At 800 × 450 and 1920 × 1080 the character has a dedicated space. The head follows changes to the body. | The text and pictures occupy more space than the standing figure at the smallest size. |
| Readable surfaces at selection distance | The collar, patch, leather grain and metal scale edges read separately in the large wardrobe. | The smallest pictures lose stitch spacing and the second glint in the goggles. |
| Differentiate the starting looks by silhouette and finish | Brow, cheek colour and the neckline survive the small view. The closer view shows the different skin finishes and body shapes. | The common short crop, fixed gaze and fitted shirt still repeat. There is no garment dye step. |

Keep the wardrobe opt-in. The material work improves the existing
clothing in the ordinary world. It does not settle the close-up quality
of the whole creator. The strongest comparison is the turn into rim light.
In the dim studio the glove fingers and boot centres still merge into shadow.

## Reproduction

Use Godot 4.8.stable.official.6b1d9928d on Linux and run these checks
from the repository root.

```bash
godot --headless --editor --quit --path client
./tools/run-client-test.sh work_cloth_test
./tools/run-client-test.sh wardrobe_gear_test
./tools/run-client-test.sh garment_picture_test
./tools/run-client-test.sh garment_layers_test
(cd docs/evidence/issue-1985-cloth && sha256sum --check SHA256SUMS)
```

The review bundle provides the external capture and measurement scripts.
Use its `garments/cut.gd` on both builds with virtual Xorg, Compatibility
OpenGL, three llvmpipe workers and a fixed 60 Hz simulation. It dresses
the Wanderer in the real wardrobe, freezes the pose and takes a 448 × 448
portrait per light. Remove trousers for the wrap, greaves and boot to
expose the openings. The isolated frames use the same camera. Run
`garments/read.gd` over the two sets and `bash garments/plates.sh` to
arrange the labelled pairs.

## Originality

The aim was to distinguish materials in raking light. The offset repair
below the ribs, the ragged knee patch and rolled iron scales are original
choices for this kit. All added work comes from our own code. The only
shared conventions are ordinary stitching and light catching worn metal.
No reference imagery, motifs or distinctive costume design were used.
See the [material record](../../../client/assets/characters/humanoid_kit/PROVENANCE-runtime.md).
