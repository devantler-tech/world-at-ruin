class_name GarmentLayers
extends RefCounted
## What one garment covers of another (#2024). Two garments of the same width
## in the same place cut through each other, so the covered part is not drawn.
##
## A rule reads: while `over` is worn, `under` is not drawn above the lower hem
## of `over`. The hem is the open edge of `over` below height `hem_below`. Heights
## are metres on the unmorphed garment, so a rule holds for every body. No point
## of a garment moves: how a person is built stays as it was.
const RULES := [
	# The loincloth is underwear: trousers cover all of it.
	{"under": "loincloth_ragged", "over": "pants_wool"},
	# The trousers hang over the boots, down to the ankle.
	{"under": "boots_worn", "over": "pants_wool", "hem_below": 0.5},
	# The shirt hangs over the waistband.
	{"under": "pants_wool", "over": "shirt_ragged", "hem_below": 1.0},
]
## How far `under` reaches past the hem, in metres, so that no gap opens.
const OVERLAP := 0.004

## Under a shirt and trousers this part of the body cannot be seen, but a big
## belly would push through the shirt. Heights as above; the limit on `x` keeps
## the hands, which are as low as the waist.
const WAIST_FROM := 0.86
const WAIST_TO := 1.02
const WAIST_HALF_WIDTH := 0.3
const THIGH_FROM := 0.53
const THIGH_TO := 0.91
## In the kit pose the hands reach forward. Stop inside the cuffs, leaving
## the forearms intact. The baked 12 mm inset alone pushes nails right
## through the other side of a thin finger.
const HAND_FROM_Z := 0.13

static var _uncovered := {}
static var _bodies := {}


## The kit's body with its waist refitted and eyes added. Every person shares it, so it is made once.
static func shared_body(kit_body: ArrayMesh) -> ArrayMesh:
	if kit_body not in _bodies:
		var body := RaggedDrape.waist_skin(kit_body)
		Eyes.add(body)
		_bodies[kit_body] = body
	return _bodies[kit_body]


## Hides what the garments on `skeleton` cover of each other and of `body`.
static func apply(skeleton: Skeleton3D, body: MeshInstance3D) -> void:
	var meshes := {}
	var whole := {}
	for child in skeleton.get_children():
		if String(child.name).begins_with(CharacterFactory.EQUIP_PREFIX):
			var piece_name := String(child.name).trim_prefix(CharacterFactory.EQUIP_PREFIX)
			meshes[piece_name] = child
			whole[piece_name] = (child as MeshInstance3D).mesh
	for rule: Dictionary in RULES:
		var under := String(rule["under"])
		if under not in meshes or rule["over"] not in meshes:
			continue
		var garment: MeshInstance3D = meshes[under]
		if not rule.has("hem_below"):
			garment.visible = false
			continue
		if under not in _uncovered:
			var edge := hem(whole[rule["over"]], rule["hem_below"])
			_uncovered[under] = without(whole[under], func(point: Vector3) -> bool:
				return point.y > _hem_height(point, edge) + OVERLAP)
		_swap(garment, _uncovered[under])
	var waist := "shirt_ragged" in meshes and "pants_wool" in meshes
	var hands := "ashen_bindings" in meshes
	if waist or hands:
		var key := [body.mesh, waist, hands]
		if key not in _uncovered:
			_uncovered[key] = without(body.mesh as ArrayMesh, func(point: Vector3) -> bool:
				if absf(point.x) >= WAIST_HALF_WIDTH:
					return hands and point.z > HAND_FROM_Z
				return waist and point.y > WAIST_FROM and point.y < WAIST_TO)
		_swap(body, _uncovered[key])


## The points on the open edges of a garment below `height`.
static func hem(mesh: ArrayMesh, height: float) -> PackedVector3Array:
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# Texture seams store a point twice, so edges are compared by position.
	var uses := {}
	for i in range(0, indices.size(), 3):
		for corner in 3:
			var a := points[indices[i + corner]]
			var b := points[indices[i + (corner + 1) % 3]]
			if a.y < height and b.y < height:
				var edge := [a, b] if a < b else [b, a]
				uses[edge] = int(uses.get(edge, 0)) + 1
	var found := PackedVector3Array()
	for edge: Array in uses:
		if uses[edge] == 1:
			found.append(edge[0])
	return found


## The same mesh without the triangles whose corners are all covered.
static func without(source: ArrayMesh, is_covered: Callable) -> ArrayMesh:
	# The copy keeps the shape names, which cannot change while there are surfaces.
	var result := source.duplicate() as ArrayMesh
	# A cut body needs a new distant index list too, with the same openings.
	var body := source.get_surface_count() == 2 and source.surface_get_name(1) == "eyes"
	result.clear_surfaces()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var covered := PackedByteArray()
		for point in points:
			covered.append(int(is_covered.call(point)))
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			if not (covered[indices[i]] and covered[indices[i + 1]] and covered[indices[i + 2]]):
				kept.append_array(indices.slice(i, i + 3))
		arrays[Mesh.ARRAY_INDEX] = kept
		var flags := source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		var lods := FaceFinish.distant(arrays) if body and surface == 0 else {}
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays,
			source.surface_get_blend_shape_arrays(surface), lods, flags)
		result.surface_set_material(surface, source.surface_get_material(surface))
		result.surface_set_name(surface, source.surface_get_name(surface))
	return result


## The height of the hem where it is closest to `point`, seen from above.
static func _hem_height(point: Vector3, hem_points: PackedVector3Array) -> float:
	var nearest := INF
	var height := INF
	for candidate in hem_points:
		var distance := Vector2(candidate.x - point.x, candidate.z - point.z).length_squared()
		if distance < nearest:
			nearest = distance
			height = candidate.y
	return height


## A new mesh forgets the body's shape, so it is put back.
static func _swap(garment: MeshInstance3D, mesh: ArrayMesh) -> void:
	var weights := PackedFloat32Array()
	for shape in garment.mesh.get_blend_shape_count():
		weights.append(garment.get_blend_shape_value(shape))
	garment.mesh = mesh
	for shape in weights.size():
		garment.set_blend_shape_value(shape, weights[shape])


## When a flexed thigh presses against the pelvis, the wool and the skin fold on
## different joints and bare skin comes through. So trousers cover this part from
## the moment a person is in the world. Waistband, knees, hands, points and shapes
## stay, and a person that is only built keeps the whole body.
static func cover_thighs(skeleton: Skeleton3D) -> void:
	var pants := skeleton.get_node_or_null(CharacterFactory.EQUIP_PREFIX + "pants_wool") as MeshInstance3D
	var body := CharacterFactory.find_skinned_mesh(skeleton)
	if pants == null or not pants.visible or body == null:
		return
	var key := [body.mesh, "thighs"]
	if key not in _uncovered:
		_uncovered[key] = without(body.mesh as ArrayMesh, func(point: Vector3) -> bool:
			return absf(point.x) < WAIST_HALF_WIDTH and point.y > THIGH_FROM and point.y < THIGH_TO)
	_swap(body, _uncovered[key])
