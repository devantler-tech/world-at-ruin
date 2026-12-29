extends Node
## A frame slider must change both the preview and what Wake hands to the save
## writer, even when no mouse drag ends. This scene does not write any files.


func _ready() -> void:
	var player := Player.new()
	var creator := CharacterCreator.new()
	add_child(player)
	add_child(creator)
	var accepted := {}
	creator.applied.connect(func(recipe: Dictionary) -> void: accepted.assign(recipe))
	creator.open(player, {"version": 3}, true)
	creator.expand_all_sections()
	await get_tree().process_frame
	var head := creator._bone_sliders["Head"] as HSlider
	head.grab_focus()
	var original := _head_size(player)
	var key := InputEventKey.new()
	key.keycode = KEY_RIGHT
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_DPAD_RIGHT
	for event: InputEvent in [key, pad]:
		var before := head.value
		_press(event)
		if head.value <= before or not is_equal_approx(_head_size(player), original * head.value):
			_fail("%s moved Head from %s to %s but the preview measured %s" % [
				event.get_class(), before, head.value, _head_size(player) / original])
			return
	var chosen := head.value
	key.keycode = KEY_DOWN
	for step in 3:
		_press(key)
	key.keycode = KEY_ENTER
	_press(key)
	if not is_equal_approx(accepted.get("bone_scale", {}).get("head", 1.0), chosen):
		_fail("Wake did not keep Head at %s" % chosen)
		return
	print("TEST PASS — frame edits by arrow key and D-pad reach the preview and Wake")
	get_tree().quit()


func _head_size(player: Player) -> float:
	var skeleton := CharacterFactory.find_skeleton(player._character_body)
	return skeleton.get_bone_rest(skeleton.find_bone("head")).basis.x.length()


func _press(event: InputEvent) -> void:
	for down in [true, false]:
		event.pressed = down
		Input.parse_input_event(event.duplicate())
		Input.flush_buffered_events()


func _fail(reason: String) -> void:
	push_error("TEST FAIL — " + reason)
	get_tree().quit(1)
