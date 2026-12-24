class_name WornRock
extends RefCounted
## Weathered stone: the fallen slabs that frame the starter cave's mouth and the
## standing stones of the Wardens' shrine.
##
## Each one starts as a box of the authored size and only ever loses material:
## corners break off, beds weather back at different rates and the top tapers.
## Nothing grows outward, so a rock never leaves the box it replaced and the
## walk-out corridor cannot narrow.
##
## The mesh carries the same per-vertex data as the massif's outer hull, so the
## cave's own shader draws both as one stone, in the region they stand in.

## Edge length of a surface cell, in metres. Fine enough for a ledge to cast its
## own shadow, coarse enough that the cave mouth's eight rocks stay near 36,000 triangles.
const CELL := 0.11
## The hull's baked stone tint. Alpha is its sky exposure: 0 is cave wall and 1 is
## weathered outside. Between the two, the cave's coloured beds still show, as
## they do on the hull right beside these rocks.
const TINT := Color(0.50, 0.44, 0.36, 0.6)
const CHIPS := 9
## The share of a standing rock's height over which its foot gives way to wear.
const FOOT := 0.3
const BEDS_PER_METRE := 2.6


## A [param standing] rock was set upright by hands: it keeps its full, flat foot.
static func build(size: Vector3, rock_seed: int, region_rock_delta := Vector3.ZERO,
		region_ash_value := 1.0, standing := false) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = rock_seed
	var chips := _chips(rng, size)
	var beds := PackedFloat32Array()
	for _bed in ceili(size.y * BEDS_PER_METRE) + 3:
		beds.append(rng.randf_range(0.0, 0.2))
	var noise := FastNoiseLite.new()
	noise.seed = rock_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.55
	noise.fractal_octaves = 3

	var cells := Vector3i((size / CELL).ceil()).max(Vector3i.ONE * 4)
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	var seen := {}
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for side in 2:
			for i in cells[u]:
				for j in cells[v]:
					var quad: Array[int] = []
					for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
						var at := Vector3i.ZERO
						at[axis] = cells[axis] * side
						at[u] = i + corner.x
						at[v] = j + corner.y
						if not seen.has(at):
							seen[at] = verts.size()
							var unit := Vector3(at) / Vector3(cells) - Vector3.ONE * 0.5
							var worn := _weather(unit * size, size, chips, beds, noise)
							if standing:
								worn = (unit * size).lerp(worn, smoothstep(0.0, FOOT, unit.y + 0.5))
							verts.append(worn)
						quad.append(seen[at])
					# Godot's front faces are clockwise.
					if side == 1:
						quad.reverse()
					indices.append_array([quad[0], quad[1], quad[2], quad[0], quad[2], quad[3]])
	return _commit(verts, indices, region_rock_delta, region_ash_value)


## Planes that break the box's edges and corners off.
static func _chips(rng: RandomNumberGenerator, size: Vector3) -> Array[Plane]:
	var out: Array[Plane] = []
	for _chip in CHIPS:
		var toward := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.7, 1.0),
			rng.randf_range(-1.0, 1.0)).normalized()
		var reach := (toward.abs() * size * 0.5).dot(Vector3.ONE)
		out.append(Plane(toward, reach * rng.randf_range(0.58, 0.80)))
	return out


static func _weather(p: Vector3, size: Vector3, chips: Array[Plane], beds: PackedFloat32Array,
		noise: FastNoiseLite) -> Vector3:
	for chip in chips:
		p -= chip.normal * maxf(0.0, chip.distance_to(p))
	var height := clampf(p.y / size.y + 0.5, 0.0, 1.0)
	var bed := (height * size.y + noise.get_noise_2d(p.x * 1.7, p.z * 1.7) * 0.3) * BEDS_PER_METRE
	var index := clampi(floori(bed), 0, beds.size() - 2)
	# A bed keeps its depth and steps sharply to the next one.
	var worn := lerpf(beds[index], beds[index + 1], smoothstep(0.86, 1.0, bed - floorf(bed)))
	var keep := (1.0 - worn) * lerpf(1.0, 0.80, height * height)
	p.x *= keep
	p.z *= keep
	p *= 1.0 - 0.13 * clampf(noise.get_noise_3dv(p) + 0.45, 0.0, 1.0)
	# A chip slides a point along its slope, which can lift it past a face.
	return p.clamp(-size * 0.5, size * 0.5)


static func _commit(verts: PackedVector3Array, indices: PackedInt32Array,
		region_rock_delta: Vector3, region_ash_value: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for vert in verts:
		st.set_color(TINT)
		st.set_uv(Vector2(region_rock_delta.x, region_rock_delta.y))
		st.set_uv2(Vector2(region_rock_delta.z, region_ash_value))
		st.add_vertex(vert)
	for index in indices:
		st.add_index(index)
	st.generate_normals()
	return st.commit()
