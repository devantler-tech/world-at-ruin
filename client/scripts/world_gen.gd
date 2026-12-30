class_name WorldGen
extends Node3D
## Generates the Ashfall Reach slice: terrain, scattered ruins, and the
## Wardens' shrine.
##
## Fully deterministic from SEED — the same world every boot, so differences
## between builds are attributable to code changes, never to chance. All
## geometry is engine primitives and generated meshes; there are no imported
## assets ("as code" premise).

const WORLD_SEED := 1409
const SIZE := 220.0 ## World edge length in metres.
const QUADS := 128 ## Terrain grid resolution per edge.
const HEIGHT_AMP := 7.0
const RUIN_SITES := 44
const SHRINE_CLEAR_RADIUS := 14.0 ## Kept nearly flat and free of ruins.
## How far past the world edge each ring of the distant land lies, in metres.
const DISTANT_LAND_RINGS: Array[float] = [0.0, 2.0, 5.0, 10.0, 18.0, 30.0, 48.0, 75.0, 115.0, 175.0, 265.0, 400.0]
const DISTANT_LAND_NODE := "DistantLand"
## Grid points closer than this are the same point, metres.
const EDGE_SNAP := 0.001

## The starter cave: the system every wanderer wakes in, seamlessly part of
## the open world (no loading screens, ever) — a winding multi-chamber cave
## inside a rock massif (CaveSystemGen), mouth facing the shrine roughly a
## minute's walk away. The terrain DIPS below the system's floors in its
## footprint (a heightfield cannot have holes; the massif is the
## above-ground rock), and the anti-embed net stands down inside.
## Cosmetic ground cover strewn between the landmarks (see _scatter_foliage).
## Placement comes from [FoliageGen]; these are only HOW MUCH and HOW SPARSE.
const FOLIAGE_COUNT := 2400
const FOLIAGE_MARGIN := 6.0 ## Inset from the world edge, like the ruin scatter.
const FOLIAGE_MIN_SEP := 1.1 ## Metres between props, so scenery never stacks.
## Cleared around each ruin site's centre, so a prop never sits inside a
## structure's immediate footprint. Deliberately smaller than a colonnade's full
## reach: scrub growing AMONG distant fallen columns is wanted, not a bald ring.
const FOLIAGE_RUIN_CLEARANCE := 5.0
## Offset from WORLD_SEED so foliage has its own deterministic stream and never
## disturbs the ruin/cave/terrain draws.
const FOLIAGE_SEED_OFFSET := 7
## WHERE cover gathers (#152): a second, independent low-frequency noise field
## drives per-candidate acceptance, so scrub gathers into thickets and leaves
## genuinely bare clearings instead of uniform confetti. Wavelength ≈ 1/freq
## ≈ 45 m — a handful of distinct thickets and clearings across the 220 m
## Reach, big enough to steer by.
const FOLIAGE_DENSITY_SEED_OFFSET := 13
const FOLIAGE_DENSITY_FREQUENCY := 0.022
## The smoothstep band mapping that noise (remapped to 0..1) to density:
## below BARE_BELOW the ground is genuinely bare (density 0 — the scatter
## places NOTHING there), above FULL_ABOVE a thicket saturates.
const FOLIAGE_BARE_BELOW := 0.38
const FOLIAGE_FULL_ABOVE := 0.62
## Rise-over-run at which ground reads as fully steep for cover: scrub and
## grass thin away on grades, while the KIND mix (not just the density)
## shifts toward rubble there — debris tolerates slopes.
const FOLIAGE_STEEP_GRADE := 0.5
## Exposure by ELEVATION: cover gathers in the low ground and thins on high,
## open ground — a flat hollow and a flat ridge-top must not read the same.
## Ground at or below LOW is sheltered (full density); by HIGH it is fully
## exposed and keeps only (1 - EXPOSURE_THIN) of its cover. The terrain band
## is roughly ±7.6 m (HEIGHT_AMP + detail), so 0→6 spans the upper half.
const FOLIAGE_LOW_GROUND := 0.0
const FOLIAGE_HIGH_GROUND := 6.0
const FOLIAGE_EXPOSURE_THIN := 0.55

const CAVE_SITE := Vector2(-56.0, -20.0)
const CAVE_SEED := 42
const CAVE_FLOOR_SKIRT := 0.55 ## How far terrain dips under cave floors.

## Palette — built stone and ember. The GROUND's colours are no longer one
## palette held here: they belong to whichever region a place falls in, and
## live in [GroundRegions] (the old ash/rock/scorch triple is now its
## `ashflats` region, unchanged).
const COL_STONE := Color(0.42, 0.39, 0.35)
const COL_EMBER := Color(1.0, 0.55, 0.18)

## Returned by surface_height_at outside the terrain grid: "no ground here".
const NO_GROUND := -1.0e6

## The opt-in raised exposed-stone overlay (#547, ADR 0001): one batched
## `MeshInstance3D` sharing the terrain material, present only under
## `WAR_GROUND_PLATES=1`.
const GROUND_PLATES_NODE := "GroundPlates"
## The overlay's collision (#548): one static body whose trimesh is built from the
## very mesh the player sees, so the walked surface and the visible one cannot
## disagree anywhere — not on a top, a lip, or a seam between two slabs.
const GROUND_PLATES_BODY := "GroundPlatesBody"
## One extra cosmetic batch, never part of the baseline foliage inventory.
const GROUND_PLATE_RUBBLE_NODE := "GroundPlates/GroundPlateRubble"
## Side of the square cells the raised tops are indexed by for
## [method walkable_height_at], metres. A slab is about 1.2 m across, so a cell
## this size holds a handful of footprints and a query tests only those.
const GROUND_PLATE_INDEX_CELL := 2.0
## Ground rise allowed for above the thickest lip when stepping onto it; see
## [method ground_plates_step_height].
const GROUND_PLATES_STEP_ALLOWANCE := 0.10

var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _tint := FastNoiseLite.new()
var _foliage_density := FastNoiseLite.new()
var _region_stone_enabled := false
var _heights := PackedFloat32Array()
## The drawn terrain's normal at every grid point, read back from its mesh when
## the raised stone is built; empty otherwise.
var _ground_normals := PackedVector3Array()
var _terrain_material: ShaderMaterial
var _ground_plates_enabled := false
var _ground_plates_stats := {}
## Every built slab's `{"polygon", "thickness"}`, from [ExposedSlabGeometry], and
## the cell index over them. Empty when the overlay was never built.
var _ground_plate_tops: Array[Dictionary] = []
var _ground_plate_index := {}
## Only offer the extra contact pass when the character can climb slabs.
var sole_support: Callable:
	get:
		return _shoe_offset if _ground_plates_enabled else Callable()
var _ground_plate_rubble: Array[Dictionary] = []
var _ground_plate_aprons: Array[Dictionary] = []
## Original cosmetic placements and slab-edge provenance, returned as owned copies.
var ground_plate_rubble: Dictionary:
	get:
		return {&"placements": _ground_plate_rubble.duplicate(true),
			&"aprons": _ground_plate_aprons.duplicate(true)}
## The ground regions this world was dealt, built once at generation and read
## for every terrain vertex. See [GroundRegions].
var _region_sites: Array[GroundRegions.Site] = []
var _brazier_light: OmniLight3D
var _brazier_mesh: MeshInstance3D
var _shrine_interactable: Interactable
var _time := 0.0
var _cave_spawn := Vector3.ZERO
var _cave_transform := Transform3D.IDENTITY
var _cave_inverse := Transform3D.IDENTITY
## World-space footprint circles [Vector2 xz, xz_radius, dip_target_y] — one
## per cave shape; they dip the terrain under the massif and drive the
## unstick exemption and the ruin keep-out.
var _cave_cover: Array = []
## The doorway apron [Vector2 xz, radius, grade_y]: terrain outside the mouth
## pinned to walk-out grade.
var _cave_apron: Array = []

## The baseline scatter, recorded in the original batch order and lifted pose.
## Retained because a MultiMesh's instance transforms live in the RenderingServer
## and are NOT readable under `--headless` (they read back as identity, and its
## `buffer` is empty), so this placement list is the only headless-verifiable
## record of the generated scenery — and it is the record that carries the
## laws worth pinning (determinism, keep-outs, resting on the ground).
## The current filtered draw list lives separately in _visible_foliage.
var _foliage: Array[Dictionary] = []
## Original rendered poses remain immutable while the slab preview filters draws.
var _foliage_poses := {}
var _visible_foliage: Array[Dictionary] = []
## Copy of the current draw instances, in batch order, at their original lifted poses.
var visible_foliage_placements: Array[Dictionary]:
	get:
		return _visible_foliage.duplicate(true)
## Representative, non-zero phase used by evidence captures. The ordinary game
## never calls the capture freeze and keeps its live wind, flame, and light.
const CAPTURE_ANIMATION_TIME := 1.0

func _ready() -> void:
	# Dealt before anything is baked: the terrain colour bake reads them.
	_region_sites = GroundRegions.sites(WORLD_SEED, SIZE)
	_region_stone_enabled = OS.get_environment("WAR_REGION_STONE") == "1"
	_noise.seed = WORLD_SEED
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 0.011
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 4
	_detail.seed = WORLD_SEED + 1
	_detail.frequency = 0.09
	_tint.seed = WORLD_SEED + 2
	_tint.frequency = 0.05
	# Single-octave simplex: smooth, blobby thickets and clearings — fractal
	# detail here would read as speckle, the exact confetti #152 removes.
	# FRACTAL_NONE is load-bearing: FastNoiseLite DEFAULTS to FBM with several
	# octaves, which would punch small holes inside the broad thickets.
	_foliage_density.seed = WORLD_SEED + FOLIAGE_DENSITY_SEED_OFFSET
	_foliage_density.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_foliage_density.frequency = FOLIAGE_DENSITY_FREQUENCY
	_foliage_density.fractal_type = FastNoiseLite.FRACTAL_NONE
	# The cave layout and cover circles must exist before ANY height_at call:
	# the terrain grid bakes the cover knoll in.
	_prepare_starter_cave()
	_build_terrain()
	_build_distant_land()
	_build_starter_cave()
	_scatter_ruins()
	_build_shrine()
	_scatter_foliage()
	# Keep the baseline scene order and scatter; only the submitted cover changes.
	if _ground_plates_enabled:
		_build_ground_plates()
		_refresh_foliage()

func _process(delta: float) -> void:
	_time += delta
	_apply_brazier_animation()


func _apply_brazier_animation() -> void:
	if _brazier_light:
		# Slow ember breathing, with a faint flicker on top.
		var pulse := 2.2 + 0.5 * sin(_time * 1.4) + 0.15 * sin(_time * 9.7)
		_brazier_light.light_energy = pulse
		var mat := _brazier_mesh.get_surface_override_material(0) as StandardMaterial3D
		mat.emission_energy_multiplier = 1.6 + 0.4 * sin(_time * 1.4)


## Fix every generated scenery phase that can recolour the first-run backdrop.
## Wind is held through the shipping foliage shader's opt-in time override, so
## its shadows and GI stop moving without freezing player physics. Brazier and
## cave lights use their own shipping curves at the same representative phase.
## Returns the vegetation material count so capture can fail closed if the world
## shape changes and the wind pin silently reaches nothing.
func freeze_capture_animation(at_time: float = CAPTURE_ANIMATION_TIME) -> int:
	_time = at_time
	set_process(false)
	_apply_brazier_animation()
	var pinned_materials := 0
	for node in find_children("Foliage_*", "MultiMeshInstance3D", false, false):
		var material := (node as MultiMeshInstance3D).material_override as ShaderMaterial
		if material == null or material.shader != FoliageArt.SHADER:
			continue
		material.set_shader_parameter("wind_time_override_enabled", true)
		material.set_shader_parameter("wind_time_override", at_time)
		pinned_materials += 1
	for cave in find_children("*", "CaveSystemGen", true, false):
		(cave as CaveSystemGen).freeze_flicker(at_time)
	return pinned_materials

## Terrain height at world (x, z). Shared by generation, collision, and
## anything that needs to stand on the ground.
func height_at(x: float, z: float) -> float:
	var h := _raw_height(x, z)
	# Ease toward flat within the shrine clearing so the spawn reads as a
	# kept, deliberate place amid the ruin.
	var d := Vector2(x, z).length()
	var keep := smoothstep(0.35, 1.0, clampf(d / SHRINE_CLEAR_RADIUS, 0.0, 1.0))
	h = lerpf(h * 0.12, h, keep)
	# The massif's ground: the heightfield cannot have holes, so the terrain
	# DIPS below every cave floor inside the system's footprint — the rock
	# massif (CaveSystemGen's hull) is the above-ground presence, and the
	# terrain meets it at a buried skirt. The dip also gives the mouth its
	# hollow: you walk slightly down into the doorway.
	for dip: Array in _cave_cover:
		var dip_d: float = (Vector2(x, z) - (dip[0] as Vector2)).length()
		var influence := 1.0 - smoothstep(0.4, 1.0, dip_d / ((dip[1] as float) + 4.0))
		if influence > 0.0:
			h = lerpf(h, minf(h, dip[2] as float), influence)
	# The doorway apron: ground OUTSIDE the mouth is pinned to mouth-floor
	# grade (raised or lowered), so stepping out of the cave is a step, not a
	# cliff, whatever the natural slope wanted to do here.
	if not _cave_apron.is_empty():
		var apron_d: float = (Vector2(x, z) - (_cave_apron[0] as Vector2)).length()
		var apron_influence := 1.0 - smoothstep(0.35, 1.0, apron_d / (_cave_apron[1] as float))
		if apron_influence > 0.0:
			h = lerpf(h, _cave_apron[2] as float, apron_influence)
	return h

## The undisturbed noise height — no clearings applied.
##
## The base field is shaped by whichever region owns the place: how tall its
## relief stands (`amp`), and whether it creases into spines or rolls
## (`ridged`). See [GroundRegions.landform_for] — the parameters cross-fade
## through the same weights the palette does, so the height field stays
## continuous across every boundary by construction.
##
## The DETAIL layer is left global on purpose. It is the fine break-up that
## keeps a surface from reading as a bare interpolation, and it belongs to the
## whole world rather than to a region; folding it under `amp` would make the
## low regions smooth as well as low, which is the uniform-noise defect this is
## fixing rather than a second helping of it.
func _raw_height(x: float, z: float) -> float:
	var land := GroundRegions.landform_for(_region_sites, x, z)
	var shaped := GroundRegions.shape(
		_noise.get_noise_2d(x, z), land[&"amp"] as float, land[&"ridged"] as float
	)
	return shaped * HEIGHT_AMP + _detail.get_noise_2d(x, z) * 0.6

## Height of the actual walkable terrain MESH at world (x, z): the same
## piecewise-linear interpolation of the height grid the collision trimesh is
## built from, including the quad→triangle split. This — not the smooth
## height_at noise — is what physics stands on; anything comparing a body to
## the ground must use it (mid-triangle the two can differ by tens of cm).
## Returns NO_GROUND outside the terrain bounds.
func surface_height_at(x: float, z: float) -> float:
	# A shoe can ask hundreds of times per tick. Read just the three
	# corners of its supporting triangle without allocating a cell record.
	const STEP := SIZE / QUADS
	const HALF := SIZE / 2.0
	var gx := (x + HALF) / STEP
	var gz := (z + HALF) / STEP
	if gx < 0.0 or gz < 0.0 or gx > QUADS or gz > QUADS or _heights.is_empty():
		return NO_GROUND
	var ix := mini(int(gx), QUADS - 1)
	var iz := mini(int(gz), QUADS - 1)
	var at := iz * (QUADS + 1) + ix
	var fx := gx - ix
	var fz := gz - iz
	var h00 := _heights[at]
	var h11 := _heights[at + QUADS + 2]
	# Same v00 to v11 split and operation order as _build_terrain.
	if fx >= fz:
		var h10 := _heights[at + 1]
		return h00 + (h10 - h00) * fx + (h11 - h10) * fz
	var h01 := _heights[at + QUADS + 1]
	return h00 + (h11 - h01) * fx + (h01 - h00) * fz


## Upward normal of the supporting triangle used by [method surface_height_at].
func surface_normal_at(x: float, z: float) -> Vector3:
	var cell := _terrain_cell(x, z)
	if cell.is_empty():
		return Vector3.UP
	var vertices := _terrain_triangle_vertices(cell, float(cell[&"fx"]) >= float(cell[&"fz"]))
	return (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]).normalized()


## Upward normal the terrain shader receives at world (x, z). `generate_normals()`
## smooths the drawn ground across its triangles, so this differs from
## [method surface_normal_at], the face a body stands on. Whatever
## is painted like the ground must use this one, or it changes brightness along every
## triangle border: raised stone, and the cave's foot, which answers as the ground
## beside it although the rock itself stands near-vertical.
func _rendered_normal_at(x: float, z: float) -> Vector3:
	var cell := _terrain_cell(x, z)
	if cell.is_empty() or _ground_normals.is_empty():
		return Vector3.UP
	var fx: float = cell[&"fx"]
	var fz: float = cell[&"fz"]
	var w := QUADS + 1
	var at := int(cell[&"iz"]) * w + int(cell[&"ix"])
	var n00 := _ground_normals[at]
	var n11 := _ground_normals[at + w + 1]
	if fx >= fz:
		return (n00 * (1.0 - fx) + n11 * fz + _ground_normals[at + 1] * (fx - fz)).normalized()
	return (n00 * (1.0 - fz) + n11 * fx + _ground_normals[at + w] * (fz - fx)).normalized()


## Read the drawn terrain's normals from its mesh rather than deriving them again,
## so they are the ones the shader gets.
func _read_ground_normals(terrain: ArrayMesh) -> void:
	var arrays := terrain.surface_get_arrays(0)
	var vertices := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var normals := arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var step := SIZE / QUADS
	var half := SIZE / 2.0
	_ground_normals.resize((QUADS + 1) * (QUADS + 1))
	for index in vertices.size():
		var v := vertices[index]
		_ground_normals[roundi((v.z + half) / step) * (QUADS + 1) + roundi((v.x + half) / step)] = normals[index]


## The grid cell and its exact corner heights, shared by rendered-surface queries.
## Positive edges clamp to the last cell while keeping a fraction of one.
func _terrain_cell(x: float, z: float) -> Dictionary:
	var step := SIZE / QUADS
	var half := SIZE / 2.0
	var gx := (x + half) / step
	var gz := (z + half) / step
	if gx < 0.0 or gz < 0.0 or gx > QUADS or gz > QUADS or _heights.is_empty():
		return {}
	var ix := mini(int(gx), QUADS - 1)
	var iz := mini(int(gz), QUADS - 1)
	var w := QUADS + 1
	return {
		&"ix": ix, &"iz": iz, &"fx": gx - ix, &"fz": gz - iz,
		&"h00": _heights[iz * w + ix], &"h10": _heights[iz * w + ix + 1],
		&"h01": _heights[(iz + 1) * w + ix], &"h11": _heights[(iz + 1) * w + ix + 1],
	}


## The selected face in the same clockwise order as _build_terrain.
func _terrain_triangle_vertices(cell: Dictionary, right_of_diagonal: bool) -> Array[Vector3]:
	var step := SIZE / QUADS
	var half := SIZE / 2.0
	var x0 := int(cell[&"ix"]) * step - half
	var z0 := int(cell[&"iz"]) * step - half
	var x1 := x0 + step
	var z1 := z0 + step
	var v00 := Vector3(x0, cell[&"h00"], z0)
	var v11 := Vector3(x1, cell[&"h11"], z1)
	if right_of_diagonal:
		return [v00, v11, Vector3(x1, cell[&"h10"], z0)]
	return [v00, Vector3(x0, cell[&"h01"], z1), v11]


func _build_terrain() -> void:
	var step := SIZE / QUADS
	var half := SIZE / 2.0
	# Precompute the height grid once; kept for surface_height_at lookups.
	_heights.resize((QUADS + 1) * (QUADS + 1))
	for iz in QUADS + 1:
		for ix in QUADS + 1:
			_heights[iz * (QUADS + 1) + ix] = height_at(ix * step - half, iz * step - half)
	var heights := _heights

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in QUADS:
		for ix in QUADS:
			var x0 := ix * step - half
			var z0 := iz * step - half
			var x1 := x0 + step
			var z1 := z0 + step
			var h00 := heights[iz * (QUADS + 1) + ix]
			var h10 := heights[iz * (QUADS + 1) + ix + 1]
			var h01 := heights[(iz + 1) * (QUADS + 1) + ix]
			var h11 := heights[(iz + 1) * (QUADS + 1) + ix + 1]
			var v00 := Vector3(x0, h00, z0)
			var v10 := Vector3(x1, h10, z0)
			var v01 := Vector3(x0, h01, z1)
			var v11 := Vector3(x1, h11, z1)
			# Two triangles per quad; generate_normals() below smooths across them.
			_add_tri(st, v00, v11, v10)
			_add_tri(st, v00, v01, v11)
	st.generate_normals()
	var mesh := st.commit()

	# The baked vertex tint is only one value per quad — far too coarse to read
	# as a surface underfoot. The shader keeps that tint as its base layer and
	# adds the grain, drift and slope-aware ash/rock the vertex density cannot
	# carry (procedural, no textures — same approach as the cave rock).
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	# The plate treatment (#261) is opt-in until it clears the quality bar:
	# player-visible art that still reads as unfinished does not ship
	# default-on (product law 2). With it off the shader folds every
	# plate-derived term back to the previous ash/rock surface, so a default
	# boot is unchanged.
	_ground_plates_enabled = OS.get_environment("WAR_GROUND_PLATES") == "1"
	mat.set_shader_parameter("plates_enabled", _ground_plates_enabled)
	GroundRegions.configure_stone(mat, _region_sites, _region_stone_enabled)
	_terrain_material = mat
	mesh.surface_set_material(0, mat)

	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	_read_ground_normals(mesh)
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var shape := CollisionShape3D.new()
	var trimesh := mesh.create_trimesh_shape() as ConcavePolygonShape3D
	# The ground must be solid from BOTH sides: one-sided collision turns any
	# winding or tunneling slip into a fall through the world.
	trimesh.backface_collision = true
	shape.shape = trimesh
	body.add_child(shape)
	add_child(body)


## The hills carry on past the playable ground and fade into the haze (#1991).
## Without them the dark lower half of the sky shows as a band under the horizon.
## Only a picture: no collision and no shadow, and [method surface_height_at]
## still ends at the world edge. The first ring reuses the edge's own grid points,
## so there is no gap between the two meshes.
func _build_distant_land() -> void:
	var half := SIZE / 2.0
	var edge := PackedVector2Array()
	for side: Array in [
		[Vector2(-1, -1), Vector2(1, 0)], [Vector2(1, -1), Vector2(0, 1)],
		[Vector2(1, 1), Vector2(-1, 0)], [Vector2(-1, 1), Vector2(0, -1)],
	]:
		for i in QUADS:
			edge.append((side[0] as Vector2) * half + (side[1] as Vector2) * SIZE * i / QUADS)
	var rings: Array[PackedVector3Array] = []
	for beyond in DISTANT_LAND_RINGS:
		var ring := PackedVector3Array()
		for at in edge:
			var out := at * (half + beyond) / half
			ring.append(Vector3(out.x, height_at(out.x, out.y), out.y))
		rings.append(ring)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings.size() - 1:
		for i in edge.size():
			var next := (i + 1) % edge.size()
			_add_tri(st, rings[r][i], rings[r + 1][next], rings[r + 1][i])
			_add_tri(st, rings[r][i], rings[r][next], rings[r + 1][next])
	st.generate_normals()
	var arrays := st.commit_to_arrays()
	_light_like_the_ground(arrays)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var land := MeshInstance3D.new()
	land.name = DISTANT_LAND_NODE
	land.mesh = mesh
	land.mesh.surface_set_material(0, _terrain_material)
	land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	land.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(land)


## Give the distant land the playable ground's own normals where the two meet. Each
## mesh only knows the slopes on its side, and the light would jump along the edge.
func _light_like_the_ground(land: Array) -> void:
	var half := SIZE / 2.0
	var ground := (get_node("Terrain") as MeshInstance3D).mesh.surface_get_arrays(0)
	var points: PackedVector3Array = ground[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = ground[Mesh.ARRAY_NORMAL]
	var at_edge: Dictionary[Vector2, Vector3] = {}
	for i in points.size():
		var p := points[i]
		if maxf(absf(p.x), absf(p.z)) >= half - EDGE_SNAP:
			at_edge[Vector2(p.x, p.z).snappedf(EDGE_SNAP)] = normals[i]
	points = land[Mesh.ARRAY_VERTEX]
	normals = land[Mesh.ARRAY_NORMAL]
	for i in points.size():
		var key := Vector2(points[i].x, points[i].z).snappedf(EDGE_SNAP)
		if at_edge.has(key):
			normals[i] = at_edge[key]
	land[Mesh.ARRAY_NORMAL] = normals

func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Colour is sampled PER VERTEX, not once at the triangle centre. One sample
	# per triangle quantises the region cross-fade to the 1.7 m grid: each
	# triangle takes a flat step of roughly a fifth of the palette difference,
	# so a transition that is continuous in [GroundRegions] still lands on the
	# ground as a short flight of bands. Sampling the corners lets the
	# rasteriser interpolate between them, and the transition arrives as one.
	#
	# ONLY the region palette varies per corner. The height blend and the
	# scorch pooling still come from the triangle CENTRE, so they stay flat per
	# face — sampling those per corner too would smooth-shade the whole
	# terrain and quietly undo the deliberate low-poly look (measured: it took
	# the largest within-triangle colour spread from ~0.03 to 0.20, everywhere,
	# not just at boundaries). Inside a region all three corners resolve to the
	# same palette AND the same shading, so those triangles stay exactly as
	# they were; only the boundary bands gain a gradient.
	#
	# Godot front faces wind CLOCKWISE (not the right-hand-rule order the
	# args are given in) — emit a, c, b so the face points UP. Downward faces
	# render inside-out and are pass-through for raycasts and half-solid for
	# bodies (the v0.1.x sink/bump bugs).
	var centre := (a + b + c) / 3.0
	for v: Vector3 in [a, c, b]:
		st.set_color(_ground_color(centre, v))
		st.add_vertex(v)

## The raised exposed-stone overlay (#547): one batched mesh built from the same
## deterministic slab field the terrain shader paints, sharing the terrain's
## ShaderMaterial so every lifted top renders as the slab beneath it, and one
## static body over exactly that mesh (#548). Nothing here touches the base
## terrain, its collision or [method surface_height_at] — the overlay only ADDS
## geometry above the ground, which is what keeps every plates-off golden
## byte-identical; [method walkable_height_at] is where the raised tops are read.
func _build_ground_plates() -> void:
	# Read the baked terrain stream once. Looking up the three palette colours
	# and scorch noise again for every slab footprint dominated mesh emission.
	var terrain := get_node("Terrain") as MeshInstance3D
	var colors: PackedColorArray = terrain.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var geometry := ExposedSlabGeometry.new()
	var result := geometry.build(
		ExposedSlabField.new(), WORLD_SEED, SIZE, QUADS,
		surface_height_at, _rendered_normal_at, _ground_plate_color.bind(colors), cave_protects,
		_stone_profile if _region_stone_enabled else Callable())
	_ground_plates_stats = result[&"stats"] as Dictionary
	var mesh := result[&"mesh"] as ArrayMesh
	if mesh == null:
		return
	_index_ground_plate_tops(result[&"tops"] as Array)
	mesh.surface_set_material(0, _terrain_material)
	var mi := MeshInstance3D.new()
	mi.name = GROUND_PLATES_NODE
	mi.mesh = mesh
	# Give the shared shader the original grid so it can locate the foot of
	# each lip. Keep every generated vertex stream and collision face intact.
	var grid := Image.create_from_data(
		QUADS + 1, QUADS + 1, false, Image.FORMAT_RF, _heights.to_byte_array())
	_terrain_material.set_shader_parameter("bed_heights", ImageTexture.create_from_image(grid))
	_terrain_material.set_shader_parameter("bed_size", SIZE)
	if DisplayServer.get_name() != "headless":
		var tiles := get_node_or_null("StonePaintTiles") as StonePaintTiles
		if not tiles:
			tiles = StonePaintTiles.new()
			tiles.name = "StonePaintTiles"
			add_child(tiles, false, Node.INTERNAL_MODE_BACK)
		tiles.configure(_terrain_material, SIZE, _ground_normals, colors, QUADS, [terrain, mi])
	mi.set_instance_shader_parameter("raised_stone", true)
	# No cast shadow: the lips are 6–14 cm, their side faces already darken by
	# the sun's angle, and the shadow passes were most of the overlay's cost —
	# measured with plate_geometry_budget at 1280×720 on Apple M2 Pro, the
	# overlay's p95 wall-clock delta over the shader-only state fell from
	# 1.34 ms (11 extra pass-level draw calls) to 0.52 ms (one draw call) when
	# shadow casting was switched off. The lost contact shadow behind a lip is a
	# recorded remaining gap, not an accident.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Collision from the render mesh itself rather than a second derivation of
	# it: a lifted top, its lip and the step between two neighbouring slabs are
	# solid exactly where they are drawn, and nowhere they are not. The lip
	# faces are included, so a body meets a slab edge as the stone it is; the
	# player climbs it with Player.enable_step, which main turns on with the
	# overlay. Solid from both sides, as the terrain is, so a tunnelling slip
	# cannot fall through a top from above.
	# The generator already has the draw indices and vertices. Reuse its
	# expanded corners here without reading every mesh channel back.
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(result[&"faces"])
	var body := StaticBody3D.new()
	body.name = GROUND_PLATES_BODY
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
	_build_ground_plate_rubble()
	_set_ground_lighting(true)


## Keep the preview's outdoor batches together. The cave keeps buried
## torches off this layer while leaving lights near the opening alone.
func _set_ground_lighting(raised: bool) -> void:
	for path: String in ["Terrain", DISTANT_LAND_NODE, GROUND_PLATES_NODE, GROUND_PLATE_RUBBLE_NODE]:
		var surface := get_node_or_null(path) as GeometryInstance3D
		if surface != null:
			surface.layers = CaveSystemGen.OUTDOOR_GROUND if raised else 1


## _build_terrain emits two unindexed triangles per quad in row order.
## _add_tri writes their colours in a, c, b order. Use the same weights and
## addition order as rendered_ground_color_at, including region roughness.
func _ground_plate_color(x: float, z: float, colors: PackedColorArray) -> Color:
	var cell := _terrain_cell(x, z)
	if cell.is_empty():
		return rendered_ground_color_at(x, z)
	var fx: float = cell[&"fx"]
	var fz: float = cell[&"fz"]
	var at := (int(cell[&"iz"]) * QUADS + int(cell[&"ix"])) * 6
	if fx >= fz:
		return colors[at] * (1.0 - fx) + colors[at + 1] * (fx - fz) + colors[at + 2] * fz
	return colors[at + 3] * (1.0 - fz) + colors[at + 4] * fx + colors[at + 5] * (fz - fx)


## Cosmetic chips and grit gather only at the built slabs' ash-facing edges.
## One batch adds no physics and never mutates the original foliage records.
func _build_ground_plate_rubble() -> void:
	var keep_outs := _foliage_keep_outs()
	if not _cave_apron.is_empty():
		keep_outs.append([_cave_apron[0], _cave_apron[1]])
	var mesh := FoliageArt.mesh_for(FoliageGen.Kind.RUBBLE)
	var footprint_radius := ExposedSlabRubble.mesh_radius(mesh)
	var protected := func(x: float, z: float, radius: float) -> bool:
		for circle: Array in keep_outs:
			if Vector2(x, z).distance_to(circle[0]) <= float(circle[1]) + radius:
				return true
		return false
	var stone := func(x: float, z: float, radius: float) -> bool:
		return ExposedSlabRubble.intersects_index(Vector2(x, z), radius,
			_ground_plate_tops, _ground_plate_index, GROUND_PLATE_INDEX_CELL)
	var result := ExposedSlabRubble.new().build(
		_ground_plate_tops, surface_height_at, protected, stone, footprint_radius)
	_ground_plate_rubble.assign(result[&"placements"])
	_ground_plate_aprons.assign(result[&"aprons"])
	if _ground_plate_rubble.is_empty():
		return
	var batch := MultiMeshInstance3D.new()
	batch.name = "GroundPlateRubble"
	batch.multimesh = CosmeticInstances.batch(
		mesh, CosmeticInstances.transforms(mesh, _ground_plate_rubble))
	batch.material_override = FoliageArt.material_for(FoliageGen.Kind.RUBBLE)
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Cosmetics belong to their existing treatment, preserving the trusted
	# world's top-level inventory and its identity coordinate transform.
	get_node(GROUND_PLATES_NODE).add_child(batch)


## Flip the plate treatment in a RUNNING world — the shader uniform and the
## raised overlay together, so a measurement tool can compare both states of one
## build under one set of lights (`plate_crawl` and the geometry budget tool).
## The overlay is built on the first `true` if the world booted with the flag
## off; afterwards it is only shown or hidden. The ordinary game never calls
## this: it reads `WAR_GROUND_PLATES` once at generation.
func set_ground_plates_enabled(on: bool, region_stone: Variant = null) -> void:
	_ground_plates_enabled = on
	if region_stone is bool:
		_set_region_stone_enabled(bool(region_stone))
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("plates_enabled", on)
	var tiles := get_node_or_null("StonePaintTiles") as StonePaintTiles
	if tiles:
		tiles.use_paint(on)
	# The cave's terrain-contact ring carries the same uniform and must not be
	# left painting slabs over ash-only ground at the seam it exists to hide.
	for cave in find_children("*", "CaveSystemGen", true, false):
		(cave as CaveSystemGen).set_plates_enabled(on)
	var overlay := get_node_or_null(GROUND_PLATES_NODE) as MeshInstance3D
	if overlay == null and on:
		_build_ground_plates()
		_refresh_foliage()
		return
	# A simultaneous region change can remove the overlay on opt-out.
	_set_ground_lighting(on)
	if overlay == null:
		return
	overlay.visible = on
	var rubble := get_node_or_null(GROUND_PLATE_RUBBLE_NODE) as MultiMeshInstance3D
	if rubble != null:
		rubble.visible = on
	# The stone is solid only while it is drawn: a hidden top a body still
	# stood on would be the render/physics disagreement #548 exists to remove.
	var body := get_node_or_null(GROUND_PLATES_BODY)
	if body != null:
		for collider in body.get_children():
			if collider is CollisionShape3D:
				(collider as CollisionShape3D).set_deferred(&"disabled", not on)
	_refresh_foliage()


## Regional opt-in rebuilds the one overlay and its collision from the same field.
## The base terrain, regional palette and original foliage inventory never move.
func _set_region_stone_enabled(on: bool) -> void:
	if on == _region_stone_enabled:
		return
	_region_stone_enabled = on
	GroundRegions.configure_stone(_terrain_material, _region_sites, on)
	for cave in find_children("*", "CaveSystemGen", true, false):
		(cave as CaveSystemGen).configure_region_stone(_region_sites, on)
	for name: String in [GROUND_PLATES_NODE, GROUND_PLATES_BODY]:
		var old := get_node_or_null(name)
		if old != null:
			remove_child(old)
			old.free()
	_ground_plate_tops.clear()
	_ground_plate_index.clear()
	_ground_plate_rubble.clear()
	_ground_plate_aprons.clear()
	_ground_plates_stats.clear()
	if _ground_plates_enabled:
		_build_ground_plates()
	_refresh_foliage()


func _stone_profile(x: float, z: float) -> Vector2:
	return GroundRegions.stone_for(_region_sites, x, z)


## Height of the surface a body walks on at world (x, z): the top of a raised
## exposed-stone slab where one is built and shown (#548), otherwise exactly
## [method surface_height_at]. A top conforms to the ground triangle by
## triangle at one thickness per slab, so its height is the ground's plus that
## thickness at every point of its footprint — the same numbers the mesh and its
## collision were built from. Anything that stands on or meets the ground (the
## player's anti-embed net, where people and hounds are placed) should ask this;
## anything about the terrain itself keeps asking [method surface_height_at].
## With the overlay off or never built the two are the same function.
func walkable_height_at(x: float, z: float) -> float:
	var ground := surface_height_at(x, z)
	if not _ground_plates_enabled or _ground_plate_tops.is_empty() or ground <= NO_GROUND:
		return ground
	return ground + ground_plate_thickness_at(x, z)


## Vertical shift to put the lowest supported point of a posed shoe on
## the ground. Equivalent to max(walkable_height_at(x, z) - y). Most of a
## shoe shares one index cell. Visit its slabs once, skipping any too low
## to improve the answer even at the best bare-ground point.
func _shoe_offset(points: PackedVector3Array) -> float:
	if points.is_empty():
		return NAN
	var lo := points[0]
	var hi := lo
	var base := PackedFloat64Array()
	base.resize(points.size())
	var best := -INF
	for i in points.size():
		var v := points[i]
		lo = lo.min(v)
		hi = hi.max(v)
		base[i] = surface_height_at(v.x, v.z)
		best = maxf(best, base[i] - v.y)
	if not _ground_plates_enabled:
		return best
	var bare := best
	for x in range(floori(lo.x / GROUND_PLATE_INDEX_CELL), floori(hi.x / GROUND_PLATE_INDEX_CELL) + 1):
		for z in range(floori(lo.z / GROUND_PLATE_INDEX_CELL), floori(hi.z / GROUND_PLATE_INDEX_CELL) + 1):
			for index: int in _ground_plate_index.get(Vector2i(x, z), PackedInt32Array()):
				var top := _ground_plate_tops[index]
				var lift: float = top[&"thickness"]
				if bare + lift <= best:
					continue
				var polygon: PackedVector2Array = top[&"polygon"]
				var bounds := ExposedSlabGeometry.polygon_bounds(polygon)
				if bounds[0].x > hi.x or bounds[0].y > hi.z or bounds[1].x < lo.x or bounds[1].y < lo.z:
					continue
				for i in points.size():
					var v := points[i]
					var candidate := base[i] + lift - v.y
					if candidate > best and _covers_plate_point(polygon, Vector2(v.x, v.z)):
						best = candidate
	return best


## Lift of the raised slab over world (x, z), metres, or 0.0 where none is built
## or the overlay is hidden. Exposed so a caller (and the physics test) can tell
## "on the ground" from "on stone" without comparing floats.
func ground_plate_thickness_at(x: float, z: float) -> float:
	var index := ground_plate_at(x, z)
	return 0.0 if index < 0 else float(_ground_plate_tops[index][&"thickness"])


## Index into [method ground_plate_tops] of the highest top over world (x, z),
## or -1 where none is built or the overlay is hidden. Closed footprints can
## both own a point on a seam. A walker meets the taller slab there.
func ground_plate_at(x: float, z: float) -> int:
	if not _ground_plates_enabled:
		return -1
	var cell := Vector2i(floori(x / GROUND_PLATE_INDEX_CELL), floori(z / GROUND_PLATE_INDEX_CELL))
	var at := Vector2(x, z)
	var highest := -1
	for index: int in _ground_plate_index.get(cell, PackedInt32Array()):
		var top := _ground_plate_tops[index]
		if highest >= 0 and top[&"thickness"] <= _ground_plate_tops[highest][&"thickness"]:
			continue
		if _covers_plate_point(top[&"polygon"], at):
			highest = index
	return highest


## These footprints are convex and counter-clockwise. A tolerant polygon
## test can put a point just outside a lip on top of it. Measure the side
## of each edge in local coordinates and leave even a narrow crack open.
static func _covers_plate_point(polygon: PackedVector2Array, at: Vector2) -> bool:
	var previous := polygon[-1]
	for current in polygon:
		if (current - previous).cross(at - previous) < 0.0:
			return false
		previous = current
	return true


## The tallest ledge the raised overlay puts in a walker's way, metres, or 0.0
## when it is not built or hidden. A lip is at most
## [constant ExposedSlabGeometry.MAX_THICKNESS] tall where it meets the ground,
## but a capsule touches it from up to ~0.3 m back, and on the sloped ground
## stone is exposed on the ground has risen by then — the allowance covers that
## rise on the grades slabs are built on.
func ground_plates_step_height() -> float:
	if not _ground_plates_enabled or _ground_plate_tops.is_empty():
		return 0.0
	return ExposedSlabGeometry.MAX_THICKNESS + GROUND_PLATES_STEP_ALLOWANCE


## Every built slab's `{"polygon", "thickness"}` record, for tools and tests that
## need to find a representative lip or junction. A copy.
func ground_plate_tops() -> Array[Dictionary]:
	var tops: Array[Dictionary] = _ground_plate_tops.duplicate(true)
	return tops


## Index each built top by every cell its bounding box touches.
func _index_ground_plate_tops(tops: Array) -> void:
	_ground_plate_tops.clear()
	_ground_plate_index.clear()
	for top: Dictionary in tops:
		var polygon := top[&"polygon"] as PackedVector2Array
		var index := _ground_plate_tops.size()
		_ground_plate_tops.append(top)
		var bounds := ExposedSlabGeometry.polygon_bounds(polygon)
		var lo := bounds[0]
		var hi := bounds[1]
		for cz in range(floori(lo.y / GROUND_PLATE_INDEX_CELL), floori(hi.y / GROUND_PLATE_INDEX_CELL) + 1):
			for cx in range(floori(lo.x / GROUND_PLATE_INDEX_CELL), floori(hi.x / GROUND_PLATE_INDEX_CELL) + 1):
				var cell := Vector2i(cx, cz)
				var list: PackedInt32Array = _ground_plate_index.get(cell, PackedInt32Array())
				list.append(index)
				_ground_plate_index[cell] = list


## What the overlay build counted — candidates, slabs, exposed, built, vertices,
## triangles, surfaces and the per-slab triangle maximum — or an empty dictionary
## when the flag was off and nothing was built. A copy: callers cannot edit the
## record the budget tool reports from.
func ground_plates_stats() -> Dictionary:
	return _ground_plates_stats.duplicate()


## `shade` decides the height blend and the scorch pooling; `palette_at` decides
## WHICH ground's colours those are drawn from. They are separate arguments so
## the caller can hold shading flat across a face (the low-poly look) while
## letting the region palette vary per corner (a smooth boundary). Callers that
## want both from one place pass the same vector twice.
func _ground_color(shade: Vector3, palette_at: Vector3) -> Color:
	# WHICH ground this is comes first; the layering within it is unchanged —
	# height blends ash -> rock, tint noise scorches the sheltered lows.
	var pal := GroundRegions.palette_for(_region_sites, palette_at.x, palette_at.z)
	var ash: Color = pal[&"ash"]
	var rock: Color = pal[&"rock"]
	var t := clampf(inverse_lerp(-HEIGHT_AMP, HEIGHT_AMP, shade.y), 0.0, 1.0)
	var c := ash.lerp(rock, t)
	var scorch := _tint.get_noise_2d(shade.x, shade.z)
	if scorch > 0.35:
		var col_scorch: Color = pal[&"scorch"]
		c = c.lerp(col_scorch, clampf((scorch - 0.35) * 2.5, 0.0, 0.8))
	# ALPHA CARRIES THE REGION'S ROUGHNESS, biased to 0.5 so the signed offset
	# survives an unsigned channel. Colour alone would leave every region the
	# same substance under a different tint — the ground has to answer light
	# differently too, and the vertex stream already reaches the shader, so no
	# second material or texture is needed. Nothing reads terrain alpha as
	# transparency: the shader is opaque and never assigns ALPHA.
	c.a = 0.5 + float(pal[&"rough"])
	return c


## The exact baked COLOR the terrain shader receives at world (x, z). Terrain
## does not sample _ground_color per fragment: _add_tri samples three corners
## with one face-centre shade and the rasterizer interpolates them. Neighbouring
## shaders must reproduce that triangle interpolation or region boundaries and
## low-poly face shading split again at the contact.
func rendered_ground_color_at(x: float, z: float) -> Color:
	var cell := _terrain_cell(x, z)
	if cell.is_empty():
		var fallback_y := height_at(x, z)
		return _mesh_vertex_color(
			_ground_color(Vector3(x, fallback_y, z), Vector3(x, fallback_y, z)))
	var fx: float = cell[&"fx"]
	var fz: float = cell[&"fz"]
	var right_of_diagonal := fx >= fz
	var vertices := _terrain_triangle_vertices(cell, right_of_diagonal)
	var centre := (vertices[0] + vertices[1] + vertices[2]) / 3.0
	var first_weight := 1.0 - (fx if right_of_diagonal else fz)
	var second_weight := fz if right_of_diagonal else fz - fx
	var third_weight := fx - fz if right_of_diagonal else fx
	return (
		_mesh_vertex_color(_ground_color(centre, vertices[0])) * first_weight
		+ _mesh_vertex_color(_ground_color(centre, vertices[2])) * third_weight
		+ _mesh_vertex_color(_ground_color(centre, vertices[1])) * second_weight
	)


## SurfaceTool stores Mesh.ARRAY_COLOR as four unsigned eight-bit channels.
## Quantise before interpolation exactly where _add_tri does, otherwise this
## CPU-side material stream can be a fraction of a channel away from what the
## terrain shader actually receives.
static func _mesh_vertex_color(color: Color) -> Color:
	return Color(
		floorf(clampf(color.r, 0.0, 1.0) * 255.0) / 255.0,
		floorf(clampf(color.g, 0.0, 1.0) * 255.0) / 255.0,
		floorf(clampf(color.b, 0.0, 1.0) * 255.0) / 255.0,
		floorf(clampf(color.a, 0.0, 1.0) * 255.0) / 255.0)


## The local ground substance a neighbouring generated surface should inherit
## at its contact seam. Colour and roughness come from the rendered terrain
## interpolation above, not a fresh analytic sample.
##
## Height and normal describe the rendered terrain triangle for neighbouring
## shaders; they are observational only. Collision and cave geometry remain on
## their existing paths, so material sharing cannot move either surface.
##
## `region_rock_delta` and `region_ash_value` describe the REGION rather than
## the rendered pixel, and they are what a neighbouring rock surface needs. The
## rendered `color` above is the finished ground — ash, rock and scorch already
## blended by height and shelter — so a stone face that adopted it would become
## ground rather than resemble it. The region's own rock colour is the honest
## input for stone, and both are stated as a DIFFERENCE from `ashflats`, the
## baseline region: a consumer that adds the delta reproduces its authored
## palette exactly wherever the baseline stands, and needs no copy of it.
func ground_material_at(x: float, z: float) -> Dictionary:
	var ground_y := surface_height_at(x, z)
	if ground_y <= NO_GROUND + 1.0:
		ground_y = height_at(x, z)
	var baked := rendered_ground_color_at(x, z)
	var roughness := clampf(0.97 + baked.a - 0.5, 0.0, 1.0)
	baked.a = 1.0
	var pal := GroundRegions.palette_for(_region_sites, x, z)
	var base: Dictionary = GroundRegions.REGIONS[0]
	var pal_rock: Color = pal[&"rock"]
	var base_rock: Color = base[&"rock"]
	var pal_ash: Color = pal[&"ash"]
	var base_ash: Color = base[&"ash"]
	return {
		&"color": baked,
		&"roughness": roughness,
		&"normal": _rendered_normal_at(x, z),
		&"height": ground_y,
		# A signed difference rather than a Color: it goes negative for any
		# region darker than the baseline, and it carries no alpha to mean.
		&"region_rock_delta": Vector3(
			pal_rock.r - base_rock.r,
			pal_rock.g - base_rock.g,
			pal_rock.b - base_rock.b),
		# Value, not hue: this world's haze and low sun eat hue and leave
		# brightness (the measurement behind the regions themselves), so the
		# ratio of luminances is the part of a region's ash that actually
		# reaches a surface with room for only one number.
		&"region_ash_value": pal_ash.get_luminance() / base_ash.get_luminance(),
	}


## The name of the region a place stands on. The frame-capture tool writes it
## beside every surface frame, so the evidence says WHICH ground it photographed
## rather than leaving a reviewer to derive it.
func region_name_at(x: float, z: float) -> StringName:
	var at := GroundRegions.region_for(_region_sites, x, z)
	var region: Dictionary = GroundRegions.REGIONS[at[&"region"]]
	return region[&"name"]

## Where a new wanderer wakes: on the main chamber's floor, deep in the
## system, torches leading up toward the mouth.
func cave_spawn_point() -> Vector3:
	return _cave_spawn

## The starter system's local→world transform (tests trace the spine with it).
func cave_to_world() -> Transform3D:
	return _cave_transform

func _prepare_starter_cave() -> void:
	# Mouth (+X in cave space) faces the shrine at the origin.
	var mouth_dir := (Vector2.ZERO - CAVE_SITE).normalized()
	var yaw := atan2(-mouth_dir.y, mouth_dir.x)
	var lay := CaveSystemGen.layout(CAVE_SEED)
	# Seat the system so the mouth FLOOR (local y = 0) meets the natural
	# ground at the mouth's world position: you step out onto the Reach.
	var basis := Basis(Vector3.UP, yaw)
	var mouth_local: Vector3 = lay["mouth"]
	var mouth_flat := basis * Vector3(mouth_local.x, 0.0, mouth_local.z)
	var origin_y := _raw_height(CAVE_SITE.x + mouth_flat.x, CAVE_SITE.y + mouth_flat.z)
	_cave_transform = Transform3D(basis, Vector3(CAVE_SITE.x, origin_y, CAVE_SITE.y))
	_cave_inverse = _cave_transform.affine_inverse()

	# Footprint circles: [xz, hull footprint radius, terrain dip target] —
	# one per room and tunnel sample; terrain dips below that shape's floor.
	_cave_cover.clear()
	for room: Dictionary in lay["rooms"]:
		var w: Vector3 = _cave_transform * (room["center"] as Vector3)
		var dip_y: float = origin_y + (room["floor"] as float) - CAVE_FLOOR_SKIRT
		_cave_cover.append([Vector2(w.x, w.z), (room["r"] as float) + CaveSystemGen.HULL_ROCK, dip_y])
	for t: Dictionary in lay["tunnels"]:
		for u: float in [0.0, 0.5, 1.0]:
			var point: Vector3 = (t["a"] as Vector3).lerp(t["b"] as Vector3, u)
			var w: Vector3 = _cave_transform * point
			var dip_y: float = origin_y + lerpf(t["floor_a"] as float, t["floor_b"] as float, u) - CAVE_FLOOR_SKIRT
			_cave_cover.append([Vector2(w.x, w.z), (t["r"] as float) + CaveSystemGen.HULL_ROCK, dip_y])

	var apron_local: Vector3 = (lay["mouth"] as Vector3) + Vector3(6.5, 0.0, 0.0)
	var apron_world: Vector3 = _cave_transform * apron_local
	_cave_apron = [Vector2(apron_world.x, apron_world.z), 9.0, origin_y - 0.45]

	# Provisional spawn; _build_starter_cave refines it with the field-probed
	# actual floor once the system is meshed.
	var spawn_local: Vector3 = lay["spawn"]
	spawn_local.y = (lay["spawn_floor"] as float) + 1.2
	_cave_spawn = _cave_transform * spawn_local

func _build_starter_cave() -> void:
	var cave := CaveSystemGen.new()
	cave.name = "StarterCave"
	cave.seed_value = CAVE_SEED
	cave.transform = _cave_transform
	cave.configure_region_stone(_region_sites, _region_stone_enabled)
	# The generator carves against LOCAL terrain heights so the mouth zone
	# blends the cave into the real hillside.
	var to_world := _cave_transform
	cave.rebuild(func(lx: float, lz: float) -> float:
		var w := to_world * Vector3(lx, 0.0, lz)
		var surface_y := surface_height_at(w.x, w.z)
		if surface_y <= NO_GROUND + 1.0:
			surface_y = height_at(w.x, w.z)
		return surface_y - to_world.origin.y,
	func(lx: float, lz: float) -> Dictionary:
		var w := to_world * Vector3(lx, 0.0, lz)
		return ground_material_at(w.x, w.z))
	add_child(cave)
	# The wanderer wakes STANDING: the field-probed floor, not the nominal one.
	var lay: Dictionary = cave.last_layout
	var spawn_local: Vector3 = lay["spawn"]
	spawn_local.y = (lay.get("spawn_floor_actual", lay["spawn_floor"]) as float) + 1.15
	_cave_spawn = _cave_transform * spawn_local

## True inside the starter system's footprint: the anti-embed net stands
## down here (being under the heightfield is the POINT of a cave).
func cave_protects(x: float, z: float) -> bool:
	for cover: Array in _cave_cover:
		if (Vector2(x, z) - (cover[0] as Vector2)).length() < (cover[1] as float) + 3.0:
			return true
	return false

## Cut-stone material for ruins and the shrine.
##
## Every piece of masonry in the world used to share one StandardMaterial3D: a
## single albedo_color and a single roughness scalar, so no face responded to
## the low sun and two ruins were the same grey as each other. The shader lays
## courses of discrete blocks with recessed joints and per-block variation —
## procedural, no textures, same approach as the terrain and cave rock.
static func _masonry_material(tint: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/masonry.gdshader")
	mat.set_shader_parameter("stone_color", tint)
	return mat


func _scatter_ruins() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = WORLD_SEED
	var stone := _masonry_material(COL_STONE)
	var margin := 12.0
	var placed := 0
	while placed < RUIN_SITES:
		var x := rng.randf_range(-SIZE / 2.0 + margin, SIZE / 2.0 - margin)
		var z := rng.randf_range(-SIZE / 2.0 + margin, SIZE / 2.0 - margin)
		if Vector2(x, z).length() < SHRINE_CLEAR_RADIUS + 6.0:
			continue
		if cave_protects(x, z):
			continue  # Keep the starter cave's ground free of ruins.
		_build_ruin_site(rng, Vector3(x, 0, z), stone)
		placed += 1

func _build_ruin_site(rng: RandomNumberGenerator, at: Vector3, stone: ShaderMaterial) -> void:
	var site := Node3D.new()
	site.name = "Ruin"
	site.position = Vector3(at.x, 0, at.z)
	add_child(site)
	var kind := rng.randi_range(0, 2)
	match kind:
		0: # Broken colonnade: 2-5 columns in a rough line, some fallen.
			var count := rng.randi_range(2, 5)
			var dir := Vector2.from_angle(rng.randf_range(0.0, TAU))
			for i in count:
				var off := dir * (i * rng.randf_range(2.2, 3.0))
				_add_column(rng, site, Vector3(off.x, 0, off.y), stone)
		1: # Wall fragments: 2-4 chunks around a lost floor plan.
			var count := rng.randi_range(2, 4)
			for i in count:
				_add_wall(rng, site, Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4)), stone)
		2: # Rubble field.
			var count := rng.randi_range(5, 9)
			for i in count:
				_add_rubble(rng, site, Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3)), stone)

func _add_column(rng: RandomNumberGenerator, parent: Node3D, off: Vector3, stone: ShaderMaterial) -> void:
	var wx := parent.position.x + off.x
	var wz := parent.position.z + off.z
	var r := rng.randf_range(0.35, 0.55)
	var h := rng.randf_range(1.6, 5.5)
	# Derived from the piece's own position, NOT drawn from the placement
	# stream — even a single draw would advance it, so changing how a break is
	# shaped would still shift every ruin placed afterwards.
	var detail := RandomNumberGenerator.new()
	detail.seed = _detail_seed(wx, wz, 1)
	var mesh := _broken_column_mesh(detail, r, r * 0.9, h)
	var fallen := rng.randf() < 0.3
	var body := _solid(mesh, stone)
	if fallen:
		# Rotation is drawn BEFORE seating because a fallen column's footprint is
		# its length, not its radius — the draw order is unchanged, so the
		# placement stream is untouched.
		var rot := Vector3(PI / 2.0, rng.randf_range(0.0, TAU), 0)
		# The node origin must stay the piece CENTRE: the keep-out guard measures
		# global_position +/- a radius, so a base-anchored origin would let a
		# fallen column reach into the shrine clearing unnoticed. Shift the mesh
		# and its collider INSIDE the body instead of moving the body.
		var lie_down := Vector3(0.0, -h * 0.5, 0.0)
		_offset_children(body, lie_down)
		var fp := _world_polygon(_footprint_polygon(mesh, rot, lie_down), wx, wz)
		body.position = Vector3(off.x, _footprint_ground(fp).x + r, off.z)
		body.rotation = rot
	else:
		var rot := Vector3(rng.randf_range(-0.08, 0.08), 0, rng.randf_range(-0.08, 0.08))
		# The mesh is built from its base at y=0, so it is seated on the ground
		# rather than centred on it like the old CylinderMesh.
		var fp := _world_polygon(_footprint_polygon(mesh, rot), wx, wz)
		body.position = Vector3(off.x, _footprint_ground(fp).x - 0.15, off.z)
		body.rotation = rot
	parent.add_child(body)

func _add_wall(rng: RandomNumberGenerator, parent: Node3D, off: Vector3, stone: ShaderMaterial) -> void:
	var wx := parent.position.x + off.x
	var wz := parent.position.z + off.z
	var wall_size := Vector3(rng.randf_range(2.0, 5.0), rng.randf_range(1.0, 3.2), 0.45)
	var wall_detail := RandomNumberGenerator.new()
	wall_detail.seed = _detail_seed(wx, wz, 2)
	var mesh := _broken_wall_mesh(wall_detail, wall_size.x, wall_size.y, wall_size.z)
	# CONCAVE on purpose: a wall with collapsed steps and missing courses has
	# gaps, and one convex hull would fill them with invisible collision — the
	# player would be stopped by a hole they can see straight through.
	var body := _solid(mesh, stone, true)
	# Yaw is drawn before seating so the footprint is the one the wall really
	# covers — a 5 m wall turned across a grade is the worst centre-sample case.
	# No other draw sits between, so the placement stream is unchanged.
	var yaw := rng.randf_range(0.0, TAU)
	var fp := _world_polygon(_footprint_polygon(mesh, Vector3(0.0, yaw, 0.0)), wx, wz)
	# Built from its base at y=0, so seat it on the ground.
	body.position = Vector3(off.x, _footprint_ground(fp).x - 0.3, off.z)
	body.rotation.y = yaw
	parent.add_child(body)

func _add_rubble(rng: RandomNumberGenerator, parent: Node3D, off: Vector3, stone: ShaderMaterial) -> void:
	var wx := parent.position.x + off.x
	var wz := parent.position.z + off.z
	var s := rng.randf_range(0.3, 0.9)
	var chunk := Vector3(s, s * rng.randf_range(0.5, 1.0), s * rng.randf_range(0.6, 1.2))
	var rubble_detail := RandomNumberGenerator.new()
	rubble_detail.seed = _detail_seed(wx, wz, 3)
	var mesh := _rubble_chunk_mesh(rubble_detail, chunk)
	var body := _solid(mesh, stone)
	# Same reordering as the other two: rotation first so the footprint is the
	# rotated one, with no intervening draw, so the stream is unchanged.
	var rot := Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.0, TAU), rng.randf_range(-0.3, 0.3))
	var fp := _world_polygon(_footprint_polygon(mesh, rot), wx, wz)
	body.position = Vector3(off.x, _footprint_ground(fp).x + chunk.y * 0.25, off.z)
	body.rotation = rot
	parent.add_child(body)

## The horizontal half-extents a piece actually covers once rotated — the mesh
## AABB carried through its own basis, so a wall turned 90 degrees reports the
## footprint it really occupies rather than its unrotated one.
## Returned in BODY-LOCAL XZ as (min corner, extents) — not as half-extents about
## the origin. A generated mesh's bounding box is NOT centred on its own origin
## (measured: up to 94 mm off on the shipped seed), so treating the footprint as
## symmetric would sample a rectangle offset from the one the piece actually
## covers, and seat it from the wrong ground — the residual float this replaces.
## `child_offset` is any shift applied to the body's children INSIDE the body
## (see _offset_children). It must be carried through the rotation, not ignored:
## a fallen column is shifted (0, -h/2, 0) and then laid down by 90 degrees, so
## that purely VERTICAL offset becomes a horizontal displacement of up to half
## the column's length. Rotating the bare mesh AABB about the origin would then
## sample ground the piece does not stand on — measured as a 735 mm float.
## Returned as the TRUE footprint POLYGON in body-local XZ — the convex hull of
## the rotated box's eight corners, not that hull's enclosing rectangle. A 5 m
## wall turned 45 degrees has an enclosing rectangle roughly 3.9 m square, most
## of it ground the wall never covers; seating from the minimum of THAT
## rectangle sinks the piece by whatever its deepest empty corner reaches.
## Measured on the shipped seed: mean 83 mm too deep, max 641 mm, 95 of 182
## pieces over 50 mm — enough to swallow small rubble whole.
func _footprint_polygon(mesh: Mesh, rot: Vector3, child_offset := Vector3.ZERO) -> PackedVector2Array:
	var local := mesh.get_aabb()
	local.position += child_offset
	var basis := Basis.from_euler(rot)
	var pts := PackedVector2Array()
	for i in 8:
		var corner := local.position + Vector3(
			local.size.x * float(i & 1),
			local.size.y * float((i >> 1) & 1),
			local.size.z * float((i >> 2) & 1))
		var v := basis * corner
		pts.append(Vector2(v.x, v.z))
	var hull := Geometry2D.convex_hull(pts)
	# A hairline or edge-on projection collapses to a segment and would sample
	# almost nothing, silently reverting to the centre-sample behaviour this
	# replaces. Fall back to a small square about its own centre instead.
	if hull.size() < 3:
		var c := Vector2.ZERO
		for p: Vector2 in pts:
			c += p
		c /= float(maxi(1, pts.size()))
		return PackedVector2Array([
			c + Vector2(-0.1, -0.1), c + Vector2(0.1, -0.1),
			c + Vector2(0.1, 0.1), c + Vector2(-0.1, 0.1)])
	return hull

## The walkable surface under a piece's whole FOOTPRINT: (lowest, span).
##
## Two things here are deliberate. It samples `surface_height_at` — the baked
## grid that physics and the eye agree on — not the smooth `height_at` noise,
## per the contract stated on surface_height_at itself. And it reports the
## LOWEST point of the footprint, because seating there is what guarantees
## nothing floats: every other point of the footprint is at or above the seat,
## so a piece meets the ground on its low side and is buried on its high side.
## Measured on the shipped seed, 88% of ruin pieces stand on ground varying by
## more than 100 mm across their own footprint (mean 334 mm, max 2373 mm), so a
## single centre sample necessarily leaves one side of them in the air.
func _footprint_ground(poly: PackedVector2Array) -> Vector2:
	# The surface is linear only WITHIN a triangle, so its extremes over a convex
	# polygon sit at vertices of the polygon-versus-triangulation arrangement:
	# the polygon's own corners, the points where its EDGES cross a grid line or
	# a quad's split diagonal, and the grid vertices INSIDE it. Sampling all
	# three classes makes the seat exact rather than exact-to-a-tolerance —
	# omitting the diagonal crossings alone leaves a ~34 mm residual float.
	var lo := INF
	var hi := -INF
	for p: Vector2 in _polygon_samples(poly):
		var s := surface_height_at(p.x, p.y)
		if s <= NO_GROUND + 1.0:
			continue
		lo = minf(lo, s)
		hi = maxf(hi, s)
	if lo > hi:
		# Footprint entirely off-grid: fall back to the analytic field so an
		# edge piece still gets a finite seat rather than NO_GROUND.
		return Vector2(height_at(_centroid(poly).x, _centroid(poly).y), 0.0)
	return Vector2(lo, hi - lo)

## Body-local footprint polygon shifted onto its world position.
func _world_polygon(poly: PackedVector2Array, wx: float, wz: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in poly:
		out.append(Vector2(p.x + wx, p.y + wz))
	return out

func _centroid(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p: Vector2 in poly:
		c += p
	return c / float(maxi(1, poly.size()))

## Every candidate extreme of the terrain surface over a convex footprint.
##
## `surface_height_at` is linear only inside a single triangle, so the surface's
## min and max over a convex polygon are attained at vertices of the polygon's
## arrangement with the triangulation. Those are exactly three classes:
##   1. the polygon's own corners;
##   2. where its EDGES cross a grid line (x or z = k*step - half) or a quad's
##      split diagonal — the quads split along v00 → v11, which in world space
##      is the family `x - z = k*step`;
##   3. the grid VERTICES lying inside it.
## Class 2 is easy to forget and not optional: dropping the diagonal crossings
## alone leaves a measured ~34 mm residual float.
func _polygon_samples(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	if poly.is_empty():
		return out
	var step := SIZE / QUADS
	var half := SIZE / 2.0
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	for p: Vector2 in poly:
		out.append(p) # class 1
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.y)
		max_z = maxf(max_z, p.y)
	# class 2 — walk each edge and cut it with the three line families
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var d := b - a
		# vertical grid lines x = X
		if not is_zero_approx(d.x):
			for k in range(ceili((minf(a.x, b.x) + half) / step), floori((maxf(a.x, b.x) + half) / step) + 1):
				var t := (k * step - half - a.x) / d.x
				if t > 0.0 and t < 1.0:
					out.append(a + d * t)
		# horizontal grid lines z = Z
		if not is_zero_approx(d.y):
			for k in range(ceili((minf(a.y, b.y) + half) / step), floori((maxf(a.y, b.y) + half) / step) + 1):
				var t := (k * step - half - a.y) / d.y
				if t > 0.0 and t < 1.0:
					out.append(a + d * t)
		# split diagonals x - z = k*step
		var dd := d.x - d.y
		if not is_zero_approx(dd):
			var s0 := a.x - a.y
			var s1 := b.x - b.y
			for k in range(ceili(minf(s0, s1) / step), floori(maxf(s0, s1) / step) + 1):
				var t := (k * step - s0) / dd
				if t > 0.0 and t < 1.0:
					out.append(a + d * t)
	# class 3 — grid vertices inside the polygon
	for ix in range(ceili((min_x + half) / step), floori((max_x + half) / step) + 1):
		var gx := ix * step - half
		for iz in range(ceili((min_z + half) / step), floori((max_z + half) / step) + 1):
			var gz := iz * step - half
			var pt := Vector2(gx, gz)
			if Geometry2D.is_point_in_polygon(pt, poly):
				out.append(pt)
	return out

## A deterministic per-piece seed from world position, so mesh detail never
## consumes the placement stream (changing a break must not move the ruins).
func _detail_seed(wx: float, wz: float, salt: int) -> int:
	return WORLD_SEED * 1000003 + roundi(wx * 100.0) * 9176 + roundi(wz * 100.0) * 31 + salt


## Shifts a body's mesh/collision children, so the body origin can stay the
## conceptual centre while the geometry sits elsewhere.
func _offset_children(body: StaticBody3D, delta: Vector3) -> void:
	for child in body.get_children():
		if child is Node3D:
			(child as Node3D).position += delta


## A column with a SHEARED, JAGGED top rather than a flat cap. A clean cylinder
## reads as a pillar prop; stone that snapped reads as a ruin — and at the
## distance these are usually seen, the outline is all the eye gets, so the
## break matters more than any surface treatment could.
##
## Built as a radial ring whose per-segment top height falls away along one
## shear direction (the way a column gives out on one side) with per-segment
## jag on top of it, so no two breaks repeat.
func _broken_column_mesh(rng: RandomNumberGenerator, r_bottom: float, r_top: float, h: float) -> ArrayMesh:
	var segs := 12
	var shear_dir := rng.randf_range(0.0, TAU)
	var shear := rng.randf_range(0.10, 0.40) * h
	var jag := rng.randf_range(0.03, 0.14) * h
	var tops := PackedFloat32Array()
	for i in segs:
		var a := TAU * i / float(segs)
		# 0 on the standing side, 1 on the side that gave way.
		var lean := 0.5 - 0.5 * cos(a - shear_dir)
		tops.append(maxf(h * 0.25, h - shear * lean - rng.randf_range(0.0, jag)))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring_bottom: Array[Vector3] = []
	var ring_top: Array[Vector3] = []
	for i in segs:
		var a := TAU * i / float(segs)
		ring_bottom.append(Vector3(cos(a) * r_bottom, 0.0, sin(a) * r_bottom))
		ring_top.append(Vector3(cos(a) * r_top, tops[i], sin(a) * r_top))

	for i in segs:
		var j := (i + 1) % segs
		# Sides, wound CLOCKWISE so they face outward (see _add_tri).
		st.add_vertex(ring_bottom[i]); st.add_vertex(ring_top[j]); st.add_vertex(ring_top[i])
		st.add_vertex(ring_bottom[i]); st.add_vertex(ring_bottom[j]); st.add_vertex(ring_top[j])
		# Base cap, wound the other way so it faces down.
		st.add_vertex(Vector3.ZERO); st.add_vertex(ring_bottom[i]); st.add_vertex(ring_bottom[j])

	# The broken face itself: a fan to the mean break height, so the top is a
	# ragged surface rather than a lid.
	var mean_top := 0.0
	for t in tops:
		mean_top += t
	mean_top /= float(segs)
	var apex := Vector3(0.0, mean_top, 0.0)
	for i in segs:
		var j := (i + 1) % segs
		st.add_vertex(apex); st.add_vertex(ring_top[j]); st.add_vertex(ring_top[i])

	st.generate_normals()
	return st.commit()


## A wall fragment whose top edge has COLLAPSED — stepped and eroded, with the
## occasional missing tooth — instead of the clean rectangle a BoxMesh gives.
func _broken_wall_mesh(rng: RandomNumberGenerator, w: float, h: float, d: float) -> ArrayMesh:
	var cols := maxi(3, int(w / 0.55))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The wall falls away toward one end, so it reads as a structure that
	# collapsed rather than a fence that was trimmed.
	var fall_from_left := rng.randf() < 0.5
	var step := w / float(cols)
	for c in cols:
		var t := float(c) / float(cols - 1)
		var along := t if fall_from_left else 1.0 - t
		var col_h := h * (1.0 - 0.55 * along) - rng.randf_range(0.0, h * 0.18)
		col_h = maxf(col_h, h * 0.18)
		# An occasional gap where the courses have fallen out entirely.
		if c > 0 and c < cols - 1 and rng.randf() < 0.12:
			continue
		var x0 := -w / 2.0 + c * step
		var x1 := x0 + step
		_add_box(st, Vector3(x0, 0.0, -d / 2.0), Vector3(x1, col_h, d / 2.0))
	st.generate_normals()
	return st.commit()


## An irregular rubble chunk: a box whose corners are pulled about, so broken
## masonry does not read as a crate.
func _rubble_chunk_mesh(rng: RandomNumberGenerator, size: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var jitter := func() -> Vector3:
		return Vector3(
			rng.randf_range(-0.22, 0.22) * size.x,
			rng.randf_range(-0.22, 0.22) * size.y,
			rng.randf_range(-0.22, 0.22) * size.z)
	var lo := -size / 2.0
	var hi := size / 2.0
	var corners: Array[Vector3] = [
		Vector3(lo.x, lo.y, lo.z) + jitter.call(), Vector3(hi.x, lo.y, lo.z) + jitter.call(),
		Vector3(hi.x, lo.y, hi.z) + jitter.call(), Vector3(lo.x, lo.y, hi.z) + jitter.call(),
		Vector3(lo.x, hi.y, lo.z) + jitter.call(), Vector3(hi.x, hi.y, lo.z) + jitter.call(),
		Vector3(hi.x, hi.y, hi.z) + jitter.call(), Vector3(lo.x, hi.y, hi.z) + jitter.call(),
	]
	_append_box_faces(st, corners)
	st.generate_normals()
	return st.commit()


## Appends an axis-aligned box spanning `lo`..`hi` to `st`.
func _add_box(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	var c: Array[Vector3] = [
		Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z),
		Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
		Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z),
		Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z),
	]
	_append_box_faces(st, c)


## Clockwise faces shared by regular boxes and jittered rubble. Corner creation
## stays with each caller so the random draw order is unchanged.
func _append_box_faces(st: SurfaceTool, c: Array[Vector3]) -> void:
	var faces := [
		[0, 1, 2, 3], [7, 6, 5, 4], [4, 5, 1, 0],
		[6, 7, 3, 2], [5, 6, 2, 1], [7, 4, 0, 3],
	]
	for f: Array in faces:
		st.add_vertex(c[f[0]]); st.add_vertex(c[f[2]]); st.add_vertex(c[f[1]])
		st.add_vertex(c[f[0]]); st.add_vertex(c[f[3]]); st.add_vertex(c[f[2]])


## A mesh with a matching static collision body, so ruins are climbable cover
## rather than ghosts.
func _solid(mesh: Mesh, mat: Material, concave: bool = false) -> StaticBody3D:
	var body := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.set_surface_override_material(0, mat)
	body.add_child(mi)
	var shape := CollisionShape3D.new()
	# A convex hull is right for solid masonry; anything with real gaps needs a
	# trimesh or the holes become invisible walls.
	shape.shape = mesh.create_trimesh_shape() if concave else mesh.create_convex_shape()
	body.add_child(shape)
	return body

## Strew cosmetic ground cover between the landmarks, so the Ashfall Reach reads
## as a ruined, strewn place rather than bare terrain between monuments.
## Placement is delegated WHOLE to [FoliageGen]: deterministic from a fixed seed,
## keep-out aware, and horizontal-only by construction (a prop carries a look and
## nothing else), so the same world grows the same scrub every boot exactly as it
## raises the same ruins.
##
## Rendered as ONE MultiMesh per kind, with NO collision: hundreds of props cost
## a handful of draw calls, and a wanderer walks through scrub instead of being
## snagged on it. It also keeps foliage clear of the ruin structural scan — a
## MultiMeshInstance3D is not a scriptless Node3D.
func _scatter_foliage() -> void:
	var placements := FoliageGen.scatter({
		"seed": WORLD_SEED + FOLIAGE_SEED_OFFSET,
		"count": FOLIAGE_COUNT,
		"half_extent": SIZE / 2.0,
		"margin": FOLIAGE_MARGIN,
		"min_sep": FOLIAGE_MIN_SEP,
		"keep_outs": _foliage_keep_outs(),
		"height_sampler": surface_height_at,
		"density_field": _foliage_density_at,
		"kind_weights_field": _foliage_kind_weights_at,
	})
	var by_kind: Array = []
	for _slot in FoliageGen.KIND_COUNT:
		by_kind.append([])
	for placement: Dictionary in placements:
		var kind: int = placement["kind"]
		if FoliageGen.is_valid_kind(kind):
			(by_kind[kind] as Array).append(placement)
	for kind in FoliageGen.KIND_COUNT:
		var batch := by_kind[kind] as Array
		_build_foliage_batch(kind, batch)
		for placement: Dictionary in batch:
			_foliage.append(placement)
	_visible_foliage = _foliage.duplicate(true)


## Filter the original scatter, never redraw it: remaining ash cover keeps
## its stored position and traits, and opting out restores the exact baseline.
## Compacted instance IDs can change shader tint/wind phase in the preview.
func _refresh_foliage() -> void:
	_visible_foliage.clear()
	for kind in FoliageGen.KIND_COUNT:
		var instance := get_node_or_null("Foliage_%d" % kind) as MultiMeshInstance3D
		if instance == null:
			continue
		var poses: Array[Transform3D] = []
		var original_index := 0
		for placement: Dictionary in _foliage:
			if int(placement["kind"]) != kind:
				continue
			var pose: Transform3D = _foliage_poses[kind][original_index]
			original_index += 1
			if ground_plate_at(pose.origin.x, pose.origin.z) >= 0:
				continue
			poses.append(pose)
			_visible_foliage.append(placement.duplicate(true))
		instance.multimesh = CosmeticInstances.batch(instance.multimesh.mesh, poses)


## Every generated cosmetic prop, in baseline render order — a copy, so a caller can
## never disturb the generated world. Each entry is a [FoliageGen] placement
## (`kind`, `pos`, `yaw`, `scale`), with `pos.y` the height the prop was lifted
## to so it rests on the surface. Slab previews retain this deterministic scatter;
## [member visible_foliage_placements] reports the subset currently drawn.
func foliage_placements() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for placement: Dictionary in _foliage:
		out.append(placement.duplicate(true))
	return out


## Local ground-cover density in [0, 1] (#152): the low-frequency field carves
## thickets where it is high and genuinely bare clearings where its smoothstep
## band bottoms out; ELEVATION thins the high, open ground so growth gathers
## in the sheltered hollows; and steep ground thins further. Deterministic
## (an own seeded FastNoiseLite over world coordinates, plus the baked height
## grid) and pure of the scene tree, so "the same world every boot" holds for
## the composition too.
func _foliage_density_at(x: float, z: float) -> float:
	var h := surface_height_at(x, z)
	if h <= NO_GROUND:
		return 0.0
	var n01 := _foliage_density.get_noise_2d(x, z) * 0.5 + 0.5
	var d := smoothstep(FOLIAGE_BARE_BELOW, FOLIAGE_FULL_ABOVE, n01)
	var exposure := smoothstep(FOLIAGE_LOW_GROUND, FOLIAGE_HIGH_GROUND, h)
	d *= 1.0 - FOLIAGE_EXPOSURE_THIN * exposure
	d *= 1.0 - 0.65 * _foliage_slope01(x, z)
	d *= float(GroundRegions.foliage_for(_region_sites, x, z)[&"density"])
	return clampf(d, 0.0, 1.0)


## Terrain grade at (x, z) mapped to [0, 1]: 0 on the flat, 1 at or past
## FOLIAGE_STEEP_GRADE rise-over-run. Finite-differenced from the same baked
## surface the props stand on. A NO_GROUND neighbour (off the grid) reads as
## fully steep, so cover thins to nothing at the world's edges instead of
## crowding them.
func _foliage_slope01(x: float, z: float) -> float:
	var step := 1.0
	var hx0 := surface_height_at(x - step, z)
	var hx1 := surface_height_at(x + step, z)
	var hz0 := surface_height_at(x, z - step)
	var hz1 := surface_height_at(x, z + step)
	if hx0 <= NO_GROUND or hx1 <= NO_GROUND or hz0 <= NO_GROUND or hz1 <= NO_GROUND:
		return 1.0
	var gx := (hx1 - hx0) / (2.0 * step)
	var gz := (hz1 - hz0) / (2.0 * step)
	return clampf(sqrt(gx * gx + gz * gz) / FOLIAGE_STEEP_GRADE, 0.0, 1.0)


## Per-location kind weights (#152): scrub and grass favour flat sheltered
## ground; bone and rubble tolerate slopes, and debris gathers where its own
## pattern is high — where something HAPPENED — rather than evenly across the
## plain. The debris pattern reuses the density noise on a far-offset domain:
## an independent field with zero extra state. Always length-KIND_COUNT with a
## positive total, so the weighted draw never degenerates.
func _foliage_kind_weights_at(x: float, z: float) -> Array:
	var s := _foliage_slope01(x, z)
	var debris01 := _foliage_density.get_noise_2d(x + 512.0, z - 512.0) * 0.5 + 0.5
	var weights := [
		(1.0 - 0.75 * s) * (0.6 + 0.8 * (1.0 - debris01)), # ASH_SHRUB — flats, clear of debris fields
		1.0 - 0.55 * s,                                    # DEAD_GRASS — broad, thinning on grades
		0.2 + 0.9 * debris01,                              # BONE_PILE — where something happened
		0.25 + 0.75 * s + 0.5 * debris01,                  # RUBBLE — slopes and debris fields
	]
	var profile: Array = GroundRegions.foliage_for(_region_sites, x, z)[&"kinds"]
	for kind in FoliageGen.KIND_COUNT:
		weights[kind] *= float(profile[kind])
	return weights


## Every circle foliage must stay out of: the shrine clearing, each ruin site's
## immediate footprint, and the starter cave's cover discs padded EXACTLY as
## [method cave_protects] pads them — so scenery never buries a landmark, and
## never grows over the cave mouth.
func _foliage_keep_outs() -> Array:
	var circles: Array = [[Vector2.ZERO, SHRINE_CLEAR_RADIUS + 2.0]]
	for child in get_children():
		# Ruin sites are the scriptless native Node3Ds (Godot uniquifies their
		# duplicate names by CLASS), so match structurally — the same rule the
		# world regression test uses to find them.
		if child.get_class() != "Node3D" or child.get_script() != null:
			continue
		if str(child.name) == "WardensShrine":
			continue
		var site := child as Node3D
		circles.append([Vector2(site.position.x, site.position.z), FOLIAGE_RUIN_CLEARANCE])
	for cover: Array in _cave_cover:
		circles.append([cover[0] as Vector2, (cover[1] as float) + 3.0])
	return circles


## One MultiMesh holding every prop of `kind`, instanced at its placement.
func _build_foliage_batch(kind: int, items: Array) -> void:
	if items.is_empty():
		return
	var mesh := _foliage_mesh(kind)
	var poses := CosmeticInstances.transforms(mesh, items)
	_foliage_poses[kind] = poses
	var mm := CosmeticInstances.batch(mesh, poses)
	for i in items.size():
		# Keep the record in step with rendered placement; headless MultiMesh
		# readback cannot supply these positions.
		items[i]["pos"] = poses[i].origin
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Foliage_%d" % kind
	mmi.multimesh = mm
	mmi.material_override = _foliage_material(kind)
	add_child(mmi)


## The look of each cosmetic kind, delegated WHOLE to [FoliageArt] — the same
## split this file already makes for placement, where [FoliageGen] owns where a
## prop goes and this file only assembles the result.
##
## These used to be engine primitives in flat single colours (a sphere shrub, a
## box rubble pile), which the quality bar names as placeholder art (#146,
## #123). They are now generated cutout cards and jittered debris clusters.
## Prop meshes stay centred on their own origin, so the AABB-based ground lift
## in [method _build_foliage_batch] is unchanged.
func _foliage_mesh(kind: int) -> Mesh:
	return FoliageArt.mesh_for(kind)


## The generated material for a cosmetic kind: a cutout albedo texture, a
## per-instance tint band and (for vegetation) wind. See [FoliageArt].
func _foliage_material(kind: int) -> Material:
	return FoliageArt.material_for(kind)


func _build_shrine() -> void:
	var shrine := Node3D.new()
	shrine.name = "WardensShrine"
	add_child(shrine)
	var rng := RandomNumberGenerator.new()
	rng.seed = WORLD_SEED + 7
	var stone := _masonry_material(COL_STONE.lightened(0.08))

	# A monolith is one stone, so its material lays no courses across it.
	var monolith := _masonry_material(COL_STONE.lightened(0.08))
	monolith.set_shader_parameter("course_height", 50.0)
	monolith.set_shader_parameter("block_length", 50.0)
	monolith.set_shader_parameter("joint_width", 0.0005)

	# Ring of seven monoliths facing the flame.
	for i in 7:
		var angle := TAU * i / 7.0
		var pos := Vector3(cos(angle) * 6.0, 0, sin(angle) * 6.0)
		var size := Vector3(0.9, rng.randf_range(2.6, 3.4), 0.5)
		var mesh := WornRock.build(size, WORLD_SEED * 7 + i, Vector3.ZERO, 1.0, true)
		var body := _solid(mesh, monolith)
		# Yaw is geometric, not drawn, so computing it before seating leaves the
		# rng stream untouched. The ±0.05 rad tilt is too small to move a
		# footprint and is applied after, as before.
		var yaw := -angle + PI / 2.0
		var fp := _world_polygon(_footprint_polygon(mesh, Vector3(0.0, yaw, 0.0)), pos.x, pos.z)
		var seat := _footprint_ground(fp)
		body.position = Vector3(pos.x, seat.x + size.y / 2.0 - 0.2, pos.z)
		body.rotation.y = yaw
		body.rotation.x = rng.randf_range(-0.05, 0.05)
		shrine.add_child(body)

	# Pedestal and the ember flame. One seat for the whole assembly (pedestal,
	# flame, light, interact handle) so they keep their fixed relative offsets;
	# it is the pedestal's own footprint that decides it.
	# The mesh is built FIRST so the footprint is derived from it rather than
	# hand-copied: a literal here would silently drift from the hearth's foot and
	# reintroduce, for the pedestal alone, the very defect this seating fixes.
	var pedestal_mesh := ShrineArt.hearth()
	var pedestal_fp := _world_polygon(_footprint_polygon(pedestal_mesh, Vector3.ZERO), 0.0, 0.0)
	var ground := _footprint_ground(pedestal_fp).x
	var pedestal := _solid(pedestal_mesh, stone)
	pedestal.position = Vector3(0, ground + 0.5, 0)
	shrine.add_child(pedestal)

	_brazier_mesh = MeshInstance3D.new()
	_brazier_mesh.mesh = ShrineArt.fire(WORLD_SEED)
	# Fire gives light; it must not shade the bowl from the lamp just above it.
	_brazier_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ember := StandardMaterial3D.new()
	ember.albedo_color = COL_EMBER
	ember.emission_enabled = true
	ember.emission = COL_EMBER
	ember.emission_energy_multiplier = 1.8
	_brazier_mesh.set_surface_override_material(0, ember)
	_brazier_mesh.position = Vector3(0, ground + 0.8, 0)
	shrine.add_child(_brazier_mesh)

	_brazier_light = OmniLight3D.new()
	_brazier_light.light_color = COL_EMBER
	_brazier_light.omni_range = 22.0
	_brazier_light.light_energy = 2.2
	_brazier_light.shadow_enabled = true
	_brazier_light.position = Vector3(0, ground + 1.8, 0)
	shrine.add_child(_brazier_light)

	# The shrine is the wanderer's first respawn point: attune it and the Reach
	# returns you here when you fall. A wide, lenient reach — it is a landmark
	# you stand at, not a fiddly prop you must line up on. main.gd wires the
	# effect so the world stays free of Player knowledge.
	_shrine_interactable = Interactable.new()
	_shrine_interactable.name = "ShrineInteract"
	_shrine_interactable.prompt = "Attune to the Wardens' Shrine"
	_shrine_interactable.interact_range = 6.0
	_shrine_interactable.facing_min = -0.35
	_shrine_interactable.position = Vector3(0, ground + 1.0, 0)
	shrine.add_child(_shrine_interactable)


## The shrine's interaction handle — main.gd connects `interacted` to attunement.
func shrine_interactable() -> Interactable:
	return _shrine_interactable


## A standable spot at the foot of the shrine to wake at once attuned; respawn
## faces the flame (Player.face_toward(ZERO)), so you come to looking at it.
func shrine_respawn_point() -> Vector3:
	# The walkable surface, not the smooth field: the wanderer is a body that
	# collides with the terrain MESH, so waking from the analytic height put
	# them a few centimetres inside it or above it.
	var s := walkable_height_at(0, 5.0)
	if s <= NO_GROUND + 1.0:
		s = height_at(0, 5.0)
	return Vector3(0, s + 0.1, 5.0)
