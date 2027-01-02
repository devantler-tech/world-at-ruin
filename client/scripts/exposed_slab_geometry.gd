class_name ExposedSlabGeometry
extends RefCounted
## Batched raised tops and closed lip faces for the exposed-stone slab
## field (#547, ADR 0001).
##
## The terrain shader paints the slabs; this gives them THICKNESS. Every slab the
## deterministic [ExposedSlabField] decides is stone AND exposed contributes a
## top polygon lifted a few centimetres above the walkable ground and a ring of
## side faces that close the lip and bury their lower edge in the ash. All of it
## is packed into ONE static `ArrayMesh` surface that shares the terrain's own
## `ShaderMaterial`: the shader derives plate identity, substance and exposure
## from world position, so a lifted top renders as the same slab the ground
## beneath it would have — no per-slab node, material or draw call exists.
##
## Tops conform to the ground EXACTLY rather than approximately. The walkable
## terrain is piecewise linear — one plane per terrain triangle, creased along
## every grid line and every quad diagonal — and a slab (about 1.2 m) is smaller
## than a terrain quad (1.72 m), so a polygon routinely straddles a crease. A
## single fan over the polygon would then sit above the ground on one side of
## the crease and dip into it on the other. So each polygon is first split by the
## grid lines and diagonals it crosses; every piece lies inside one terrain
## triangle, where the ground is one plane, and lifting each vertex by the slab's
## thickness lifts the whole piece by exactly that much. Side strips are split
## at the same crossings so their bottom edge follows the ground rather than
## cutting a chord through it.
##
## With `WAR_GROUND_PLATES=0` nothing here runs. Even with raised stone the
## base terrain, its collision, world height, cave and foliage placement are
## untouched, because this only ADDS an overlay above the ground. `WorldGen`
## builds the tops' collision from this very mesh and reads their heights back
## from the footprints [method build] returns (#548).

## Thickness range of a slab lip, metres. The lower bound is what a standing
## player reads as a step in stone rather than a paint edge at walking distance;
## the upper bound keeps the tallest lip a step a walker takes in stride — it is
## what `WorldGen.ground_plates_step_height` sizes the player's step from.
const MIN_THICKNESS := 0.06
const MAX_THICKNESS := 0.14
## How far below the ground a side face reaches, metres. The bottom edge is
## buried, so the seam where stone meets ash is the ground's own contact line and
## never an open gap under the lip.
const SKIRT := 0.10
## Polygons are clipped this far inside the terrain square so every generated
## vertex has real ground under it: `surface_height_at` answers NO_GROUND on the
## far side of the last row of vertices.
const WORLD_INSET := 0.001
## Share of a slab's polygon corners that must ALSO be exposed before it is lifted,
## on top of its site. The shader decides exposure per fragment, so the ash sheet's
## contact routinely crosses a 1.2 m slab, and a slab lifted with ash still painted
## over most of its top reads as a raised drift rather than stone. Judged on the
## close-range frames in `docs/evidence/issue-547-ground-plate-geometry/`: at 1.0
## (every corner exposed) 439 slabs lift and read as sparse random tiles, at 0.0
## (site only) 5,424 lift and the mid-field starts to pave, at 0.5 about 3,400
## lift and the slope reads as scattered broken slabs. Halfway is the decision.
const MIN_EXPOSED_CORNER_SHARE := 0.5
## Explicit triangle bound per built slab for the 220 m world. A polygon has at
## most 24 vertices and a 1.2 m slab meets at most a 3×3 block of 1.72 m cells,
## each split by its diagonal — 18 planar pieces of a convex polygon are at most
## 18 + 24 - 2 fan triangles, and the side ring is at most two triangles per
## sub-segment over the same crossings. 200 is that bound rounded up; `build()`
## reports the measured maximum so a regression is a number, not a feeling.
const MAX_TRIANGLES_PER_SLAB := 200
## Half-plane classification tolerance, in metres. Kept tiny so a piece never
## strays measurably across a terrain crease.
const EPS := 0.0000001
## Two points closer than this are ONE point, in metres. `Vector2` is single
## precision, so two clip intersections that meet at a grid corner land up to a
## few float32 ulps apart — about 1e-7 m near the origin, ~1e-5 m at the world
## edge — and a fan over such a pair emits a zero-area triangle. A tenth of a
## millimetre is far above that noise and far below anything a frame can show.
const WELD := 0.0001
## Fan triangles and side strips thinner than this are dropped rather than
## emitted; the test asserts nothing thinner reaches the mesh.
const MIN_TRIANGLE_AREA := 0.00000001


## Build the overlay for one world.
##
## `field` decides which cells are stone and exposed; `height`, `normal` and
## `color` are the ground's own samplers — `WorldGen.surface_height_at`,
## `_rendered_normal_at` and `rendered_ground_color_at` — so the top carries the
## exact vertex colour and light direction the shader receives beneath it. `keep_out(x, z)` excludes
## a slab whose site it claims (the starter cave's hull padding, where a lifted
## top would poke through the massif's doorway).
##
## Returns the mesh, its ordered collision faces, stats and tops. The mesh
## is null when no slab qualified. The stats always report every count the
## acceptance criteria name, so a caller can tell an empty world from a broken
## build. `tops` holds one `{"polygon", "thickness"}` record per built slab —
## the clipped footprint and the lift that went into the mesh — so the world can
## answer "how high is the walkable surface here" from the same numbers the
## geometry was made of (#548).
## `vertices` counts the indexed mesh's distinct vertices, `triangles` its faces.
func build(field: ExposedSlabField, world_seed: int, world_size: float, quads: int,
		height: Callable, normal: Callable, color: Callable, keep_out: Callable,
		stone_profile: Callable = Callable()) -> Dictionary:
	var stats := {
		&"candidates": 0,
		&"slabs": 0,
		&"exposed": 0,
		&"partial": 0,
		&"kept_out": 0,
		&"built": 0,
		&"vertices": 0,
		&"triangles": 0,
		&"surfaces": 0,
		&"max_triangles_per_slab": 0,
		&"nearest_built_site": Vector3.ZERO,
	}
	if field == null or not is_finite(world_size) or world_size <= 0.0 or quads <= 0 \
			or not height.is_valid() or not normal.is_valid() or not color.is_valid():
		return {&"mesh": null, &"faces": PackedVector3Array(), &"stats": stats, &"tops": []}
	var half := world_size * 0.5
	var step := world_size / float(quads)
	var identities := field.candidate_identities(world_seed, world_size)
	stats[&"candidates"] = identities.size()

	var surface := SlabSurface.new()
	var triangles := 0
	var tops: Array[Dictionary] = []
	var nearest_distance := INF
	# Decide every slab before building any: a lip is only drawn where the cell on
	# its far side is not a lifted part of the same block.
	var lifted := {}
	for identity in identities:
		if not field.is_slab_identity(identity):
			continue
		stats[&"slabs"] += 1
		var site := field.site_for(identity)
		if absf(site.x) > half - WORLD_INSET or absf(site.y) > half - WORLD_INSET:
			continue
		if not _exposed_at(field, site, normal, stone_profile):
			continue
		var polygon := field.polygon_for(identity)
		if polygon.size() < 3:
			continue
		# The shader decides exposure per fragment, so a slab whose ash sheet ends
		# halfway across it is stone on one side and ash on the other. A lifted top
		# there would be a raised ash lump. Only a slab exposed at its site AND at
		# enough of its corners is lifted; the count stops as soon as the verdict
		# is settled either way.
		var needed := ceili(MIN_EXPOSED_CORNER_SHARE * float(polygon.size()) - EPS)
		var exposed_corners := 0
		for index in polygon.size():
			if exposed_corners >= needed or exposed_corners + polygon.size() - index < needed:
				break
			var corner := polygon[index]
			var probe := Vector2(clampf(corner.x, -half, half), clampf(corner.y, -half, half))
			# A corner may belong to a neighbour. Reject bare cells before
			# evaluating the three noise octaves, as we do for the site.
			var owner := field.cell_at(probe)
			if field.is_slab_identity(Vector3i(world_seed, owner.x, owner.y)) \
					and _exposed_at(field, probe, normal, stone_profile):
				exposed_corners += 1
		if exposed_corners < needed:
			stats[&"partial"] += 1
			continue
		stats[&"exposed"] += 1
		if keep_out.is_valid() and bool(keep_out.call(site.x, site.y)):
			stats[&"kept_out"] += 1
			continue
		var inset := half - WORLD_INSET
		polygon = _clip_rect(polygon, Vector2(-inset, -inset), Vector2(inset, inset))
		if polygon.size() < 3:
			continue
		lifted[Vector2i(identity.y, identity.z)] = polygon
	for cell: Vector2i in lifted:
		var identity := Vector3i(world_seed, cell.x, cell.y)
		var site := field.site_for(identity)
		var polygon: PackedVector2Array = lifted[cell]
		# Cells of one block share a thickness, so their tops meet flush.
		var block := field.block_of(Vector2i(identity.y, identity.z))
		var thickness := thickness_for(Vector3i(identity.x, block.x, block.y))
		var slab_triangles := _emit_slab(surface, polygon, thickness, half, step, height, normal, color,
			_flush_edges(field, cell, polygon, lifted))
		if slab_triangles <= 0:
			continue
		tops.append({
			&"polygon": polygon,
			&"thickness": thickness,
			&"identity": identity,
			&"edge_ash": _edge_ash_cover(field, polygon, normal, stone_profile),
		})
		stats[&"built"] += 1
		triangles += slab_triangles
		stats[&"max_triangles_per_slab"] = maxi(
			int(stats[&"max_triangles_per_slab"]), slab_triangles)
		var site_distance := site.length_squared()
		if site_distance < nearest_distance:
			nearest_distance = site_distance
			stats[&"nearest_built_site"] = Vector3(
				site.x, float(height.call(site.x, site.y)), site.y)
	stats[&"triangles"] = triangles
	if triangles == 0:
		return {&"mesh": null, &"faces": PackedVector3Array(), &"stats": stats, &"tops": []}
	var mesh := surface.commit()
	stats[&"surfaces"] = mesh.get_surface_count()
	stats[&"vertices"] = surface.vertices.size()
	return {&"mesh": mesh, &"faces": surface.expand(surface.vertices), &"stats": stats, &"tops": tops}


## One slab's lip thickness, metres — the client's shared platform-independent
## unit hash over its seeded identity, so two fresh builds of one world agree,
## neighbouring slabs differ, and no `sin`-based hash makes the overlay's
## fingerprint depend on the host's libm.
static func thickness_for(identity: Vector3i) -> float:
	var key := (identity.y * 73856093) ^ (identity.z * 19349663) ^ (identity.x * 83492791)
	return lerpf(MIN_THICKNESS, MAX_THICKNESS, GroundRegions.unit_hash(key))


## Top pieces and side strips for one slab polygon, as non-indexed packed arrays
## (one vertex per corner of every triangle, so a caller can walk them in
## threes). Exposed on its own so a test can hold the conformance law against a
## small ground it can reason about by hand. Returns `triangles`, `vertices`
## and per-vertex `normals`.
static func slab_triangles(polygon: PackedVector2Array, thickness: float, half: float,
		step: float, height: Callable, normal: Callable, color: Callable) -> Dictionary:
	var surface := SlabSurface.new()
	var count := _emit_slab(surface, polygon, thickness, half, step, height, normal, color)
	return {
		&"triangles": count,
		&"vertices": surface.expand(surface.vertices),
		&"normals": surface.expand(surface.normals),
	}


## Exact extrema of a nonempty polygon, without reconstructing the maximum.
static func polygon_bounds(polygon: PackedVector2Array) -> Array[Vector2]:
	var lo := polygon[0]
	var hi := polygon[0]
	for p in polygon:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return [lo, hi]


## Split a convex XZ polygon along the terrain's grid lines and quad diagonals so
## every returned piece lies inside one terrain triangle. Exposed for the test.
static func split_by_terrain_grid(polygon: PackedVector2Array, half: float, step: float) \
		-> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = []
	if polygon.size() < 3 or step <= 0.0:
		return pieces
	var bounds := polygon_bounds(polygon)
	var lo := bounds[0]
	var hi := bounds[1]
	var ix0 := floori((lo.x + half) / step)
	var ix1 := floori((hi.x + half) / step)
	var iz0 := floori((lo.y + half) / step)
	var iz1 := floori((hi.y + half) / step)
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var cell_lo := Vector2(ix * step - half, iz * step - half)
			var cell := _clip_rect(polygon, cell_lo, cell_lo + Vector2(step, step))
			if cell.size() < 3:
				continue
			# The quad splits along v00→v11: (x - x0) - (z - z0) >= 0 is the
			# (v00, v11, v10) triangle, the rest is (v00, v01, v11) — the same
			# convention `surface_height_at` interpolates with.
			var lower := _clip(cell, cell_lo, Vector2(-1.0, 1.0))
			var upper := _clip(cell, cell_lo, Vector2(1.0, -1.0))
			if area(lower) > EPS:
				pieces.append(lower)
			if area(upper) > EPS:
				pieces.append(upper)
	return pieces


## Parameters along a → b, ascending and including 0 and 1, where the segment
## crosses a grid line or a quad diagonal. The ground is linear between two
## consecutive values, so a side strip built between them lies on the terrain
## rather than cutting through it. Exposed for the test.
static func edge_crossings(a: Vector2, b: Vector2, half: float, step: float) -> PackedFloat64Array:
	var ts := PackedFloat64Array([0.0, 1.0])
	_append_axis_crossings(ts, a.x + half, b.x + half, step)
	_append_axis_crossings(ts, a.y + half, b.y + half, step)
	# Diagonals are the lines x - z = k * step.
	_append_axis_crossings(ts, a.x - a.y, b.x - b.y, step)
	ts.sort()
	var length := a.distance_to(b)
	var weld_t := WELD / length if length > WELD else 1.0
	var distinct := PackedFloat64Array()
	for t in ts:
		if distinct.is_empty() or t - distinct[distinct.size() - 1] > weld_t:
			distinct.append(t)
	if distinct.size() > 1 and distinct[distinct.size() - 1] < 1.0:
		distinct[distinct.size() - 1] = 1.0
	return distinct


## Shoelace area of an XZ polygon, whichever way it winds.
static func area(polygon: PackedVector2Array) -> float:
	var twice := 0.0
	for index in polygon.size():
		twice += polygon[index].cross(polygon[(index + 1) % polygon.size()])
	return absf(twice) * 0.5


## Vertex-average centre of an XZ polygon — inside it for the convex polygons
## this module handles.
static func centroid(polygon: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for p in polygon:
		sum += p
	return sum / float(maxi(polygon.size(), 1))


## One known stone cell. At and above the sheet's midpoint the slope's
## nonnegative contribution cannot bury it, so no terrain normal is needed.
static func _exposed_at(field: ExposedSlabField, at: Vector2,
		normal: Callable, stone_profile: Callable) -> bool:
	var drift := field.ground_drift(at)
	var profile := _stone_thresholds(at, stone_profile)
	if drift >= profile.x:
		return true
	var n: Vector3 = normal.call(at.x, at.y)
	var slope := clampf(1.0 - n.y, 0.0, 1.0)
	var rock := field.rock_mix_for(slope, drift, ExposedSlabField.ASH_CONTACT, profile.y)
	return field.is_exposed(drift, rock, profile.x)


## Ash immediately outside the ORIGINAL fracture edges, before triangle-grid
## splitting. Three samples distinguish a buried edge from an intact exposed
## neighbour; the rubble child consumes this source record, never a second
## independent scatter field. The ash sheet is the same drift/slope expression
## used by the terrain shader and _exposed_at, without the discrete slab pick.
static func _edge_ash_cover(field: ExposedSlabField, polygon: PackedVector2Array,
		normal: Callable, stone_profile: Callable) -> PackedFloat32Array:
	var cover := PackedFloat32Array()
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var direction := b - a
		if direction.length_squared() <= WELD * WELD:
			cover.append(0.0)
			continue
		var outward := Vector2(direction.y, -direction.x).normalized()
		var ash := 0.0
		for along: float in [0.25, 0.5, 0.75]:
			var probe := a.lerp(b, along) + outward * 0.18
			var drift := field.ground_drift(probe)
			var profile := _stone_thresholds(probe, stone_profile)
			if drift - profile.x >= ExposedSlabField.ASH_CONTACT:
				continue  # Fully exposed, so this sample contributes no ash.
			var n: Vector3 = normal.call(probe.x, probe.y)
			var rock := field.rock_mix_for(clampf(1.0 - n.y, 0.0, 1.0), drift,
				ExposedSlabField.ASH_CONTACT, profile.y)
			var sheet := clampf(smoothstep(-ExposedSlabField.ASH_CONTACT,
				ExposedSlabField.ASH_CONTACT, drift - profile.x)
				+ rock, 0.0, 1.0)
			ash += 1.0 - sheet
		cover.append(ash / 3.0)
	return cover


## Which edges of one cell meet a lifted cell of the same block. Both tops have one
## height there, so a side face would be a hidden wall inside solid stone.
static func _flush_edges(field: ExposedSlabField, cell: Vector2i, polygon: PackedVector2Array,
		lifted: Dictionary) -> PackedByteArray:
	var flush := PackedByteArray()
	flush.resize(polygon.size())
	var block := field.block_of(cell)
	var centre := centroid(polygon)
	for index in polygon.size():
		var middle := (polygon[index] + polygon[(index + 1) % polygon.size()]) * 0.5
		var beyond := field.cell_at(middle + (middle - centre).normalized() * 0.001)
		if beyond != cell and lifted.has(beyond) and field.block_of(beyond) == block:
			flush[index] = 1
	return flush


static func _stone_thresholds(at: Vector2, stone_profile: Callable) -> Vector2:
	if stone_profile.is_valid():
		return stone_profile.call(at.x, at.y) as Vector2
	return Vector2(ExposedSlabField.EXPOSED_THRESHOLD, ExposedSlabField.ROCK_SLOPE)


static func _emit_slab(surface: SlabSurface, polygon: PackedVector2Array, thickness: float,
		half: float, step: float, height: Callable, normal: Callable, color: Callable,
		flush := PackedByteArray()) -> int:
	if polygon.size() < 3 or area(polygon) <= EPS:
		return 0
	var slab_centre := centroid(polygon)
	# The ground colour at one footprint is the same for every vertex standing on
	# it — a top corner, the lip's top and the lip's buried edge — so it is
	# resolved once per footprint rather than once per emitted vertex.
	var colors := {}
	var count := 0
	for piece in split_by_terrain_grid(polygon, half, step):
		surface.begin_face(piece.size())
		for index in piece.size():
			var p := piece[index]
			if not colors.has(p):
				colors[p] = color.call(p.x, p.y)
			surface.set_corner(index, Vector3(p.x, float(height.call(p.x, p.y)) + thickness, p.y),
				normal.call(p.x, p.y), colors[p])
		for index in range(1, piece.size() - 1):
			var fan_area := absf(
				(piece[index] - piece[0]).cross(piece[index + 1] - piece[0])) * 0.5
			if fan_area < MIN_TRIANGLE_AREA:
				continue
			surface.add_triangle(0, index, index + 1, Vector3.UP)
			count += 1
	for index in polygon.size():
		if not flush.is_empty() and flush[index] != 0:
			continue
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		# An edge at or below WELD collapses `edge_crossings` to a single parameter, so
		# it emits no side quad at all — deliberately, since a sub-tenth-of-a-millimetre
		# face is far below anything a frame resolves. This guard is the coarser EPS one
		# only because a zero-length edge must not reach `normalized()` below.
		var edge := b - a
		if edge.length_squared() <= EPS * EPS:
			continue
		# Outward in XZ, decided against the slab's own centroid rather than an
		# assumed winding, so a clipped polygon cannot turn its lip inside out.
		var outward := Vector2(edge.y, -edge.x).normalized()
		if outward.dot((a + b) * 0.5 - slab_centre) < 0.0:
			outward = -outward
		var side_normal := Vector3(outward.x, 0.0, outward.y)
		var flat := side_normal.normalized()
		var ts := edge_crossings(a, b, half, step)
		for k in range(ts.size() - 1):
			var p := a.lerp(b, ts[k])
			var q := a.lerp(b, ts[k + 1])
			if p.distance_squared_to(q) < WELD * WELD:
				continue
			var hp := float(height.call(p.x, p.y))
			var hq := float(height.call(q.x, q.y))
			if not colors.has(p):
				colors[p] = color.call(p.x, p.y)
			if not colors.has(q):
				colors[q] = color.call(q.x, q.y)
			surface.begin_face(4)
			surface.set_corner(0, Vector3(p.x, hp - SKIRT, p.y), flat, colors[p])
			surface.set_corner(1, Vector3(q.x, hq - SKIRT, q.y), flat, colors[q])
			surface.set_corner(2, Vector3(q.x, hq + thickness, q.y), flat, colors[q])
			surface.set_corner(3, Vector3(p.x, hp + thickness, p.y), flat, colors[p])
			# Two triangles facing `side_normal`; `add_triangle` orients the
			# winding, so the edge direction need not be known here.
			surface.add_triangle(0, 1, 2, side_normal)
			surface.add_triangle(0, 2, 3, side_normal)
			count += 2
	return count


## Index while emitting. Keeping a full SurfaceTool vertex for every
## triangle corner until the final index pass was the peak allocation.
## A top and its lip share positions, but have different normals.
##
## Emission is one flat face at a time: name its corners once, then its triangles.
## Neighbouring triangles of a face share most corners, so each corner is looked
## up in the mesh the first time a triangle uses it, and never again.
class SlabSurface:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var _head: Dictionary[Vector3, int] = {}
	var _previous := PackedInt32Array()
	var _corner_points := PackedVector3Array()
	var _corner_normals := PackedVector3Array()
	var _corner_colors := PackedColorArray()
	# Each corner's place in `vertices`, or -1 while no triangle has used it.
	var _corner_indices := PackedInt32Array()

	func begin_face(corner_count: int) -> void:
		_corner_points.resize(corner_count)
		_corner_normals.resize(corner_count)
		_corner_colors.resize(corner_count)
		_corner_indices.resize(corner_count)
		_corner_indices.fill(-1)

	func set_corner(corner: int, point: Vector3, normal: Vector3, color: Color) -> void:
		_corner_points[corner] = point
		_corner_normals[corner] = normal
		_corner_colors[corner] = color

	## Emit a triangle so its front face points along `facing`. Godot front faces
	## wind CLOCKWISE, so a triangle whose right-hand normal (b - a) × (c - a)
	## already agrees with `facing` goes out as a, c, b — the same convention
	## `WorldGen._add_tri` uses for the terrain this sits on — and one that
	## disagrees goes out as a, b, c. Either way the face points where asked.
	func add_triangle(a: int, b: int, c: int, facing: Vector3) -> void:
		var origin := _corner_points[a]
		_use(a)
		if (_corner_points[b] - origin).cross(_corner_points[c] - origin).dot(facing) < 0.0:
			_use(b)
			_use(c)
		else:
			_use(c)
			_use(b)

	func _use(corner: int) -> void:
		var index := _corner_indices[corner]
		if index < 0:
			index = _vertex(_corner_points[corner], _corner_normals[corner], _corner_colors[corner])
			_corner_indices[corner] = index
		indices.append(index)

	func _vertex(point: Vector3, normal: Vector3, color: Color) -> int:
		var head: int = _head.get(point, -1)
		var index := head
		while index >= 0:
			if normals[index] == normal and colors[index] == color:
				return index
			index = _previous[index]
		index = vertices.size()
		_head[point] = index
		_previous.append(head)
		vertices.append(point)
		normals.append(normal)
		colors.append(color)
		return index

	func commit() -> ArrayMesh:
		_head.clear()
		_previous.clear()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

	func expand(values: PackedVector3Array) -> PackedVector3Array:
		var corners := PackedVector3Array()
		corners.resize(indices.size())
		for i in indices.size():
			corners[i] = values[indices[i]]
		return corners


## The part of `polygon` inside the axis-aligned rectangle `lo`..`hi`.
static func _clip_rect(polygon: PackedVector2Array, lo: Vector2, hi: Vector2) -> PackedVector2Array:
	var out := _clip(polygon, lo, Vector2(-1.0, 0.0))
	out = _clip(out, hi, Vector2(1.0, 0.0))
	out = _clip(out, lo, Vector2(0.0, -1.0))
	return _clip(out, hi, Vector2(0.0, 1.0))


static func _clip(polygon: PackedVector2Array, point: Vector2, outside: Vector2) -> PackedVector2Array:
	return ExposedSlabField.clip_half_plane(polygon, point, outside, EPS, WELD)


static func _append_axis_crossings(ts: PackedFloat64Array, from: float, to: float,
		step: float) -> void:
	if absf(to - from) <= EPS:
		return
	var lo := minf(from, to)
	var hi := maxf(from, to)
	var k0 := ceili(lo / step - EPS)
	var k1 := floori(hi / step + EPS)
	for k in range(k0, k1 + 1):
		var t := (k * step - from) / (to - from)
		if t > EPS and t < 1.0 - EPS:
			ts.append(t)
