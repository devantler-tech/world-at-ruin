extends Node
## Every garment a player can choose has a picture of itself (#227): the garment
## fills the frame without being cut off, a pair is shown as one, and the creator
## takes one picture per frame and then stops.
## A headless run cannot read pixels, so this checks what is put before the camera.
##
## Run: godot --headless --path client res://tests/garment_picture_test.tscn


func _ready() -> void:
	var offered: Dictionary = CharacterCreator.writer_vocabulary()["equipment"]
	var problem := "no garments to check" if offered.is_empty() else ""
	for piece_name: String in offered:
		if problem == "":
			problem = _check_picture(piece_name)
	if problem == "":
		problem = _check_menus()
	if problem != "":
		print("TEST FAIL: garment picture — %s" % problem)
		get_tree().quit(1)
		return
	print("TEST PASS: garment picture")
	get_tree().quit(0)


func _check_picture(piece_name: String) -> String:
	var picture := GarmentPicture.new()
	picture.setup(piece_name)
	add_child(picture)
	if picture.render_target_update_mode != SubViewport.UPDATE_DISABLED:
		return "%s is drawn before there is anything to see" % piece_name
	if not picture.take() or picture.garment() == null:
		return "%s has no picture" % piece_name
	if picture.render_target_update_mode != SubViewport.UPDATE_ONCE:
		return "%s is in place but never drawn" % piece_name
	var children := picture.get_child_count()
	picture.take()
	if picture.get_child_count() != children:
		return "%s was built twice" % piece_name
	var mesh := picture.garment().mesh
	var camera := picture.get_camera_3d()
	var reach := 0.0
	var slot := String(CharacterFactory.equipment_registry()["pieces"][piece_name]["slot"])
	for surface in mesh.get_surface_count():
		for point: Vector3 in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
			if slot in ["feet", "hands"] and point.x < 0.0:
				continue
			var seen := camera.transform.affine_inverse() * point
			reach = maxf(reach, maxf(absf(seen.x), absf(seen.y)) / (camera.size * 0.5))
			if seen.z >= 0.0:
				return "%s is partly behind the camera" % piece_name
	picture.free()
	if reach > 1.0 or reach < 0.8:
		return "%s reaches %.2f of the way to the edge of its picture" % [piece_name, reach]
	return ""


func _check_menus() -> String:
	var creator := CharacterCreator.new()
	var host := VBoxContainer.new()
	var garments := 0
	for layer: String in ["clothing", "armor"]:
		creator.call("_add_layer_outfit_picker", host, "feet", layer)
		var picker := host.get_child(-1).get_child(1) as OptionButton
		if picker.get_item_icon(0) != null:
			return "the choice that wears nothing has a picture"
		for index in range(1, picker.item_count):
			garments += 1
			if picker.get_item_icon(index) == null:
				return "%s has no picture in its menu" % CreatorNames.saved_name_at(picker, index)
	if garments < 2:
		return "one garment cannot show that pictures are taken one at a time"
	# The portraits come first, then one garment picture for each frame.
	var portrait := ArchetypePortrait.new()
	portrait.setup("wanderer")
	add_child(portrait)
	creator._portraits.append(portrait)
	creator.call("_process", 0.0)
	if not portrait.is_realized or _pictures_taken(creator) != 0:
		return "a garment picture was taken before the portraits were done"
	for frame in range(1, garments + 2):
		creator.call("_process", 0.0)
		if _pictures_taken(creator) != mini(frame, garments):
			return "frame %d left %d pictures taken" % [frame, _pictures_taken(creator)]
	portrait.free()
	host.free()
	creator.free()
	return ""


func _pictures_taken(creator: CharacterCreator) -> int:
	return creator._garment_pictures.filter(
		func(picture: GarmentPicture) -> bool: return picture.is_taken).size()
