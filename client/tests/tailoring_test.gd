extends "res://tests/boolean_verdict.gd"
## Inspect the dressed mesh. Lighting alone cannot raise a collar or
## round a toe. The original, fitted kit underneath must be unchanged.


func _ready() -> void:
	var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/wanderer.json")
	recipe.equipment.feet = "boots_worn"
	var fit := CharacterFactory.build(recipe)
	var person := CharacterFactory.build(recipe)
	var other := CharacterFactory.build(recipe)
	var fitted := CharacterFactory.find_skeleton(fit)
	var rig := CharacterFactory.find_skeleton(person)
	var twin := CharacterFactory.find_skeleton(other)
	add_child(person)
	add_child(other)
	_check(CharacterFactory.fingerprint(person) == CharacterFactory.fingerprint(fit), true, "dressing changed the saved identity")
	for id: String in ["shirt_ragged", "boots_worn"]:
		var slot := CharacterFactory.EQUIP_PREFIX + id
		var garment := rig.get_node(slot) as MeshInstance3D
		var kit := fitted.get_node(slot) as MeshInstance3D
		if id == "shirt_ragged":
			# The ready callback also puts on the raised hem. Compare the
			# collar against the full folded shirt, including its shapes.
			GarmentLayers._swap(kit, kit.get("folded"))
		var mesh := garment.mesh as ArrayMesh
		_check(mesh == (twin.get_node(slot) as MeshInstance3D).mesh, true, "unshared mesh")
		_check(garment.get_child_count() == kit.get_child_count(), true, "extra mesh")
		_check(mesh.get_surface_count() == kit.mesh.get_surface_count(), true, "extra surface")
		_check(garment.get_active_material(0) == kit.get_active_material(0), true, "different material")
		var base := kit.mesh.surface_get_arrays(0)
		var data := mesh.surface_get_arrays(0)
		var count: int = base[Mesh.ARRAY_VERTEX].size()
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX].slice(count)
		_check(not points.is_empty(), true, id + " lacks its turned edge")
		if _failed:
			break
		_unchanged(kit, garment, base, data)
		if id == "shirt_ragged":
			_collar(points, base[Mesh.ARRAY_VERTEX])
		else:
			_toe(points, base[Mesh.ARRAY_VERTEX])
	fit.free()
	person.free()
	other.free()
	if not _failed:
		print("TEST PASS — shirt neckline and both toe caps have depth on the fitted kit")
		get_tree().quit()


func _unchanged(kit: MeshInstance3D, drawn: MeshInstance3D, base: Array, data: Array) -> void:
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		_check(data[slot].slice(0, base[slot].size()) == base[slot], true, "fit channel %d changed" % slot)
	var first: int = base[Mesh.ARRAY_VERTEX].size()
	var limit: int = data[Mesh.ARRAY_VERTEX].size()
	var extra: PackedInt32Array = data[Mesh.ARRAY_INDEX].slice(base[Mesh.ARRAY_INDEX].size())
	_check(not extra.is_empty(), true, "undrawn detail")
	for index in extra:
		_check(index >= first and index < limit, true, "detail index outside its own vertices")
	var targets := kit.mesh.surface_get_blend_shape_arrays(0)
	var shapes := drawn.mesh.surface_get_blend_shape_arrays(0)
	_check(targets.size() == shapes.size(), true, "lost body shapes")
	for i in targets.size():
		var original: PackedVector3Array = targets[i][Mesh.ARRAY_VERTEX]
		var worn: PackedVector3Array = shapes[i][Mesh.ARRAY_VERTEX]
		_check(worn.slice(0, original.size()) == original, true, "changed shape %d" % i)
		_check(worn.size() == data[Mesh.ARRAY_VERTEX].size(), true, "incomplete shape")
		_check(drawn.get_blend_shape_value(i) == kit.get_blend_shape_value(i), true, "lost saved mix")


func _collar(points: PackedVector3Array, base: PackedVector3Array) -> void:
	var samples := 0
	for point in base:
		if absf(point.x) > 0.012 or point.y < 1.32 or point.y > 1.33 or point.z < 0.100:
			continue
		var depth := 0.0
		var seat := INF
		for edge in points:
			var delta := edge - point
			if absf(delta.x) < 0.003:
				depth = maxf(depth, delta.z)
				seat = minf(seat, delta.z)
		_check(depth > 0.003 and seat < 0.0, true, "collar missing thickness or floating")
		samples += 1
	_check(samples >= 2, true, "missed neckline")


func _toe(points: PackedVector3Array, base: PackedVector3Array) -> void:
	for side: int in [-1, 1]:
		var dome := 0.0
		var former := 0.0
		var side_wall := 0.0
		for point in base:
			if point.z >= 0.210 and point.x * side > 0.0:
				former = maxf(former, point.y)
		for point in points:
			if point.z >= 0.210 and point.x * side > 0.0:
				dome = maxf(dome, point.y)
				if point.x * side > 0.206:
					side_wall = maxf(side_wall, point.y)
		_check(dome > former + 0.004, true, "toe remains flat")
		_check(side_wall > 0.01 and side_wall < dome - 0.005, true, "toe has a square edge")
