extends Node
## A cached log must keep naming the button in the player's hand.


func _ready() -> void:
	var hud := Hud.new()
	add_child(hud)
	var key := InputEventKey.new()
	key.keycode = KEY_F1
	key.physical_keycode = KEY_F1
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_BACK
	_press(pad)
	if not hud._devlog_panel.visible or "Back closes" not in hud._devlog_label.text:
		_failure("a controller opened the log but its close hint did not name Back")
		return
	var move := InputEventKey.new()
	move.keycode = KEY_SHIFT
	_press(move)
	if not hud._devlog_panel.visible or "F1 closes" not in hud._devlog_label.text:
		_failure("an open log kept the old device's shortcut")
		return
	_press(key)
	_press(pad)
	if not hud._devlog_panel.visible or "Back closes" not in hud._devlog_label.text:
		_failure("the cached log still asks for a keyboard")
		return
	print("TEST PASS — the log follows the active device")
	get_tree().quit()


func _press(event: InputEvent) -> void:
	for down in [true, false]:
		event.pressed = down
		Input.parse_input_event(event.duplicate())
		Input.flush_buffered_events()


func _failure(reason: String) -> void:
	push_error("TEST FAIL — " + reason)
	get_tree().quit(1)
