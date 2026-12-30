extends "res://tests/boolean_verdict.gd"
## Compare the actual shirt on either side of entering the scene. The
## historical reader hashes the unmounted pattern, including all its points.
const ORIGINAL := preload("res://tests/historical/character_factory_v4.gd")


func _ready() -> void:
	var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/wanderer.json")
	var saved := recipe.duplicate(true)
	var person := CharacterFactory.build(recipe)
	var rig := CharacterFactory.find_skeleton(person)
	var shirt := rig.get_node("Equip_shirt_ragged") as MeshInstance3D
	var pants := rig.get_node("Equip_pants_wool") as MeshInstance3D
	var raw := shirt.mesh
	_check(shirt.get_surface_override_material(0) == null, true, "pattern overrides the shirt material")
	var identity := ORIGINAL.fingerprint(person)
	var worn := CharacterFactory.garment_mesh("shirt_ragged")
	var arrays := pants.mesh.surface_get_arrays(0)
	var waist := -INF
	for i in arrays[Mesh.ARRAY_INDEX]:
		waist = maxf(waist, arrays[Mesh.ARRAY_VERTEX][i].y)
	_check(waist < 0.96, true, "fold treated as the pattern edge")
	_check(raw.surface_get_array_len(0) < worn.mesh.surface_get_array_len(0), true, "hem entered the saved fit")
	add_child(person)
	_check(shirt.get_surface_override_material(0) == null, true, "wearer overrides the shirt material")
	_check(shirt.get_active_material(0) == worn.get_active_material(0), true, "lost the shared shirt finish")
	# A worn copy has its own distance indices. Compare two dressed people
	# and the actual fold, including its indices, against the unworn sample.
	var other := CharacterFactory.build(recipe)
	add_child(other)
	var twin := CharacterFactory.find_skeleton(other).get_node("Equip_shirt_ragged") as MeshInstance3D
	_check(shirt.mesh == twin.mesh and shirt.mesh.get_surface_count() == 1, true, "shirt lost its shared fold")
	var pattern := worn.mesh.surface_get_arrays(0)
	var cloth := shirt.mesh.surface_get_arrays(0)
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_INDEX]:
		_check(cloth[slot].slice(0, pattern[slot].size()) == pattern[slot], true, "worn fold differs from sample")
	other.free()
	_check(CharacterFactory.fingerprint(person) == identity, true, "dressing changed the historical identity")
	_check(recipe == saved, true, "recipe changed")
	person.free()
	worn.free()
	if not _failed:
		print("TEST PASS — one worn shirt, original waist and unchanged identity")
		get_tree().quit()
