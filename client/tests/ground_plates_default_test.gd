extends Node
## Boot without a launcher override, then compare with the explicit raised world.


func _ready() -> void:
	OS.unset_environment("WAR_GROUND_PLATES")
	OS.unset_environment("WAR_REGION_STONE")
	var world := WorldGen.new()
	add_child(world)
	if world.ground_plates_step_height() <= 0.0 or not world.has_node(WorldGen.GROUND_PLATES_BODY) \
			or not world.has_node(WorldGen.GROUND_PLATE_RUBBLE_NODE):
		_fail("a normal launch is missing walkable stone or its rubble")
		return
	for path: String in ["Terrain", WorldGen.GROUND_PLATES_NODE, "StarterCave/TerrainContact"]:
		var surface := world.get_node(path) as MeshInstance3D
		var material := surface.mesh.surface_get_material(0) as ShaderMaterial
		if material == null or material.get_shader_parameter("plates_enabled") != true \
				or material.get_shader_parameter("region_stone_enabled") != false:
			_fail(path + " did not start with the ordinary raised stone treatment")
			return
	OS.set_environment("WAR_GROUND_PLATES", "1")
	var raised := WorldGen.new()
	add_child(raised)
	if raised.ground_plate_tops() != world.ground_plate_tops() \
			or raised.ground_plate_rubble != world.ground_plate_rubble \
			or raised.visible_foliage_placements != world.visible_foliage_placements:
		_fail("the default changed slab footprints, rubble or foliage from the explicit raised world")
		return
	print("TEST PASS: ordinary launch matches explicit stone and keeps regional changes off")
	get_tree().quit(0)


func _fail(reason: String) -> void:
	print("TEST FAIL: " + reason)
	get_tree().quit(1)
