class_name WardrobeGear
extends RefCounted
## Opt-in looks for this player session. Equipment names in a character recipe
## must already be readable on the retained rollback build (docs/design/save-data.md).
## Keep the cosmetic layer separate all the way through composition.

const PIECES := {
	"cinder_jack": {"slot": "torso", "layer": "clothing", "hide_shape": "equip_hide_shirt_ragged"},
	"kiln_mantle": {"slot": "torso", "layer": "clothing", "hide_shape": "equip_hide_shirt_ragged"},
	"fen_breeches": {"slot": "legs", "layer": "clothing"},
	"shard_chausses": {"slot": "legs", "layer": "clothing"},
	"rime_greaves": {"slot": "feet", "layer": "armor", "hide_shape": "equip_hide_boots_worn"},
	"reed_hat": {"slot": "head", "layer": "armor"},
	"bell_bracers": {"slot": "hands", "layer": "armor"},
	"thorn_guards": {"slot": "hands", "layer": "armor"},
	"knot_sash": {"slot": "waist", "layer": "armor"},
	"toll_belt": {"slot": "waist", "layer": "armor"},
	"plate_girdle": {"slot": "waist", "layer": "armor"},
	"ferry_apron": {"slot": "pelvis", "layer": "clothing"},
	"split_kilt": {"slot": "pelvis", "layer": "clothing"},
	"brass_tassets": {"slot": "pelvis", "layer": "clothing"},
	"kiln_torc": {"slot": "neck", "layer": "clothing"},
	"shard_collar": {"slot": "neck", "layer": "clothing"},
	"tide_chain": {"slot": "neck", "layer": "clothing"},
	"slag_signet_l": {"slot": "ring_l", "layer": "clothing"},
	"thorn_band_l": {"slot": "ring_l", "layer": "clothing"},
	"moon_loop_l": {"slot": "ring_l", "layer": "clothing"},
	"slag_signet_r": {"slot": "ring_r", "layer": "clothing"},
	"thorn_band_r": {"slot": "ring_r", "layer": "clothing"},
	"moon_loop_r": {"slot": "ring_r", "layer": "clothing"},
	"sun_dial_1": {"slot": "trinket_1", "layer": "clothing"},
	"rift_bell_1": {"slot": "trinket_1", "layer": "clothing"},
	"fang_fan_1": {"slot": "trinket_1", "layer": "clothing"},
	"sun_dial_2": {"slot": "trinket_2", "layer": "clothing"},
	"rift_bell_2": {"slot": "trinket_2", "layer": "clothing"},
	"fang_fan_2": {"slot": "trinket_2", "layer": "clothing"},
}
const JEWELLERY := ["neck", "ring_l", "ring_r", "trinket_1", "trinket_2"]
const FINISH := preload("res://shaders/salvage.gdshader")

static var _patterns := {}
static var _finished_meshes := {}
static var _cloth_maps: Array[Texture2D] = []


static func visible_pieces(equipment: Dictionary, wardrobe: Dictionary) -> PackedStringArray:
	var worn := CharacterFactory.pieces_to_wear(equipment)
	if wardrobe.is_empty():
		return worn
	var registry := CharacterFactory.equipment_registry()
	var choices := {"base": {}, "clothing": {}, "armor": {}}
	for name: String in worn:
		var piece: Dictionary = registry.pieces[name]
		var replacement: Dictionary = PIECES.get(wardrobe.get(piece.slot, ""), {})
		if replacement.get("slot") == piece.slot and (replacement.layer == piece.layer \
				or replacement.layer in piece.get("occluded_by", [])):
			continue
		choices[piece.layer][piece.slot] = name
	for slot: String in wardrobe:
		var name: String = wardrobe[slot]
		if PIECES.has(name) and PIECES[name].slot == slot:
			choices[PIECES[name].layer][slot] = name
	worn.clear()
	for layer: String in CharacterFactory.LAYERS:
		for slot: String in registry.slots:
			if slot in ["ring_l", "ring_r"] and choices.armor.get("hands") == "ashen_bindings":
				continue
			if slot == "neck" and choices.clothing.get("torso") == "kiln_mantle":
				continue
			if slot in choices[layer]:
				worn.append(choices[layer][slot])
	return worn


static func garment(name: String) -> MeshInstance3D:
	if not _patterns.has(name):
		var source := SalvageJewels.build(name) if PIECES[name].slot in JEWELLERY else SalvageClothes.build(name)
		if source == null:
			push_error("No pattern for %s" % name)
			return null
		_patterns[name] = {"mesh": source.mesh, "skin": source.skin}
		source.free()
	var result := MeshInstance3D.new()
	result.mesh = _patterns[name].mesh
	result.skin = _patterns[name].skin
	result.skeleton = NodePath("..")
	return result


static func fit(skeleton: Skeleton3D, body: MeshInstance3D) -> void:
	var meshes := {}
	for child in skeleton.get_children():
		if child is MeshInstance3D and String(child.name).begins_with(CharacterFactory.EQUIP_PREFIX):
			meshes[String(child.name).trim_prefix(CharacterFactory.EQUIP_PREFIX)] = child
	SalvageClothes.overlap(meshes, body)


static func material(tint: Color, metal := 0.0, roughness := 0.74, wear := 0.25) -> ShaderMaterial:
	var finish := ShaderMaterial.new()
	finish.shader = FINISH
	finish.set_shader_parameter("tint", tint)
	finish.set_shader_parameter("metal", metal)
	finish.set_shader_parameter("roughness", roughness)
	finish.set_shader_parameter("wear", wear)
	return finish


## Use both UV channels to retain a seam-free three-dimensional coordinate
## in metres. The loom and pitting travel with the original cut as it bends.
static func surface_coordinates(arrays: Array) -> void:
	var plane := PackedVector2Array()
	var depth := PackedVector2Array()
	for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		plane.append(Vector2(point.x, point.y))
		depth.append(Vector2(point.z, 0.0))
	arrays[Mesh.ARRAY_TEX_UV] = plane
	arrays[Mesh.ARRAY_TEX_UV2] = depth


## Retain the original four undyed pieces and their imported colours.
## Share the finished derivatives across temporary unparented
## dress forms as well as worn and pictured instances.
## The kit itself (including all existing hide shapes) is immutable.
static func finish_kit(id: String, garment_mesh: MeshInstance3D) -> void:
	if id not in ["shirt_ragged", "pants_wool", "shoes_cloth", "boots_worn"]:
		return
	if id in _finished_meshes:
		garment_mesh.mesh = _finished_meshes[id]
		return
	if _cloth_maps.is_empty():
		_cloth_maps = _wear_maps()
	var surface := garment_mesh.get_active_material(0).duplicate() as StandardMaterial3D
	surface.albedo_texture = _cloth_maps[0]
	surface.normal_texture = _cloth_maps[1]
	surface.normal_enabled = true
	surface.normal_scale = 0.62 if id == "boots_worn" else 0.95
	surface.roughness_texture = _cloth_maps[2]
	surface.roughness = 0.75 if id == "boots_worn" else 1.0
	surface.texture_repeat = false
	var dressed := garment_mesh.mesh.duplicate() as ArrayMesh
	dressed.surface_set_material(0, surface)
	_finished_meshes[id] = dressed
	garment_mesh.mesh = dressed


static func _wear_maps() -> Array[Texture2D]:
	const SIZE := 256
	var albedo := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var relief := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_R8)
	var rough := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_R8)
	var noise := FastNoiseLite.new()
	noise.seed = 1985
	noise.frequency = 0.032
	for y in SIZE:
		for x in SIZE:
			var stain := noise.get_noise_2d(x, y)
			var fibre := noise.get_noise_2d(x * 13, y * 13)
			var crease := pow(0.5 + 0.5 * sin(y * 0.21 + sin(x * 0.058) + stain), 6.0)
			var shade := 0.90 + stain * 0.21 + fibre * 0.14 - crease * 0.09
			albedo.set_pixel(x, y, Color(shade, shade, shade))
			relief.set_pixel(x, y, Color(0.58 - crease * 0.22 + 0.17 * fibre, 0, 0))
			rough.set_pixel(x, y, Color(0.86 + fibre * 0.23 + stain * 0.12, 0, 0))
	relief.bump_map_to_normal_map(1.7)
	albedo.generate_mipmaps()
	relief.generate_mipmaps(true)
	rough.generate_mipmaps()
	return [ImageTexture.create_from_image(albedo), ImageTexture.create_from_image(relief),
		ImageTexture.create_from_image(rough)]
