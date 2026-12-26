class_name GarmentLayers
extends RefCounted
## What one garment covers of another (#2024). Two garments of the same width
## in the same place cut through each other, so the covered one is tucked in
## and ends inside the other.
##
## A rule reads: while `over` is worn, `under` is tucked in from height `from`,
## and is not drawn past height `to`. Heights are metres on the unmorphed
## garment, so a rule holds for every body.
const RULES := [
	# The loincloth is underwear: trousers cover all of it.
	{"under": "loincloth_ragged", "over": "pants_wool"},
	# The trousers hang over the boots, down to the ankle.
	{"under": "boots_worn", "over": "pants_wool", "from": 0.07, "to": 0.16},
	# The shirt is tucked into the trousers.
	{"under": "shirt_ragged", "over": "pants_wool", "from": 1.05, "to": 0.94},
]
## How far a covered part moves inward, in metres.
const TUCK := 0.012

static var _tucked := {}


## Hides what the other worn garments cover. `meshes` maps names to garments.
static func apply(meshes: Dictionary) -> void:
	for rule: Dictionary in RULES:
		var under := String(rule["under"])
		if under not in meshes or rule["over"] not in meshes:
			continue
		var garment: MeshInstance3D = meshes[under]
		if not rule.has("to"):
			garment.visible = false
			continue
		if under not in _tucked:
			_tucked[under] = tucked(garment.mesh as ArrayMesh, rule["from"], rule["to"])
		_swap(garment, _tucked[under])


## The same mesh, tucked in from one height on and ending at the other.
static func tucked(source: ArrayMesh, from: float, to: float) -> ArrayMesh:
	var result := ArrayMesh.new()
	result.blend_shape_mode = source.blend_shape_mode
	for shape in source.get_blend_shape_count():
		result.add_blend_shape(source.get_blend_shape_name(shape))
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var blends := source.surface_get_blend_shape_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		arrays[Mesh.ARRAY_INDEX] = _kept(arrays[Mesh.ARRAY_INDEX], points, from, to)
		var inward := PackedVector3Array()
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in points.size():
			inward.append(-normals[i] * TUCK * smoothstep(0.0, 0.5, (points[i].y - from) / (to - from)))
		arrays[Mesh.ARRAY_VERTEX] = _moved(points, inward)
		# Normalized shapes store whole positions, relative ones only differences.
		if source.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
			for shape: Array in blends:
				shape[Mesh.ARRAY_VERTEX] = _moved(shape[Mesh.ARRAY_VERTEX], inward)
		var flags := source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays, blends, {}, flags)
		result.surface_set_material(surface, source.surface_get_material(surface))
	return result


## The triangles with at least one corner before the end.
static func _kept(indices: PackedInt32Array, points: PackedVector3Array, from: float, to: float) -> PackedInt32Array:
	var kept := PackedInt32Array()
	var side := signf(to - from)
	for i in range(0, indices.size(), 3):
		for corner in 3:
			if points[indices[i + corner]].y * side <= to * side:
				kept.append_array(indices.slice(i, i + 3))
				break
	return kept


static func _moved(points: PackedVector3Array, by: PackedVector3Array) -> PackedVector3Array:
	var moved := PackedVector3Array()
	for i in points.size():
		moved.append(points[i] + by[i])
	return moved


## A new mesh forgets the body's shape, so it is put back.
static func _swap(garment: MeshInstance3D, mesh: ArrayMesh) -> void:
	var weights := PackedFloat32Array()
	for shape in garment.mesh.get_blend_shape_count():
		weights.append(garment.get_blend_shape_value(shape))
	garment.mesh = mesh
	for shape in weights.size():
		garment.set_blend_shape_value(shape, weights[shape])
