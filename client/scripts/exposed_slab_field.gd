class_name ExposedSlabField
extends RefCounted
## Pure CPU representation of the exposed-stone slab field.
##
## The arithmetic in this first slice matches the shipping terrain shader for
## the current world: one 3×3 jittered-cell ownership search, the same
## three-octave drift field, the same named-substance bands, and the same
## discrete slab decision. Every random number comes from one whole-number hash,
## so a graphics card and this script agree bit for bit, and every mix step is
## rounded back to binary32, matching the shader's precision instead of
## GDScript's float64.

const PLATE_SCALE := 0.85
const DRIFT_SCALE := 0.055
const ASH_CONTACT := 0.035
const EXPOSED_THRESHOLD := 0.47
const EXPOSURE_WIDTH_MAX := 0.25
## The terrain shader's `rock_slope` default: above this slope (1 = vertical) a face
## is treated as scoured rock, ash or no ash.
const ROCK_SLOPE := 0.34
## How far the drift field tilts that threshold either way: the shader's
## `(drift - 0.5) * 0.22`, named so the parity test can build its pinned shader
## text from the same number the mirror computes with.
const DRIFT_TILT := 0.22
## Stone kinds follow a broad field of this frequency, in cells, plus this much
## of each slab's own hash, so neighbours are mostly the same stone.
const BED_SCALE := 0.13
const BED_JITTER := 0.16
## A fragment searches 3×3 cells around itself. Relative to one possible owner,
## that admits competitors two lattice cells away: a 5×5 window, minus itself.
const MAX_VERTICES_PER_POLYGON := 24
## `candidate_identities(1409, 220.0)` spans cell -95 through 94 on each axis:
## 190² candidates, including the one-cell halo reachable at each world edge.
const MAX_CANDIDATES_220M := 36_100

const CANDIDATE_HALO := 1
const CLIP_RADIUS := 2.0
const CLIP_EPSILON := 0.0000001

## Jittered cell sites, memoised per identity: a site is asked for by every
## fragment-style sample in its 3×3 window, by every neighbour clip in
## `polygon_for`, and once by `site_for`, so a 36,100-cell world would otherwise
## recompute each of its two hashes some sixteen times over.
var _centres := {}
## The four corner values of each noise cell. One cell of the broad drift spans
## many slabs, and its hashes were most of the cost of raised stone. A hash is a
## 24-bit fraction, so binary32 holds it exactly.
var _noise_corners: Dictionary[Vector3i, Vector4] = {}
const NO_CORNERS := Vector4(-1.0, -1.0, -1.0, -1.0)


## Resolve the field at one world-space XZ point. `region_context.rock_mix`
## carries the slope-aware exposed-rock term that the terrain shader receives.
## `region_context.exposure_width` carries that rendered sample's effective
## `fwidth`-expanded transition, clamped to the shader's 0.035..0.25 range.
## Static geometry uses the 0.035 default so its topology is camera-independent;
## a rendered parity probe supplies the measured footprint explicitly.
## `region_context.drift`, when present, is the caller's own `ground_drift()` of
## this point, so a caller forming `rock_mix` need not pay its 12 hashes twice.
func sample(world_seed: int, world_xz: Vector2, region_context: Dictionary) -> Dictionary:
	var id := _plate_id(world_xz * PLATE_SCALE)
	var drift := float(region_context[&"drift"]) if region_context.has(&"drift") \
		else _stone_drift(world_xz, DRIFT_SCALE)
	var rock_mix := _f32(clampf(
		float(region_context.get(&"rock_mix", 0.0)), 0.0, 1.0))
	var exposure_width := _f32(clampf(
		float(region_context.get(&"exposure_width", ASH_CONTACT)),
		ASH_CONTACT,
		EXPOSURE_WIDTH_MAX))
	var threshold := float(region_context.get(&"exposed_threshold", EXPOSED_THRESHOLD))
	var is_slab := is_slab_identity(Vector3i(world_seed, id.x, id.y))
	return {
		&"world_seed": world_seed,
		&"id": id,
		&"identity": Vector3i(world_seed, id.x, id.y),
		&"substance": _substance(id),
		&"drift": drift,
		&"exposure_width": exposure_width,
		&"exposed": is_slab and is_exposed(drift, rock_mix, threshold, exposure_width),
	}


## Exposure only, for geometry that already knows whether the cell is stone.
## Keep the same binary32 transition as the shader and the full sample.
func is_exposed(drift: float, rock_mix: float, threshold: float, width := ASH_CONTACT) -> bool:
	var w := _f32(width)
	var sheet := _smoothstep_f32(-w, w, _f32(drift - _f32(threshold)))
	return _f32(sheet + rock_mix) >= 0.5


## The bounded, row-major identities whose cells can meet a square world
## centred on the origin. Identities are value types: enumerating candidates
## creates no Node, mesh, material, or draw call per plate.
func candidate_identities(world_seed: int, world_size: float) -> Array[Vector3i]:
	var identities: Array[Vector3i] = []
	if not is_finite(world_size) or world_size <= 0.0:
		return identities
	var half_uv := world_size * 0.5 * PLATE_SCALE
	var minimum := floori(-half_uv) - CANDIDATE_HALO
	var maximum := floori(half_uv) + CANDIDATE_HALO
	identities.resize((maximum - minimum + 1) * (maximum - minimum + 1))
	var index := 0
	for y in range(minimum, maximum + 1):
		for x in range(minimum, maximum + 1):
			identities[index] = Vector3i(world_seed, x, y)
			index += 1
	return identities


## Exact jittered-cell Voronoi polygon for one seeded identity, in world XZ
## metres and counter-clockwise winding. The current shader partition is based
## on world coordinates rather than a seed offset, so the seed namespaces the
## identity without moving its geometry.
func polygon_for(identity: Vector3i) -> PackedVector2Array:
	var id := Vector2i(identity.y, identity.z)
	var own_centre := _centre(id)
	var polygon := PackedVector2Array([
		own_centre + Vector2(-CLIP_RADIUS, -CLIP_RADIUS),
		own_centre + Vector2(CLIP_RADIUS, -CLIP_RADIUS),
		own_centre + Vector2(CLIP_RADIUS, CLIP_RADIUS),
		own_centre + Vector2(-CLIP_RADIUS, CLIP_RADIUS),
	])
	var reach := 2.0 * CLIP_RADIUS * CLIP_RADIUS
	for j in range(-2, 3):
		for i in range(-2, 3):
			if i == 0 and j == 0:
				continue
			var other_centre := _centre(id + Vector2i(i, j))
			# A neighbour whose bisector lies beyond the farthest corner cuts nothing.
			if own_centre.distance_squared_to(other_centre) > 4.0 * reach:
				continue
			polygon = _clip_to_bisector(polygon, own_centre, other_centre)
			reach = 0.0
			for corner in polygon:
				reach = maxf(reach, own_centre.distance_squared_to(corner))
	var world_polygon := PackedVector2Array()
	world_polygon.resize(polygon.size())
	for index in polygon.size():
		world_polygon[index] = polygon[index] / PLATE_SCALE
	return world_polygon



## Whether one seeded identity carries stone at all — the shader's
## `terrain_is_slab` pick, resolved from the
## cell id alone. Geometry asks this before spending a full `sample()` on a cell:
## a cell that is not a slab has no top or lip whatever the ash sheet does.
func is_slab_identity(identity: Vector3i) -> bool:
	var id := block_of(Vector2i(identity.y, identity.z))
	return cell_hash(id, 19) >= 0.60


## The jittered site one seeded identity's cell is measured from, in world XZ
## metres. It lies inside its own Voronoi cell by construction, so it is the one
## point whose owner is known without a search.
func site_for(identity: Vector3i) -> Vector2:
	return _centre(Vector2i(identity.y, identity.z)) / PLATE_SCALE


## The cell that owns one world XZ point.
func cell_at(world_xz: Vector2) -> Vector2i:
	return _plate_id(world_xz * PLATE_SCALE)


## The shader's broad drift field at one world XZ point — the same three-octave
## value noise `sample()` folds into its exposure decision, exposed so a caller
## can build the region context that decision takes.
func ground_drift(world_xz: Vector2) -> float:
	return _stone_drift(world_xz, DRIFT_SCALE)


## The terrain shader's slope-aware bare-rock term on the stone path, mirrored
## in binary32: `smoothstep(-aw, aw, slope + (drift - 0.5) * 0.22 - rock_slope)`
## with `aw` the ash contact width. `slope` is `1 - normal.y` of the flat-shaded
## terrain triangle, which is what the shader's `world_normal` carries, so static
## geometry sampling the same triangle normal receives the same answer the
## fragment does. The contact width defaults to the shader's `ash_contact`;
## a rendered probe may pass its measured `fwidth`-expanded width instead, and a
## material that overrides the `rock_slope` uniform passes its value.
func rock_mix_for(slope: float, drift: float, contact_width: float = ASH_CONTACT,
		rock_slope: float = ROCK_SLOPE) -> float:
	var aw := _f32(clampf(contact_width, ASH_CONTACT, EXPOSURE_WIDTH_MAX))
	var ash_edge := _f32(_f32(_f32(clampf(slope, 0.0, 1.0))
		+ _f32(_f32(drift - 0.5) * DRIFT_TILT)) - rock_slope)
	return _smoothstep_f32(-aw, aw, ash_edge)



func _plate_id(uv: Vector2) -> Vector2i:
	var base := Vector2i(floori(uv.x), floori(uv.y))
	var nearest := base
	var nearest_distance := INF
	for j in range(-1, 2):
		for i in range(-1, 2):
			var cell := base + Vector2i(i, j)
			var centre := _centre(cell)
			var distance := uv.distance_to(centre)
			if distance < nearest_distance:
				nearest_distance = distance
				nearest = cell
	return nearest


## Keep the part of `polygon` on the inner side of the line through `point` whose
## outward direction is `outside` — Sutherland–Hodgman against one half-plane.
## A vertex within `inside_epsilon` of the line counts as inside; consecutive
## output points closer than `weld` are one point. The one clipper the slab
## field and the slab geometry share: the field clips cells to bisectors at its
## own float precision, the geometry clips polygons to terrain cells with a
## coarser weld, and neither carries a second copy of the algorithm.
static func clip_half_plane(polygon: PackedVector2Array, point: Vector2, outside: Vector2,
		inside_epsilon: float, weld: float) -> PackedVector2Array:
	if _keeps_every_corner(polygon, point, outside, inside_epsilon, weld):
		return polygon
	var clipped := PackedVector2Array()
	if polygon.is_empty():
		return clipped
	var previous := polygon[polygon.size() - 1]
	var previous_distance := (previous - point).dot(outside)
	var previous_inside := previous_distance <= inside_epsilon
	for current in polygon:
		var current_distance := (current - point).dot(outside)
		var current_inside := current_distance <= inside_epsilon
		if current_inside != previous_inside:
			var denominator := previous_distance - current_distance
			if absf(denominator) > inside_epsilon:
				_append_distinct(
					clipped, previous.lerp(current, previous_distance / denominator), weld)
		if current_inside:
			_append_distinct(clipped, current, weld)
		previous = current
		previous_distance = current_distance
		previous_inside = current_inside
	if clipped.size() > 1 \
			and clipped[0].distance_squared_to(clipped[clipped.size() - 1]) <= weld * weld:
		clipped.remove_at(clipped.size() - 1)
	return clipped


## True when one clip would hand back the same polygon: every corner is inside and
## no two neighbours would weld into one point. Most clips end here, and the full
## pass then only copies the corners one by one.
static func _keeps_every_corner(polygon: PackedVector2Array, point: Vector2, outside: Vector2,
		inside_epsilon: float, weld: float) -> bool:
	if polygon.is_empty():
		return false
	var previous := polygon[polygon.size() - 1]
	var reach := weld * weld
	for current in polygon:
		if (current - point).dot(outside) > inside_epsilon \
				or current.distance_squared_to(previous) <= reach:
			return false
		previous = current
	return true


func _clip_to_bisector(
		polygon: PackedVector2Array,
		own_centre: Vector2,
		other_centre: Vector2) -> PackedVector2Array:
	return clip_half_plane(
		polygon, (own_centre + other_centre) * 0.5, other_centre - own_centre,
		CLIP_EPSILON, CLIP_EPSILON)


static func _append_distinct(points: PackedVector2Array, point: Vector2, weld: float) -> void:
	if points.is_empty() \
			or points[points.size() - 1].distance_squared_to(point) > weld * weld:
		points.append(point)


func _centre(id: Vector2i) -> Vector2:
	if _centres.has(id):
		return _centres[id]
	var cell := Vector2(id)
	var jitter := Vector2(
		cell_hash(id, 0),
		cell_hash(id, 7))
	var centre := cell + Vector2(0.15, 0.15) + 0.7 * jitter
	_centres[id] = centre
	return centre


## The block one cell belongs to — the shader's `terrain_slab_block`. Cells join
## into blocks of one, two or four that share a stone, a slab pick and a thickness.
func block_of(id: Vector2i) -> Vector2i:
	var q := Vector2i(floori(id.x * 0.5), floori(id.y * 0.5))
	var h := cell_hash(q, 31)
	if h < 0.30:
		return q * 2
	if h < 0.55:
		return Vector2i(q.x * 2, id.y)
	if h < 0.80:
		return Vector2i(id.x, q.y * 2)
	return id


func _substance(cell_id: Vector2i) -> StringName:
	var id := block_of(cell_id)
	var own := cell_hash(id, 3)
	var pick := clampf(_f32(_stone_bed(id) + _f32((own - 0.5) * BED_JITTER)), 0.0, 1.0)
	if pick < 0.38:
		return &"rock"
	if pick < 0.66:
		return &"basalt"
	if pick < 0.86:
		return &"ferric"
	return &"pale"


## The broad field stone kinds follow — the shader's `terrain_stone_bed`.
func _stone_bed(id: Vector2i) -> float:
	return _cell_noise(Vector2(id) * BED_SCALE, 23)


## The shader's `terrain_stone_drift`.
func _stone_drift(world_xz: Vector2, scale: float) -> float:
	var p := world_xz * scale
	var amplitude := 0.5
	var total := 0.0
	for _octave in 3:
		total = _f32(total + _f32(amplitude * _cell_noise(p, 43)))
		p *= 2.03
		amplitude = _f32(amplitude * 0.5)
	return total


func _cell_noise(p: Vector2, salt: int) -> float:
	var cell := p.floor()
	var fraction := p - cell
	var blend := fraction * fraction * (Vector2.ONE * 3.0 - fraction * 2.0)
	var id := Vector3i(int(cell.x), int(cell.y), salt)
	var corners: Vector4 = _noise_corners.get(id, NO_CORNERS)
	if corners == NO_CORNERS:
		var at := Vector2i(id.x, id.y)
		corners = Vector4(cell_hash(at, salt), cell_hash(at + Vector2i(1, 0), salt),
			cell_hash(at + Vector2i(0, 1), salt), cell_hash(at + Vector2i(1, 1), salt))
		_noise_corners[id] = corners
	# Both rows at once. Each vector operation rounds to binary32 by itself, as
	# the shader does, so this equals two calls of _lerp_f32.
	var near := Vector2(corners.x, corners.z)
	var rows := near + (Vector2(corners.y, corners.w) - near) * blend.x
	return _lerp_f32(rows.x, rows.y, blend.y)


## One cell's random number in [0, 1) — the shader's `terrain_cell_hash`: 32-bit
## whole-number steps, so no rounding differs between a graphics card and here.
static func cell_hash(id: Vector2i, salt: int) -> float:
	var h := ((id.x * 73856093) ^ (id.y * 19349663) ^ (salt * 83492791)) & 0xffffffff
	h ^= h >> 16
	h = (h * 0x7feb352d) & 0xffffffff
	h ^= h >> 15
	h = (h * 0x846ca68b) & 0xffffffff
	h ^= h >> 16
	return float(h >> 8) / 16777216.0


func _lerp_f32(from: float, to: float, weight: float) -> float:
	var delta := _f32(to - from)
	return _f32(from + _f32(delta * weight))


func _smoothstep_f32(from: float, to: float, value: float) -> float:
	var weight := _f32(_f32(value - from) / _f32(to - from))
	weight = _f32(clampf(weight, 0.0, 1.0))
	return _f32(_f32(weight * weight) * _f32(3.0 - _f32(2.0 * weight)))


## Standard Godot vectors store binary32 components. Round-tripping one scalar
## through a component makes every mirrored shader scalar operation explicit
## without allocating a PackedFloat32Array for each of millions of hash calls.
func _f32(value: float) -> float:
	return Vector2(value, 0.0).x
