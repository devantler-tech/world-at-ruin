extends Node
## Exercise both slots of a movement action and the live controller action.
## An editor/second menu must never turn the last assignment into a default.

var _failures := PackedStringArray()


func _ready() -> void:
	var controls := GameBindings.new()
	var edits := {}
	var ui := InputMap.action_get_events("ui_cancel")
	var move := InputMap.action_get_events("move_forward")
	var stick := InputMap.action_get_events("look_up")
	var deadzone := InputMap.action_get_deadzone("move_forward")
	var total := 0
	for action: StringName in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey or event is InputEventJoypadButton:
				total += 1
	_check(controls.slots().size() == total and total >= 21, "a playable binding is missing")
	for slot in controls.slots():
		_check(not controls.label(slot.id, edits).is_empty(), "unnamed binding " + slot.id)
		var choices := GameBindings.pad_choices() if slot.pad else GameBindings.key_choices()
		_check(slot.code in choices, "a standard control is not offered in the picker")
	var event := InputEventKey.new()
	for code: int in [KEY_ESCAPE, KEY_TAB, KEY_F10, KEY_W, KEY_L, KEY_UP]:
		event.physical_keycode = code
		var why := controls.assign("jump:0", event, edits)
		_check(not why.is_empty() and edits.is_empty(), "reserved or duplicate key was accepted")
	event.physical_keycode = KEY_K
	event.keycode = KEY_W
	_check(controls.assign("move_forward:1", event, edits) == "", "physical key refused")
	_check(controls.label("move_forward:1", edits) == "K", "keyboard layout changed the saved slot")
	_check(controls.assign("jump:pad", event, edits) != "", "wrong input class accepted")
	var button := InputEventJoypadButton.new()
	for index: int in [JOY_BUTTON_START, JOY_BUTTON_B, JOY_BUTTON_X]:
		button.button_index = index
		_check(controls.assign("jump:pad", button, edits) != "", "reserved or duplicate button accepted")
	button.button_index = JOY_BUTTON_LEFT_SHOULDER
	_check(controls.assign("jump:pad", button, edits) == "", "free controller button refused")
	_check(controls.validate(JSON.parse_string(JSON.stringify(edits))) == "", "on-disk numbers refused")
	_check(controls.apply(edits), "could not install valid assignments")
	event.pressed = true
	button.pressed = true
	Input.parse_input_event(event)
	Input.parse_input_event(button)
	await get_tree().process_frame
	_check(Input.is_action_pressed("move_forward") and Input.is_action_pressed("jump"), "actual input did not move and jump")
	_check(InputDevice.binding_label("move_forward", InputDevice.KEYBOARD) == "W / K", "secondary key or order changed")
	_check(InputDevice.binding_label("jump", InputDevice.PAD) == "LB", "the prompt still names the old button")
	_check(InputMap.action_get_events("move_forward")[2] == move[2] and InputMap.action_get_events("look_up") == stick, "analog movement changed")
	_check(InputMap.action_get_deadzone("move_forward") == deadzone and InputMap.action_get_events("ui_cancel") == ui, "deadzone or escape changed")
	for bad in [{"jump:0": KEY_W}, {"jump:pad": JOY_BUTTON_START}, {"ui_cancel:0": KEY_J}, {"jump:0": 70.5}]:
		_check(not controls.apply(bad) and button.is_action("jump"), "bad map partly installed")
	_check(GameBindings.new().apply({}), "reset was refused")
	_check(InputMap.action_get_events("move_forward") == move and not button.is_action("jump"), "reset kept an edited binding")
	_check(not Input.is_action_pressed("jump"), "reset left an action held")
	if _failures.is_empty():
		print("TEST PASS — keyboard and controller assignments survive real input and reset")
	else:
		push_error("TEST FAIL — " + ", ".join(_failures))
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
