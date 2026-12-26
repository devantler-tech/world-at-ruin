extends Node
## The sliders called "Female" and "Male" give the bodies they name (#2027).
## The bodies are measured, because the kit's own names are the wrong way round.
##
## Run: godot --headless --path client res://tests/creator_body_names_test.tscn

var _failed := false


func _ready() -> void:
	var person := CharacterFactory.build({"version": 3})
	var mesh := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(person)).mesh as ArrayMesh
	var bodies := {}
	for shape in mesh.get_blend_shape_count():
		var label := CreatorNames.label(mesh.get_blend_shape_name(shape))
		if label in ["Female", "Male"]:
			_check(label not in bodies, "'%s' names two sliders" % label)
			bodies[label] = _measure(mesh, shape)
	person.free()
	_check(bodies.size() == 2, "both sliders exist")
	if not _failed:
		var female: Dictionary = bodies["Female"]
		var male: Dictionary = bodies["Male"]
		_check(female["hips"] / female["waist"] > male["hips"] / male["waist"] + 0.1,
			"'Female' has the rounder hips: %s, %s" % [female, male])
		_check(female["shoulders"] < male["shoulders"] - 0.01, "'Male' has the broader shoulders: %s, %s" % [female, male])
		_check(female["height"] < male["height"] - 0.05, "'Male' is taller: %s, %s" % [female, male])
	if not _failed:
		print("TEST PASS — the Female and Male sliders give the bodies they name")
	get_tree().quit(1 if _failed else 0)


## Half widths and height of the body with one shape at full strength.
func _measure(mesh: ArrayMesh, shape: int) -> Dictionary:
	var rest: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var shaped: PackedVector3Array = mesh.surface_get_blend_shape_arrays(0)[shape][Mesh.ARRAY_VERTEX]
	var relative := mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE
	var size := {"height": 0.0, "shoulders": 0.0, "waist": 0.0, "hips": 0.0}
	for i in rest.size():
		var point := shaped[i] + (rest[i] if relative else Vector3.ZERO)
		var at := rest[i]
		size["height"] = maxf(size["height"], point.y)
		# Leaves out the arms, which hang further from the middle.
		if absf(at.x) > 0.25:
			continue
		if at.y > 0.82 and at.y < 0.92:
			size["hips"] = maxf(size["hips"], absf(point.x))
		elif at.y > 1.02 and at.y < 1.1:
			size["waist"] = maxf(size["waist"], absf(point.x))
		elif at.y > 1.33 and at.y < 1.4:
			size["shoulders"] = maxf(size["shoulders"], absf(point.x))
	return size


func _check(ok: bool, what: String) -> void:
	if not ok and not _failed:
		_failed = true
		print("TEST FAIL — ", what)
