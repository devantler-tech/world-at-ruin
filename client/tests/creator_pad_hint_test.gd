extends Node
## After leaving the creator, show exactly the controls that are still bound.

class MenuStage extends "res://scripts/main.gd":
	func _ready() -> void:
		set_process(false)
		_player = Player.new()
		add_child(_player)
		_hud = Hud.new()
		_hud.name = "Hud"
		add_child(_hud)
		_open_creator(true)


var _save := SaveIsolation.new("user://creator_pad_hint_probe.json")


func _ready() -> void:
	if not _save.begin():
		_finish("could not isolate the character")
		return
	get_window().size = Vector2i(800, 450)
	var stage := MenuStage.new()
	add_child(stage)
	await get_tree().process_frame
	await get_tree().process_frame
	for i in 64:
		var focus := get_viewport().gui_get_focus_owner()
		var wake: bool = focus is Button and focus.text == "Wake"
		for down in [true, false]:
			var press := InputEventJoypadButton.new()
			press.button_index = JOY_BUTTON_A if wake else JOY_BUTTON_DPAD_DOWN
			press.pressed = down
			Input.parse_input_event(press)
			await get_tree().process_frame
		if wake:
			break
	await get_tree().process_frame
	var hud := stage._hud
	var expected := InputDevice.hint_line(InputDevice.PAD)
	if stage._creator != null or hud.active_device() != InputDevice.PAD:
		_finish("the controller did not reach Wake")
	elif hud.hint_text() != expected:
		_finish("walking hints kept a menu binding: %s vs %s" % [hud.hint_text(), expected])
	else:
		_finish("")


func _finish(reason: String) -> void:
	if not _save.real_save_untouched():
		reason = "the test touched a real save"
	if not reason.is_empty():
		push_error("TEST FAIL — " + reason)
		get_tree().quit(1)
		return
	print("TEST PASS — walking hints match the controller after Wake")
	get_tree().quit()
