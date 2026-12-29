extends Node
## Follow the device that moved focus and the one that reopened the editor.


func _ready() -> void:
	var player := Player.new()
	add_child(player)
	var hud := Hud.new()
	hud.name = "Hud"
	add_child(hud)
	var creator := CharacterCreator.new()
	add_child(creator)
	creator.open(player, {"version": 3}, true)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_DPAD_DOWN
	_press(pad)
	if not _check(creator, InputDevice.PAD):
		return
	creator.queue_free()
	await get_tree().process_frame
	# The re-open event reaches the HUD before the replacement panel exists.
	pad.button_index = JOY_BUTTON_Y
	_press(pad)
	creator = CharacterCreator.new()
	add_child(creator)
	creator.open(player, {"version": 3}, false)
	if not _check(creator, InputDevice.PAD):
		return
	var key := InputEventKey.new()
	key.keycode = KEY_DOWN
	_press(key)
	if not _check(creator, InputDevice.KEYBOARD):
		return
	pad.button_index = JOY_BUTTON_DPAD_UP
	_press(pad)
	if not _check(creator, InputDevice.PAD):
		return
	print("TEST PASS — reshape and cancel follow the active device")
	get_tree().quit()


func _check(creator: CharacterCreator, device: int) -> bool:
	var blurb := creator.find_children("*", "Label", true, false)[1] as Label
	var binding := InputDevice.binding_label("character_editor", device, true)
	if binding == "" or not (" " + binding + ".") in blurb.text:
		return _fail("expected %s for reshape, got %s" % [binding, blurb.text])
	if not creator.first_run:
		var cancel := creator.find_children("*", "Button", true, false).back() as Button
		var expected := InputDevice.action_prompt("ui_cancel", device, "Cancel")
		if cancel.text != expected:
			return _fail("expected %s, got %s" % [expected, cancel.text])
	return true


func _press(event: InputEvent) -> void:
	for down in [true, false]:
		event.pressed = down
		Input.parse_input_event(event.duplicate())
		Input.flush_buffered_events()


func _fail(reason: String) -> bool:
	push_error("TEST FAIL — " + reason)
	get_tree().quit(1)
	return false
