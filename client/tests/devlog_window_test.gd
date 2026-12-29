extends Node
## Open the real log and resize it while it is visible. Its scrolling contents
## must fit inside the frame and the entire frame inside the window (#2059).


func _ready() -> void:
	var window := get_window()
	window.size = Vector2i(800, 450)
	var hud := Hud.new()
	add_child(hud)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F1
	key.pressed = true
	Input.parse_input_event(key)
	var panel := hud.get("_devlog_panel") as PanelContainer
	var log_text := hud.get("_devlog_label") as RichTextLabel
	for size in [window.size, Vector2i(2560, 720), Vector2i(640, 360)]:
		window.size = size
		await get_tree().process_frame
		await get_tree().process_frame
		var view := window.get_visible_rect()
		var frame := panel.get_global_rect()
		if not panel.visible or log_text.text.is_empty() or not view.encloses(frame) \
				or not frame.encloses(log_text.get_global_rect()) \
				or frame.get_center().distance_to(view.get_center()) > 1.0 \
				or frame.size.x < 600 or frame.size.y < 320:
			print("TEST FAIL — dev log %s in %s" % [frame, view])
			get_tree().quit(1)
			return
	print("TEST PASS — the open dev log fits short windows and stays centred on resize")
	get_tree().quit()
