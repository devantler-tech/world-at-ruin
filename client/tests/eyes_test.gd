extends Node
## Everyone has eyes that sit in their sockets, for every shape of the body (#2024).
##
## Run: godot --headless --path client res://tests/eyes_test.tscn

const CENTER := Vector3(0.029, 1.551, 0.1172)

var _failed := false


func _ready() -> void:
	var person := CharacterFactory.build({"version": 3})
	var skeleton := CharacterFactory.find_skeleton(person)
	var body := CharacterFactory.find_skinned_mesh(skeleton)
	var mesh := body.mesh as ArrayMesh
	_check(mesh.get_surface_count() == 2 and mesh.surface_get_name(1) == "eyes", "the body has eyes")
	if _failed:
		get_tree().quit(1)
		return
	var skin := mesh.surface_get_arrays(0)
	var eyes := mesh.surface_get_arrays(1)
	var skin_shapes := mesh.surface_get_blend_shape_arrays(0)
	var eye_shapes := mesh.surface_get_blend_shape_arrays(1)
	var absolute := mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED

	var moved := 0
	for shape in range(-1, mesh.get_blend_shape_count()):
		var label := "no shape" if shape < 0 else String(mesh.get_blend_shape_name(shape))
		var points := _shaped(skin, skin_shapes, shape, absolute)
		var balls := _shaped(eyes, eye_shapes, shape, absolute)
		var half := balls.size() / 2
		for side in 2:
			var ball := balls.slice(side * half, (side + 1) * half)
			var box := AABB(ball[0], Vector3.ZERO)
			for point in ball:
				box = box.expand(point)
			var middle := box.get_center()
			var radius := box.size.y / 2.0
			_check(radius > 0.012 and radius < 0.018, "%s: the eye has a radius of %.1f mm" % [label, radius * 1000.0])
			_check((middle.x > 0.0) == (side == 0), "%s: each side has its own eye" % label)
			if middle.distance_to(CENTER * Vector3(1.0 if side == 0 else -1.0, 1.0, 1.0)) > 0.001:
				moved += 1
			# The same points of the socket, wherever the shape has moved them.
			var rest: PackedVector3Array = skin[Mesh.ARRAY_VERTEX]
			var at := CENTER * Vector3(1.0 if side == 0 else -1.0, 1.0, 1.0)
			for i in rest.size():
				if rest[i].z < at.z - 0.004 and rest[i].distance_to(at) < 0.0168:
					var gap := points[i].distance_to(middle) - radius
					_check(absf(gap) < 0.0035, "%s: the eye is %.1f mm away from its socket" % [label, gap * 1000.0])
	_check(moved > 0, "NON-VACUITY: some shape moves the eyes")

	var head := body.skin.get_bind_count()
	for bind in body.skin.get_bind_count():
		if body.skin.get_bind_name(bind) == &"head" or body.skin.get_bind_bone(bind) == skeleton.find_bone("head"):
			head = bind
	var per_point: int = eyes[Mesh.ARRAY_BONES].size() / eyes[Mesh.ARRAY_VERTEX].size()
	for i: int in eyes[Mesh.ARRAY_VERTEX].size():
		var share := 0.0
		for k in per_point:
			if eyes[Mesh.ARRAY_BONES][i * per_point + k] == head:
				share += eyes[Mesh.ARRAY_WEIGHTS][i * per_point + k]
		_check(share > 0.99, "the eyes turn with the head")
	_check(mesh.surface_get_material(1) != null, "the eyes have their own colours")
	person.free()

	var dressed := CharacterFactory.build({"version": 3, "skin": "skin_male_deep",
		"equipment": {"torso": "shirt_ragged", "legs": "pants_wool"}})
	var dressed_body := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(dressed))
	_check(dressed_body.mesh.get_surface_count() == 2, "clothes do not take the eyes away")
	_check(dressed_body.get_surface_override_material(1) == null, "the skin does not cover the eyes")
	dressed.free()
	if not _failed:
		print("TEST PASS — everyone has eyes that fit")
	get_tree().quit(1 if _failed else 0)


func _shaped(arrays: Array, shapes: Array[Array], shape: int, absolute: bool) -> PackedVector3Array:
	var base: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if shape < 0:
		return base
	var target: PackedVector3Array = shapes[shape][Mesh.ARRAY_VERTEX]
	if absolute:
		return target
	var sum := PackedVector3Array()
	for i in base.size():
		sum.append(base[i] + target[i])
	return sum


func _check(ok: bool, what: String) -> void:
	if not ok and not _failed:
		_failed = true
		print("TEST FAIL — ", what)
