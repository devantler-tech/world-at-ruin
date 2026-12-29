# Humanoid kit material sources

The [baked kit record](PROVENANCE.md) identifies the original CC0 MakeHuman meshes
by culturalibre and gives the checksums of the original GLBs.
The following finishes are first-party code applied when the client loads those meshes.

| Saved piece | Procedural finish |
| --- | --- |
| `ruin_drake_helm` | Scuffed iron scales, rust and a brass border |
| `relic_goggles` | Patinated brass, dark seals and green glass |
| `ashen_bindings` | Worn leather, stitched panels and brass rivets |

[worn_gear.gdshader](../../../shaders/worn_gear.gdshader) uses the kit's UV coordinates and
[noise.gdshaderinc](../../../shaders/noise.gdshaderinc) to vary colour, roughness, metalness
and surface relief. These finishes use no external images or additional baked assets.
