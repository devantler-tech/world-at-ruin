extends "res://tests/boolean_verdict.gd"
## Read the actual shared map and the installed pose. A list of names or an
## expression calculator that never reaches the material cannot pass.


func _ready() -> void:
	var pigment: Texture2D
	var brows := {}
	var mouths := {}
	var apertures := {}
	var lens := Camera3D.new()
	add_child(lens)
	lens.position = Vector3(0, 1.5, 2)
	lens.make_current()
	for preset in ["wanderer", "villager", "elder", "brute"]:
		var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/%s.json" % preset)
		var saved := recipe.duplicate(true)
		var person := CharacterFactory.build(recipe)
		add_child(person)
		var head := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(person))
		var skin := head.get_active_material(0) as StandardMaterial3D
		if pigment == null:
			pigment = skin.detail_albedo
		_check(pigment == skin.detail_albedo, true, "unshared expressions")
		var image := pigment.get_image()
		var offset := Vector2i(roundi(skin.uv2_offset.x * image.get_width()),
			roundi(skin.uv2_offset.y * image.get_height()))
		var brow := image.get_region(Rect2i(offset + Vector2i(126, 178), Vector2i(68, 34)))
		var lip := image.get_region(Rect2i(offset + Vector2i(255, 326), Vector2i(25, 30)))
		brows[hash(brow.get_data())] = true
		mouths[hash(lip.get_data())] = true
		var eyes := person.get_node("EyeMotion")
		var rest: Vector3 = eyes.synchronize_to(0.0)
		apertures[rest.z] = true
		_check(rest.z >= 0.0 and rest.z < 0.32, true, "too little visible iris")
		_check(head.get_instance_shader_parameter("eye_pose") == rest, true, "lids not fitted")
		_check(recipe == saved, true, "expression changed a saved value")
		person.free()
		var card := ArchetypePortrait.new()
		add_child(card)
		card.setup(preset)
		card.realize()
		var still := card._body.get_node("EyeMotion")
		_check(not still.is_processing() and still.frame == Vector3(0, 0, rest.z), true, "thumbnail lost its resting lids")
		card.free()
	_check(brows.size() == 4 and mouths.size() == 4 and apertures.size() == 4, true, "repeated expression")
	if not _failed:
		print("TEST PASS — four resting expressions, one chart and no saved changes")
		get_tree().quit()
