extends Node
## A face finish may never become a shape. Compare the kit positions and
## every writable basis vector. Their affine mixes include the positions
## between slider stops as well as both ends.

var _problem := ""
var _atlas: Texture2D


func _ready() -> void:
	var source := (load(CharacterFactory.KIT_SCENE_PATH) as PackedScene).instantiate()
	var original := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(source)).mesh
	for skin: String in CharacterFactory.skins_registry().skins:
		var recipe := {"version": 3, "skin": skin}
		var person := CharacterFactory.build(recipe)
		var mesh := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(person))
		var material := mesh.get_active_material(0) as StandardMaterial3D
		_check(material.detail_enabled and material.detail_uv_layer == BaseMaterial3D.DETAIL_UV_2,
			skin + " lost the face chart")
		_check(material.detail_mask != null if skin.ends_with("_aged") else material.detail_mask == null,
			skin + " has the wrong weathering")
		if _atlas == null:
			_compare(original, mesh.mesh)
			_surfaces(material, mesh)
			_atlas = material.detail_albedo
		else:
			_check(material.detail_albedo == _atlas, "created a private face texture for " + skin)
		var observed: WeakRef = weakref(material)
		material = null
		person.free()
		_check(observed.get_ref() == null, "kept the last wearer's skin " + skin)
	source.free()
	_check_distance()
	if not _problem.is_empty() or _atlas == null:
		print("TEST FAIL — face finish: " + _problem)
		get_tree().quit(1)
		return
	print("TEST PASS — one shared face finish, eye response and all slider targets retain their identity")
	get_tree().quit()


func _compare(raw: ArrayMesh, worn: ArrayMesh) -> void:
	var original := raw.surface_get_arrays(0)
	var finished := worn.surface_get_arrays(0)
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		_check(original[slot] == finished[slot], "changed the original skin channel %d" % slot)
	var chart: PackedVector2Array = finished[Mesh.ARRAY_TEX_UV2]
	_check(chart == FaceFinish.coordinates(original) and chart.size() == original[Mesh.ARRAY_VERTEX].size(),
		"the second atlas no longer follows the original UVs")
	var targets := raw.surface_get_blend_shape_arrays(0)
	var actual := worn.surface_get_blend_shape_arrays(0)
	for i in raw.get_blend_shape_count():
		var key: StringName = raw.get_blend_shape_name(i)
		if key.begins_with("equip_hide_"):
			continue
		_check(worn.get_blend_shape_name(i) == key and targets[i][Mesh.ARRAY_VERTEX] == actual[i][Mesh.ARRAY_VERTEX],
			"modified slider " + String(key))


func _surfaces(skin: StandardMaterial3D, body: MeshInstance3D) -> void:
	for texture: Texture2D in [skin.detail_albedo, skin.detail_normal, skin.roughness_texture]:
		_check(texture != null and texture.get_image().has_mipmaps(), "detail lacks a mip chain")
	var pigment := skin.detail_albedo.get_image()
	var shine := skin.roughness_texture.get_image()
	_check(pigment.get_pixel(158, 194).g < pigment.get_pixel(158, 159).g - 0.18,
		"brow is indistinguishable from the forehead")
	_check(shine.get_pixel(222, 132).r < shine.get_pixel(220, 115).r - 0.10,
		"nose and cheek have the same finish")
	var eye := body.get_active_material(1) as StandardMaterial3D
	_check(eye != null and eye.albedo_texture != null and eye.roughness < 0.35, "missing wet cornea")
	_check(eye.diffuse_mode == skin.diffuse_mode and eye.detail_enabled == skin.detail_enabled,
		"eye and skin no longer share the material features")
	_check(Eyes._colour(Vector2.ZERO).r < Eyes._colour(Vector2(0, 0.3)).r, "no pupil")
	_check(Eyes._colour(Vector2(0, -0.5)).r < Eyes._colour(Vector2(0, 0.5)).r, "no lid shadow")


func _check(ok: bool, message: String) -> void:
	if not ok and _problem.is_empty():
		_problem = message


func _check_distance() -> void:
	var player := Player.new()
	add_child(player)
	for preset in ["wanderer", "brute"]:
		var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/%s.json" % preset)
		player.set_character(recipe)
		var worn := player.character_mesh()
		var portrait := CharacterFactory.build(recipe)
		add_child(portrait)
		var display := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(portrait))
		_check(worn.mesh == display.mesh, "different models for the same outfit")
		_check(display.lod_bias > 100.0 and is_equal_approx(worn.lod_bias, 1.0), "wrong distance policy")
		var mesh := worn.mesh as ArrayMesh
		var data := mesh.surface_get_arrays(0)
		var original: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var single := data.duplicate()
		single[Mesh.ARRAY_INDEX] = original.slice(0, 3)
		_check(FaceFinish.distant(single).is_empty(), "reduced a single triangle")
		var choices := FaceFinish.distant(data)
		_check(choices.size() == 1, "missing distance view")
		var drawn := {}
		for corner in original:
			drawn[corner] = true
		for distance: float in choices:
			var far: PackedInt32Array = choices[distance]
			_check(distance >= 0.008 and far.size() > 0 and far.size() < original.size() / 2, "wrong reduction")
			for corner in far:
				_check(drawn.has(corner), "distant mesh uses a hidden vertex")
		_check(data[Mesh.ARRAY_INDEX] == original, "lost the close-up surface")
		portrait.free()
	player.free()
