extends Node
## The full controls, shrine prompt and hint toggle share the bottom of the
## screen. Check layout after switching device and resizing the window (#2059).


func _ready() -> void:
	var hud := Hud.new()
	add_child(hud)
	hud.toggle_hints()
	var bar := hud.get("_hints") as Label
	var prompt := hud.get("_prompt") as Label
	var toggle := hud.get("_hint_affordance") as Label
	for size in [Vector2i(640, 360), Vector2i(800, 450), Vector2i(1600, 900)]:
		get_window().size = size
		for device in [InputDevice.KEYBOARD, InputDevice.PAD]:
			_change_device(device)
			hud.show_prompt(InputDevice.action_prompt("interact", device, "Attune to the Wardens' Shrine"))
			for tick in 4:
				await get_tree().process_frame
			var view := hud.get_viewport().get_visible_rect()
			var hints := bar.get_global_rect()
			if not hud.hints_visible() or bar.text != InputDevice.hint_line(device) \
					or not view.encloses(hints) or not view.encloses(prompt.get_global_rect()) \
					or prompt.get_global_rect().end.y > hints.position.y \
					or hints.end.y > toggle.get_global_rect().position.y \
					or bar.get_visible_line_count() != bar.get_line_count():
				print("TEST FAIL — controls %s, prompt %s in %s" % [hints, prompt.get_global_rect(), view])
				get_tree().quit(1)
				return
	print("TEST PASS — the controls fit between the prompt and the controls key")
	get_tree().quit()


func _change_device(device: int) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	var event: InputEvent = key if device == InputDevice.KEYBOARD else button
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
