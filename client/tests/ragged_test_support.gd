class_name RaggedTestSupport
extends RefCounted
## A real woven garment fixture for independently controlled ablations.


static func select_refined_wrap() -> Dictionary:
	var flags := [RaggedDrape.FLAG_ENV, RaggedDrape.REFINEMENT_FLAG_ENV]
	var previous := TestEnvironment.snapshot(flags)
	for flag: String in flags:
		OS.set_environment(flag, "1")
	return previous


## Compare a composed character with its original imported meshes while
## preserving the exact pose and morph weights produced by the compositor.
static func restore_imported_wrap(character: Node3D) -> void:
	var skeleton := CharacterFactory.find_skeleton(character)
	var garment := skeleton.get_node_or_null("Equip_loincloth_ragged") as MeshInstance3D
	if garment != null:
		_restore_imported_mesh(garment, RaggedDrape.SOURCE_META)
	_restore_imported_mesh(CharacterFactory.find_skinned_mesh(skeleton), RaggedDrape.SKIN_SOURCE_META)


static func _restore_imported_mesh(instance: MeshInstance3D, source_meta: String) -> void:
	if not instance.has_meta(source_meta):
		return
	var source := instance.get_meta(source_meta) as ArrayMesh
	var weights := PackedFloat32Array()
	for index in instance.mesh.get_blend_shape_count():
		weights.append(instance.get_blend_shape_value(index))
	instance.mesh = source
	for index in weights.size():
		instance.set_blend_shape_value(index, weights[index])
	instance.remove_meta(source_meta)


static func preview_fixture() -> Dictionary:
	var character := CharacterFactory.build(CharacterFactory.load_recipe("res://recipes/wanderer.json"))
	var garment := CharacterFactory.find_skeleton(character).get_node("Equip_loincloth_ragged") as MeshInstance3D
	return {"character": character, "garment": garment, "mesh": garment.mesh,
		"preview": garment.get_active_material(0)}


## An ablation must preserve the live mesh and common render settings.
static func retained_settings(garment: MeshInstance3D, mesh: Mesh, preview: StandardMaterial3D, ablation: StandardMaterial3D) -> bool:
	return ablation != preview and garment.get_active_material(0) == preview and garment.mesh == mesh \
		and ablation.albedo_color == preview.albedo_color and ablation.normal_scale == preview.normal_scale \
		and ablation.cull_mode == preview.cull_mode and ablation.transparency == preview.transparency \
		and ablation.texture_filter == preview.texture_filter and ablation.texture_repeat == preview.texture_repeat \
		and ablation.roughness == preview.roughness


static func release_fixture(fixture: Dictionary) -> void:
	(fixture["character"] as Node).free()
