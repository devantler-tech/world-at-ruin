extends Node
## Measure the real drawn second surface. The fitting mesh is also used
## by historical saves and must keep the original two sockets intact.

var _failure := ""
var _outlines := []
var _shared: Material


func _ready() -> void:
	for preset in ["wanderer", "villager", "elder", "brute"]:
		_look(preset)
		if not _failure.is_empty():
			break
	if _failure.is_empty():
		_headwear()
		_visitor()
	if not _failure.is_empty():
		print("TEST FAIL — hair: ", _failure)
		get_tree().quit(1)
		return
	print("TEST PASS — four independent 64 px outlines, shared eye pass, fitted on edit and reload, covered by head armour")
	get_tree().quit()


func _look(preset: String) -> void:
	var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/%s.json" % preset)
	var original := recipe.duplicate(true)
	var person := CharacterFactory.build(recipe)
	var face := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(person))
	var kit := face.mesh as ArrayMesh
	var identity := CharacterFactory.fingerprint(person)
	var count := kit.surface_get_array_len(1)
	add_child(person)
	var mesh := face.mesh as ArrayMesh
	_check(CharacterFactory.fingerprint(person) == identity, "dressing changed the saved fit")
	var shirt := CharacterFactory.find_skeleton(person).get_node_or_null("Equip_shirt_ragged") as MeshInstance3D
	if shirt:
		_check(shirt.mesh.get_surface_count() == 1, "hem needs a separate draw")
	if mesh.get_surface_count() != 2 or mesh.surface_get_array_len(1) <= count:
		_failure = "missing locks in the eye pass on " + preset
		person.free()
		return
	_check(kit.surface_get_arrays(0)[0] == mesh.surface_get_arrays(0)[0], "changed skin positions")
	var material := face.get_active_material(1)
	if _shared == null:
		_shared = material
	_check(material == _shared and material.next_pass == null and face.material_overlay == null, "another material pass")
	_check(mesh.surface_get_array_index_len(1) <= kit.surface_get_array_index_len(1), "more triangles in the world")
	var data := mesh.surface_get_arrays(1)
	# The fine fibres fade out in the world. Broad locks must take over on
	# every cap, or the hair reads as a smooth dome from behind.
	var broad := 0
	for shade: Color in data[Mesh.ARRAY_COLOR]:
		broad += int(shade.b > 0.9)
	_check(broad == (0 if preset == "brute" else 7 * 21), "smooth cap in the world on " + preset)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	_check(points.size() == uv.size() and points.slice(0, count) == kit.surface_get_arrays(1)[0], "unfitted eyes or missing fibres")
	var lengths := points.slice(count)
	for i in lengths.size():
		lengths[i] -= Vector3(0, 1.56, 0.048)
	var outline := [_project(lengths, false), _project(lengths, true)]
	for other: Array in _outlines:
		for side in 2:
			var difference := 0
			for x in 64:
				difference += absi(other[side][x] - outline[side][x])
			_check(difference >= 45, "two hairlines collapse to one at 64 pixels")
	_outlines.append(outline)
	_check(recipe == original, "wrote into the saved character")
	CharacterFactory.set_shape_weight(person, "body_female", 1.0)
	var index := face.find_blend_shape_by_name("body_female")
	var moved: PackedVector3Array = mesh.surface_get_blend_shape_arrays(1)[index][Mesh.ARRAY_VERTEX]
	for i in range(count, moved.size()):
		_check(moved[i].y - points[i].y > 0.05, "scalp did not rise with the slider")
	recipe.shapes["body_female"] = 1.0
	recipe["equipment"] = {"head": "relic_goggles", "torso": "shirt_ragged", "legs": "pants_wool"} if preset != "brute" else {"head": "relic_goggles"}
	var restored := CharacterFactory.build(recipe)
	add_child(restored)
	var again := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(restored))
	var fitted := again.mesh.surface_get_arrays(1)
	_check(fitted[Mesh.ARRAY_VERTEX] == points and again.get_blend_shape_value(index) == 1.0, "outfit or reload changed the cut")
	restored.free()
	person.free()


func _headwear() -> void:
	for piece in ["ruin_drake_helm", "reed_hat"]:
		var recipe := {"version": 3, "skin": "skin_male_light"}
		var session := {}
		if piece == "reed_hat":
			session["head"] = piece
		else:
			recipe["equipment"] = {"head": piece}
		var person := CharacterFactory.build(recipe, session)
		var face := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(person))
		var kit := face.mesh
		add_child(person)
		_check(kit == face.mesh, "hair through " + piece)
		person.free()


func _project(points: PackedVector3Array, profile: bool) -> PackedInt32Array:
	var heights := PackedInt32Array()
	heights.resize(64)
	for p in points:
		var col := roundi(32.0 + (p.z if profile else p.x) * (64.0 / 0.36))
		if col >= 0 and col < 64:
			heights[col] = maxi(heights[col], roundi(p.y * (64.0 / 0.36)))
	return heights


func _check(ok: bool, message: String) -> void:
	if not ok and _failure.is_empty():
		_failure = message


## A packed visitor enters the scene before distance selection. Keep the
## original pair for that selection. Never replace its cheaper far mesh.
func _visitor() -> void:
	var model := CharacterFactory.build({
		"version": 3, "skin": "skin_male_deep",
		"equipment": {"torso": "shirt_ragged", "legs": "pants_wool", "feet": "shoes_cloth"},
	})
	for child in model.find_children("*", "", true, false):
		child.owner = model
	var packed := PackedScene.new()
	_check(packed.pack(model) == OK, "could not pack visitor")
	model.free()
	var visitor := packed.instantiate()
	add_child(visitor)
	var face := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(visitor))
	var original := face.mesh
	var cut: Node
	for child in visitor.get_children():
		if child.has_method("_check_cut"):
			cut = child
	if cut == null:
		_failure = "missing visitor cut"
		visitor.free()
		return
	cut.call("_check_cut")
	var near := face.mesh
	_check(near != original and near.get_surface_count() == 2, "visitor needs a single eye pass")
	_check(near.surface_get_array_len(1) <= original.surface_get_array_len(1), "visitor eye vertex budget")
	var before := RenderingServer.mesh_get_surface(original.get_rid(), 0)
	var after := RenderingServer.mesh_get_surface(near.get_rid(), 0)
	_check(before.get("lods", []) == after.get("lods", []), "hair changed the distance cut of the skin")
	var far := original.duplicate() as ArrayMesh
	face.mesh = far
	cut.call("_check_cut")
	_check(face.mesh == far, "restored a distant cut")
	face.mesh = original
	cut.call("_check_cut")
	_check(face.mesh == near, "rebuilt the same locks after walking away")
	visitor.free()
