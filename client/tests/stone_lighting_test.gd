extends Node
## Measure which light passes can reach each outdoor batch. Keep the
## entrance and shrine lit and the cave torches working on people inside.


func _ready() -> void:
	OS.set_environment("WAR_GROUND_PLATES", "1")
	OS.unset_environment("WAR_REGION_STONE")
	var world := WorldGen.new()
	add_child(world)
	var cave := world.get_node("StarterCave") as CaveSystemGen
	var mouth: Vector3 = cave.last_layout[&"mouth"]
	var shrine := world.get_node("WardensShrine")
	var sources := shrine.find_children("*", "OmniLight3D", true, false)
	if sources.size() != 1:
		_fail("missing shrine control")
		return
	var brazier := sources[0] as OmniLight3D
	var brazier_mask := brazier.light_cull_mask
	var sun := DirectionalLight3D.new()
	world.add_child(sun)
	var torches := cave.find_children("*", "OmniLight3D", true, false)
	for raised in [true, false, true]:
		world.set_ground_plates_enabled(raised)
		var layer := (world.get_node("Terrain") as GeometryInstance3D).layers
		for path: String in [WorldGen.DISTANT_LAND_NODE, WorldGen.GROUND_PLATES_NODE,
				WorldGen.GROUND_PLATE_RUBBLE_NODE]:
			if (world.get_node(path) as GeometryInstance3D).layers != layer:
				_fail("outdoor lighting missed " + path)
				return
		if not (brazier.light_cull_mask & layer and sun.light_cull_mask & layer):
			_fail("the shrine or sun lost the outdoor ground")
			return
		var skipped := 0
		for light: OmniLight3D in torches:
			var reach := cave.to_local(light.global_position).x + light.omni_range
			var reaches := reach + CaveSystemGen.HULL_ROCK + CaveSystemGen.SMIN_K >= mouth.x
			var receives := (light.light_cull_mask & layer) != 0
			if not light.shadow_enabled or (light.light_cull_mask & 1) == 0:
				_fail("torch lost interior light or shadows")
				return
			if not receives:
				skipped += 1
				if reaches or not raised:
					_fail("a torch at the opening or in the ordinary world lost the ground")
					return
		if raised and skipped != 3:
			_fail("expected separate interior and entrance lighting")
			return
		if not raised and layer != 1:
			_fail("ordinary ground did not return to layer one")
			return
		print("Raised ", raised, " skipped ", skipped, " of ", torches.size(), " torches")
	cave.rebuild()
	torches = cave.find_children("*", "OmniLight3D", true, false)
	var count := 0
	for light: OmniLight3D in torches:
		if (light.light_cull_mask & (world.get_node("Terrain") as GeometryInstance3D).layers) == 0:
			count += 1
	if count != 3:
		_fail("a cave rebuild lost the separation between buried and entrance torches")
		return
	# Changing region mode while opting out frees the overlay first.
	world.set_ground_plates_enabled(false, true)
	for path: String in ["Terrain", WorldGen.DISTANT_LAND_NODE]:
		if (world.get_node(path) as GeometryInstance3D).layers != 1:
			_fail("switching both options left " + path + " on the preview layer")
			return
	for light: OmniLight3D in torches:
		if light.light_cull_mask != brazier_mask:
			_fail("switching both options left a cave light masked")
			return
	print("TEST PASS: exterior lighting on boot and after both preview toggles")
	get_tree().quit(0)


func _fail(reason: String) -> void:
	print("TEST FAIL: " + reason)
	get_tree().quit(1)
