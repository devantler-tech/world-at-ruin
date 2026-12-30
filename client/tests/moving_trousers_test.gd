extends Node
## A high knee used to bring bare triangles through the wool at the hip.
## Check what gets drawn, including a bare waist and hands at waist height.

func _ready() -> void:
	for name_key in ["elder", "brute", "wanderer", "villager", "without"]:
		var recipe := {"version": 3}
		if name_key != "without":
			recipe = CharacterFactory.load_recipe("res://recipes/%s.json" % name_key)
		var model := CharacterFactory.build(recipe)
		var issue := _inspect(model, name_key != "without")
		model.free()
		if not issue.is_empty():
			print("TEST FAIL — %s, %s" % [name_key, issue])
			get_tree().quit(1)
			return
	print("TEST PASS — moving legs stay covered inside wool without changing identity or exposed skin")
	get_tree().quit(0)


func _inspect(model: Node3D, wearing: bool) -> String:
	var rig := CharacterFactory.find_skeleton(model)
	var body := CharacterFactory.find_skinned_mesh(rig)
	var saved := CharacterFactory.fingerprint(model)
	var original := body.mesh
	add_child(model)
	var driver := WalkLocomotion.new()
	add_child(driver)
	driver.bind(model)
	driver.apply_phase(2.24, true)
	var fitted := body.mesh
	driver.bind(model)
	driver.free()
	if fitted != body.mesh or CharacterFactory.fingerprint(model) != saved:
		return "moving in a costume changed the model or the saved identity"
	if not wearing:
		return "missing trousers hid part of the body" if fitted != original else ""
	var old_arrays := original.surface_get_arrays(0)
	var points: PackedVector3Array = old_arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = old_arrays[Mesh.ARRAY_INDEX]
	var kept: PackedInt32Array = fitted.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var at := 0
	var inside := 0
	for i in range(0, indices.size(), 3):
		var triangle := indices.slice(i, i + 3)
		var hidden := false
		if at + 3 <= kept.size() and kept.slice(at, at + 3) == triangle:
			at += 3
		else:
			hidden = true
		var deep := true
		for vertex in triangle:
			var p := points[vertex]
			if hidden and (absf(p.x) >= 0.3 or p.y < 0.52 or p.y > 0.92):
				return "a hidden corner escaped the garment at %s" % p
			deep = deep and absf(p.x) < 0.22 and p.y > 0.68 and p.y < 0.83
		if deep:
			inside += 1
			if not hidden:
				return "a triangle underneath the upper thigh is still drawn"
	if inside < 10 or at != kept.size():
		return "no measurable thigh coverage or unexpected topology"
	return ""
