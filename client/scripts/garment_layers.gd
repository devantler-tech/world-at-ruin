class_name GarmentLayers
extends RefCounted
## What one garment covers of another (#2024). Two garments of the same width
## in the same place cut through each other, so the covered part is not drawn.
##
## A rule reads: while `over` is worn, `under` is not drawn above `above`, in
## metres on the unmorphed garment. That is why it holds for every body. Each
## height lies a few centimetres past the hem of `over`, so no gap opens.
const RULES := [
	# The loincloth is underwear. Trousers cover all of it.
	{"under": "loincloth_ragged", "over": "pants_wool", "above": 0.0},
	# The trousers hang over the boots, down to the ankle.
	{"under": "boots_worn", "over": "pants_wool", "above": 0.16},
	# The shirt hangs over the waistband.
	{"under": "pants_wool", "over": "shirt_ragged", "above": 0.95},
]

static var _cut := {}


## Leaves out what the other worn garments cover. `meshes` maps names to garments.
static func apply(meshes: Dictionary) -> void:
	for rule: Dictionary in RULES:
		if rule["under"] not in meshes or rule["over"] not in meshes:
			continue
		var garment: MeshInstance3D = meshes[rule["under"]]
		if rule["above"] <= 0.0:
			garment.visible = false
		else:
			if rule["under"] not in _cut:
				_cut[rule["under"]] = below(garment.mesh as ArrayMesh, rule["above"])
			_swap(garment, _cut[rule["under"]])


## The same mesh without the triangles that lie entirely above `height`.
static func below(source: ArrayMesh, height: float) -> ArrayMesh:
	var result := ArrayMesh.new()
	result.blend_shape_mode = source.blend_shape_mode
	for shape in source.get_blend_shape_count():
		result.add_blend_shape(source.get_blend_shape_name(shape))
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			var lowest := minf(points[indices[i]].y, minf(points[indices[i + 1]].y, points[indices[i + 2]].y))
			if lowest <= height:
				kept.append_array(indices.slice(i, i + 3))
		arrays[Mesh.ARRAY_INDEX] = kept
		var flags := source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays,
			source.surface_get_blend_shape_arrays(surface), {}, flags)
		result.surface_set_material(surface, source.surface_get_material(surface))
	return result


## A new mesh forgets the body's shape, so it is put back.
static func _swap(garment: MeshInstance3D, mesh: ArrayMesh) -> void:
	var weights := PackedFloat32Array()
	for shape in garment.mesh.get_blend_shape_count():
		weights.append(garment.get_blend_shape_value(shape))
	garment.mesh = mesh
	for shape in weights.size():
		garment.set_blend_shape_value(shape, weights[shape])
