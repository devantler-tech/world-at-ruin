class_name Eyes
extends RefCounted
## Eyeballs for the body, whose sockets are baked empty (#2024).
##
## They are a second surface of the shared body mesh. The first surface, which
## is a character's identity, stays untouched, and the eyes follow the head and
## every face shape by themselves.

## The left socket on the unmorphed body, in metres. The right one mirrors it.
const CENTER := Vector3(0.029, 1.551, 0.1172)
const RADIUS := 0.0146
const TEXTURE_SIZE := 128
## Sizes as a share of the eyeball's radius.
const IRIS := 0.42
const PUPIL := 0.17
const WHITE := Color(0.62, 0.58, 0.53)
const IRIS_OUTER := Color(0.13, 0.08, 0.05)
const IRIS_INNER := Color(0.38, 0.25, 0.13)

static var _material: StandardMaterial3D = null


## Adds the eyeballs to `body`, which must be a mesh of its own.
static func add(body: ArrayMesh) -> void:
	var skin := body.surface_get_arrays(0)
	var skin_shapes := body.surface_get_blend_shape_arrays(0)
	var points: PackedVector3Array = skin[Mesh.ARRAY_VERTEX]
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	var ball_arrays := ball.get_mesh_arrays()
	var directions: PackedVector3Array = ball_arrays[Mesh.ARRAY_VERTEX]
	var ball_indices: PackedInt32Array = ball_arrays[Mesh.ARRAY_INDEX]

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var targets: Array[PackedVector3Array] = []
	for shape in skin_shapes:
		targets.append(PackedVector3Array())
	var normalized := body.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for side: float in [1.0, -1.0]:
		var center := CENTER * Vector3(side, 1.0, 1.0)
		var socket := _socket(points, center)
		var first := vertices.size()
		for index in ball_indices:
			indices.append(first + index)
		var per_point := (skin[Mesh.ARRAY_BONES] as PackedInt32Array).size() / points.size()
		for direction in directions:
			vertices.append(center + direction * RADIUS)
			normals.append(direction)
			# Seen from the front, so the iris sits in the middle of the picture.
			uvs.append(Vector2(0.5 + direction.x * 0.5, 0.5 - direction.y * 0.5))
			for k in per_point:
				bones.append(skin[Mesh.ARRAY_BONES][socket[0] * per_point + k])
				weights.append(skin[Mesh.ARRAY_WEIGHTS][socket[0] * per_point + k])
		var resting := _middle_and_size(points, socket)
		for shape in skin_shapes.size():
			var moved: PackedVector3Array = skin_shapes[shape][Mesh.ARRAY_VERTEX]
			if not normalized:
				moved = moved.duplicate()
				for index in socket:
					moved[index] += points[index]
			var now := _middle_and_size(moved, socket)
			var growth: float = now[1] / resting[1]
			var middle: Vector3 = now[0] + (center - resting[0]) * growth
			for direction in directions:
				var target := middle + direction * RADIUS * growth
				targets[shape].append(target if normalized else target - (center + direction * RADIUS))
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var still := PackedVector3Array()
	still.resize(normals.size())
	var shapes: Array[Array] = []
	for target in targets:
		var shape := []
		shape.resize(Mesh.ARRAY_MAX)
		shape[Mesh.ARRAY_VERTEX] = target
		shape[Mesh.ARRAY_NORMAL] = normals if normalized else still
		shapes.append(shape)
	var flags := body.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes, {}, flags)
	body.surface_set_name(body.get_surface_count() - 1, "eyes")
	body.surface_set_material(body.get_surface_count() - 1, _eye_material())


## The points at the back of a socket. The front half is lids, which move on
## their own when a face shape changes.
static func _socket(points: PackedVector3Array, center: Vector3) -> PackedInt32Array:
	var found := PackedInt32Array()
	for i in points.size():
		if points[i].z < center.z - 0.004 and points[i].distance_to(center) < RADIUS * 1.15:
			found.append(i)
	return found


static func _middle_and_size(points: PackedVector3Array, chosen: PackedInt32Array) -> Array:
	var middle := Vector3.ZERO
	for index in chosen:
		middle += points[index]
	middle /= chosen.size()
	var size := 0.0
	for index in chosen:
		size += points[index].distance_to(middle)
	return [middle, size / chosen.size()]


static func _eye_material() -> StandardMaterial3D:
	if _material != null:
		return _material
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGB8)
	for y in TEXTURE_SIZE:
		for x in TEXTURE_SIZE:
			var at := (Vector2(x + 0.5, y + 0.5) / TEXTURE_SIZE - Vector2(0.5, 0.5)) * 2.0
			image.set_pixel(x, y, _colour(at))
	image.generate_mipmaps()
	_material = StandardMaterial3D.new()
	_material.albedo_texture = ImageTexture.create_from_image(image)
	_material.roughness = 0.2
	return _material


## The colour of the eye at `at`, where 1 is the edge of the ball. Y points down.
static func _colour(at: Vector2) -> Color:
	var distance := at.length()
	# Fine rays, so the iris is not a flat disc.
	var rays := 0.5 + 0.5 * sin(atan2(at.y, at.x) * 23.0) * sin(atan2(at.y, at.x) * 7.0 + 1.0)
	var iris := IRIS_INNER.lerp(IRIS_OUTER, smoothstep(PUPIL, IRIS, distance)).lerp(IRIS_OUTER, rays * 0.35)
	var colour := iris.lerp(WHITE, smoothstep(IRIS - 0.03, IRIS + 0.03, distance))
	colour = Color(0.01, 0.01, 0.01).lerp(colour, smoothstep(PUPIL - 0.03, PUPIL + 0.02, distance))
	# The upper lid casts a soft shadow.
	return colour.darkened(0.45 * smoothstep(0.0, -0.6, at.y))
