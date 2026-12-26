extends Node
## Clothes do not cut through each other (#2024): what another garment covers is
## not drawn, everything else is, and nothing changes shape.
##
## Run: godot --headless --path client res://tests/garment_layers_test.tscn

const SHIRT := {"torso": "shirt_ragged"}
const TROUSERS := {"legs": "pants_wool"}
const BOOTS := {"feet": "boots_worn"}
const BODY := "body"

var _failed := false


func _ready() -> void:
	var bare := _drawn({})
	var shirt := _drawn(SHIRT)
	var trousers := _drawn(TROUSERS)
	var boots := _drawn(BOOTS)
	var all := _drawn(SHIRT.merged(TROUSERS).merged(BOOTS))

	_check(not bare["loincloth_ragged"].is_empty(), "nobody is left without underwear")
	_check(not _drawn(SHIRT.merged(BOOTS))["loincloth_ragged"].is_empty(), "a shirt and boots do not hide the loincloth")
	_check(trousers["loincloth_ragged"].is_empty(), "trousers cover the loincloth")

	_check(_top(boots["boots_worn"]) > 0.35, "boots alone keep their shaft")
	_check(_top(all["boots_worn"]) < 0.15, "the boot shaft ends inside the trousers")
	_check(_top(all["boots_worn"]) > _bottom(all["pants_wool"]), "no gap opens between trousers and boots")
	_check(is_equal_approx(_bottom(all["boots_worn"]), _bottom(boots["boots_worn"])), "the soles stay")

	_check(_top(trousers["pants_wool"]) > 1.0, "trousers alone keep their waistband")
	_check(_top(all["pants_wool"]) < 0.96, "the shirt covers the waistband")
	_check(_top(all["pants_wool"]) > _bottom(all["shirt_ragged"]), "no gap opens between shirt and trousers")
	_check(all["shirt_ragged"] == shirt["shirt_ragged"], "the shirt itself is whole")

	_check(shirt[BODY] == bare[BODY] and trousers[BODY] == bare[BODY], "one garment alone hides no skin")
	var hidden := 0
	var kept := {}
	for corner: Vector3 in all[BODY]:
		kept[corner] = true
	for corner: Vector3 in bare[BODY]:
		if corner not in kept:
			hidden += 1
			_check(absf(corner.x) < 0.3 and corner.y > 0.86 and corner.y < 1.02, "only skin at the waist is left out, not %s" % corner)
	_check(hidden > 0, "skin at the waist is left out")

	var one := CharacterFactory.build({"version": 3})
	var two := CharacterFactory.build({"version": 3, "shapes": {"body_heavy": 1.0}})
	var first := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(one))
	var second := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(two))
	_check(first.mesh == second.mesh, "people share one body model")
	var heavy := second.find_blend_shape_by_name("body_heavy")
	_check(first.get_blend_shape_value(heavy) == 0.0 and second.get_blend_shape_value(heavy) == 1.0, "and still have their own shape")
	one.free()
	two.free()
	if not _failed:
		print("TEST PASS — clothes cover each other instead of cutting through")
	get_tree().quit(1 if _failed else 0)


## The corners of every drawn triangle, per garment and for the body.
func _drawn(equipment: Dictionary) -> Dictionary:
	var person := CharacterFactory.build({"version": 3, "equipment": equipment})
	var out := {}
	for child in CharacterFactory.find_skeleton(person).get_children():
		var garment := child as MeshInstance3D
		if garment == null:
			continue
		var corners := PackedVector3Array()
		if garment.visible:
			var arrays := garment.mesh.surface_get_arrays(0)
			for index: int in arrays[Mesh.ARRAY_INDEX]:
				corners.append(arrays[Mesh.ARRAY_VERTEX][index])
		var piece := String(garment.name)
		out[piece.trim_prefix(CharacterFactory.EQUIP_PREFIX) if piece.begins_with(CharacterFactory.EQUIP_PREFIX) else BODY] = corners
	person.free()
	return out


func _top(corners: PackedVector3Array) -> float:
	return Array(corners).reduce(func(best: float, corner: Vector3) -> float: return maxf(best, corner.y), -INF)


func _bottom(corners: PackedVector3Array) -> float:
	return Array(corners).reduce(func(best: float, corner: Vector3) -> float: return minf(best, corner.y), INF)


func _check(ok: bool, what: String) -> void:
	if not ok and not _failed:
		_failed = true
		print("TEST FAIL — ", what)
