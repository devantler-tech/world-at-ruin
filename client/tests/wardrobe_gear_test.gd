extends "res://tests/boolean_verdict.gd"
## Exercise the same composition path as the real player. Distinct rest
## geometry is a floor. A human judges silhouette and fit in the picture sets.

const SAVED := {
	"torso": "shirt_ragged", "legs": "pants_wool", "hands": "ashen_bindings",
	"feet": ["shoes_cloth", "boots_worn"], "head": ["relic_goggles", "ruin_drake_helm"],
}


func _ready() -> void:
	var kit := CharacterFactory.equipment_registry()
	var writer: Dictionary = CharacterCreator.writer_vocabulary().equipment
	var groups := {}
	for slot: String in kit.slots:
		groups[slot] = CharacterCreator._pieces_in_slot(kit, slot)
	for id: String in WardrobeGear.PIECES:
		var piece: Dictionary = WardrobeGear.PIECES[id]
		_check(id in writer or id in kit.pieces, false, id + " entered the save vocabulary")
		var attempted := {"version": 4, "equipment": {piece.slot: id}}
		_check(CharacterCreator.writer_vocabulary_problem({}, attempted).is_empty(), false, id + " cannot be saved")
		_check(piece.slot in groups, true, id + " needs a real slot")
		_check(piece.layer in ["clothing", "armor"], true, id + " layer")
		_check(id in CreatorNames.NAMES, true, id + " label")
		for field: String in piece:
			_check(field in ["slot", "layer", "hide_shape"], true, id + " must be cosmetic")
		groups[piece.slot].append(id)
	for slot: String in groups:
		var ids: Array = groups[slot]
		_check(ids.size() >= 3, true, slot + " needs three selectable pieces")
		var geometry := {}
		for id: String in ids:
			var garment := CharacterFactory.garment_mesh(id)
			var signature := _geometry(garment, id)
			_check(signature in geometry, false, id + " must have a different cut")
			geometry[signature] = id
			garment.free()
	for n in 3:
		var outfit := {}
		for slot: String in groups:
			var id: String = groups[slot][n]
			if id in WardrobeGear.PIECES:
				outfit[slot] = id
		_wear(outfit)
	# The mantle and the saved bindings hide some accessories in the
	# first three outfits. Exercise those pieces uncovered as well.
	_wear({"hands": "bell_bracers", "neck": "tide_chain", "ring_l": "slag_signet_l", "ring_r": "slag_signet_r"})
	_coverage()
	if not _failed:
		print("TEST PASS — wardrobe cuts, body morphs, layering and unchanged equipment")
		get_tree().quit(0)


func _geometry(garment: MeshInstance3D, id: String) -> Array:
	var signature := []
	var mesh := garment.mesh as ArrayMesh
	_check(garment.skin != null and mesh.get_surface_count() > 0, true, id + " skinned")
	for surface in mesh.get_surface_count():
		var data := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		signature.append(hash(points))
		if id not in WardrobeGear.PIECES:
			continue
		_check(points.size() >= 3 and data[Mesh.ARRAY_INDEX].size() >= 3, true, id + " triangles")
		_check(data[Mesh.ARRAY_WEIGHTS].size() >= points.size() * 4, true, id + " weights")
		for channel in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			_check(data[channel].size() == points.size(), true, id + " finish coordinates")
		var material := garment.get_active_material(surface) as ShaderMaterial
		_check(material != null and material.shader == WardrobeGear.FINISH, true, id + " relief")
	if id in ["shirt_ragged", "pants_wool", "shoes_cloth", "boots_worn"]:
		var surface := garment.get_active_material(0) as StandardMaterial3D
		_check(garment.get_surface_override_material(0) == null, true, id + " stays independent of skin")
		_check(surface.normal_enabled and surface.normal_texture != null, true, id + " woven relief")
		_check(surface.albedo_texture != null and surface.roughness_texture != null, true, id + " wear")
	if id in SalvageClothes.WRAPS:
		_check_panels(garment, mesh, id)
	return signature


## Cropping the fitted lining must not move the morph anchors used for the
## outer panels. A shared vertex array used to pull the hem up to the lining.
func _check_panels(garment: MeshInstance3D, mesh: ArrayMesh, id: String) -> void:
	var rest := INF
	var slim := INF
	var heavy := INF
	for surface in range(1, mesh.get_surface_count()):
		var targets := mesh.surface_get_blend_shape_arrays(surface)
		rest = minf(rest, _lowest(mesh.surface_get_arrays(surface)))
		slim = minf(slim, _lowest(targets[garment.find_blend_shape_by_name("body_slim")]))
		heavy = minf(heavy, _lowest(targets[garment.find_blend_shape_by_name("body_heavy")]))
	_check(absf(rest - slim) < 0.045 and absf(rest - heavy) < 0.045, true, id + " hem stays below lining")


func _lowest(arrays: Array) -> float:
	var low := INF
	for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		low = minf(low, point.y)
	return low


func _wear(outfit: Dictionary) -> void:
	var recipe := {"version": 4, "shapes": {"body_slim": 1.2}, "equipment": SAVED.duplicate(true)}
	var before := recipe.duplicate(true)
	var person := CharacterFactory.build(recipe, outfit)
	_check(person != null, true, "build a dressed character")
	if person == null:
		return
	var skeleton := CharacterFactory.find_skeleton(person)
	var body := CharacterFactory.find_skinned_mesh(skeleton)
	CharacterFactory.set_shape_weight(person, "body_heavy", 0.6)
	var shown := WardrobeGear.visible_pieces(SAVED, outfit)
	for id in shown:
		var piece := skeleton.get_node_or_null(CharacterFactory.EQUIP_PREFIX + id) as MeshInstance3D
		_check(piece != null, true, id + " assembled")
		if id not in WardrobeGear.PIECES or piece == null:
			continue
		_check(piece.visible, true, id + " visible")
		for index in body.mesh.get_blend_shape_count():
			var shape: String = body.mesh.get_blend_shape_name(index)
			if not shape.begins_with(CharacterFactory.HIDE_SHAPE_PREFIX):
				_check(piece.find_blend_shape_by_name(shape) >= 0, true, id + " follows " + shape)
		_check(is_equal_approx(piece.get("blend_shapes/body_slim"), 1.2), true, id + " initial fit")
		_check(is_equal_approx(piece.get("blend_shapes/body_heavy"), 0.6), true, id + " live fit")
		var copy := WardrobeGear.garment(id)
		_check(is_zero_approx(copy.get("blend_shapes/body_slim")), true, id + " private weights")
		copy.free()
	_check(recipe == before, true, "fitting must not edit a recipe")
	person.free()


func _coverage() -> void:
	var plain := CharacterFactory.pieces_to_wear(SAVED)
	var outfit := {"head": "reed_hat", "feet": "rime_greaves", "ring_l": "moon_loop_l",
		"torso": "kiln_mantle", "neck": "kiln_torc"}
	var visible := WardrobeGear.visible_pieces(SAVED, outfit)
	for hidden in ["shoes_cloth", "boots_worn", "relic_goggles", "ruin_drake_helm",
			"shirt_ragged", "moon_loop_l", "kiln_torc"]:
		_check(hidden in visible, false, hidden + " covered")
	for worn in ["reed_hat", "rime_greaves", "kiln_mantle", "ashen_bindings", "loincloth_ragged"]:
		_check(worn in visible, true, worn + " survives composition")
	outfit.hands = "bell_bracers"
	outfit.erase("torso")
	visible = WardrobeGear.visible_pieces(SAVED, outfit)
	_check("kiln_torc" in visible and "moon_loop_l" in visible, true, "uncover accessories")
	_check(WardrobeGear.visible_pieces(SAVED, {"hands": "reed_hat"}) == plain, true, "wrong slot ignored")
	_check(WardrobeGear.visible_pieces(SAVED, {}) == plain, true, "recover exact saved outfit")
