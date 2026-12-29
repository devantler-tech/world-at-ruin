extends SceneTree
## Instrument the real current scene. Only Input events drive the game.
## The shell supplies a fresh, private profile, including all four save seams.

var game
var mode := OS.get_environment("WAR_WALK_MODE")
var pad := mode == "pad"
var _out := OS.get_environment("WAR_WALK_DIR")
var _stop := OS.get_environment("WAR_WALK_STOP")
var _fast := OS.get_environment("WAR_WALK_FAST") == "1"
var _sparse := false
var _last_us := 0
var _longest_us := 0
var _first_us := 0
var _events: FileAccess
var _observer
var settings


func _initialize() -> void:
	_start.call_deferred()


func _isolated() -> bool:
	var profile := OS.get_environment("WAR_WALK_PROFILE")
	var paths := {"SAVE": "character", "VAULT": "vault", "BOOT_RECOVERY": "boot_recovery",
		"UPDATE_HISTORY": "update_history"}
	for seam: String in paths:
		if OS.get_environment("WAR_" + seam + "_PATH") != profile.path_join(paths[seam] + ".json"):
			return false
	return profile.is_absolute_path() and OS.get_environment("WAR_UPDATE_CHECK") == "0"


func _start() -> void:
	if _out.is_empty() or not _isolated():
		fail("Run tools/first-walk.sh with disposable saves.")
		return
	# Start the clock before the frame that constructs the world. Connecting
	# inside that frame would miss the longest stall of the first launch.
	process_frame.connect(_sample)
	if DisplayServer.get_name() == "headless":
		# The dummy display ignores --resolution and clips focus navigation.
		var size := OS.get_environment("WAR_WALK_WINDOW").split("x")
		root.size = Vector2i(int(size[0]), int(size[1]))
	await process_frame
	_events = FileAccess.open(_out.path_join("steps.jsonl"), FileAccess.WRITE)
	if not _events:
		fail("Cannot write the walk log.")
		return
	if change_scene_to_file("res://scenes/main.tscn") != OK:
		fail("Cannot start the game.")
		return
	await scene_changed
	game = current_scene
	await draws(3)
	_observer = load("res://tools/walk_recovery.gd").new()
	if is_instance_valid(game._gentle_start):
		await mark("loading", "Waiting for the cave to appear")
		if is_instance_valid(game._gentle_start):
			await game._gentle_start.finished
		await draws(2)
	# On a software renderer keep the real loading sequence but only
	# rasterise requested checkpoints during the accelerated replay.
	_sparse = (_fast or OS.get_environment("WAR_WALK_SPARSE") == "1") and DisplayServer.get_name() != "headless"
	if _sparse:
		RenderingServer.render_loop_enabled = false
	if OS.get_environment("WAR_SETTINGS") == "1":
		settings = load("res://tools/settings_walk.gd").new(self)
	if OS.get_environment("WAR_WALK_RESUME") == "1":
		if settings:
			await settings.verify_restart()
		await mark("restart")
		quit()
		return
	if game._creator == null:
		fail("Expected a fresh first start.")
		return
	await mark("start")
	if settings:
		await settings.configure()
	await load("res://tools/first_walk_creator.gd").new().play(self)
	if game._creator != null or not game._player.control_enabled:
		fail("Wake did not give control to the player.")
		return
	await _step()
	var world = load("res://tools/first_walk_world.gd").new()
	await world.play(self)
	await _finish(world)


func _sample() -> void:
	var now := Time.get_ticks_usec()
	if _last_us:
		_longest_us = maxi(_longest_us, now - _last_us)
	_last_us = now


func _step() -> void:
	var start: Vector3 = game._player.global_position
	for down in [true, false]:
		if pad:
			var stick := InputEventJoypadMotion.new()
			stick.axis = JOY_AXIS_LEFT_Y
			stick.axis_value = -1.0 if down else 0.0
			Input.parse_input_event(stick)
		else:
			_key(KEY_W, down)
		if down:
			for i in 60:
				await physics_frame
				var offset: Vector3 = game._player.global_position - start
				if Vector2(offset.x, offset.z).length() > 0.01:
					_first_us = Time.get_ticks_usec()
					break
	if not _first_us:
		fail("No horizontal motion after forward input.")
		return
	await mark("first-step")


func _finish(world) -> void:
	if settings:
		await settings.in_world()
	else:
		await shortcut(KEY_ESCAPE, JOY_BUTTON_START)
		await mark("settings", "No settings screen. Escape only releases the mouse.")
	await shortcut(KEY_H, JOY_BUTTON_RIGHT_SHOULDER)
	await mark("hints-off")
	await shortcut(KEY_L, JOY_BUTTON_BACK)
	if not game._hud._devlog_panel.visible:
		fail("The development log did not open")
		return
	await mark("devlog", str(game._hud._devlog_panel.get_global_rect()))
	await shortcut(KEY_L, JOY_BUTTON_BACK)
	await shortcut(KEY_C, JOY_BUTTON_Y)
	await draws(3)
	await mark("reshape")
	await shortcut(KEY_ESCAPE, JOY_BUTTON_B)
	await draws(2)
	await mark("cancel", "Still editing" if game._creator != null else "Closed")
	if game._creator != null:
		fail("Could not close the editor.")
		return
	if not _fast:
		await world.walk_until(600000)
		await mark("ten-minutes")
	if settings:
		await settings.save_and_quit()
		return
	await mark("quit")
	# There is no quit action in the input map. Send the normal window-close notice.
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	quit()


func shortcut(code: Key, joy: JoyButton) -> void:
	if pad:
		await button(joy)
	else:
		await tap(code)


func mark(step: String, detail := "") -> void:
	await process_frame
	var picture := ""
	if DisplayServer.get_name() != "headless":
		if _sparse:
			# The wardrobe uses a SubViewport that starts drawing only after
			# its parent frame has made the portrait texture visible.
			if step == "outfit" and game._creator.has_node("Wardrobe"):
				RenderingServer.force_draw()
				await process_frame
			RenderingServer.force_draw()
		else:
			await RenderingServer.frame_post_draw
		picture = step + ".jpg"
		var image := root.get_texture().get_image()
		if not image or image.is_empty() or image.save_jpg(_out.path_join(picture), 0.93) != OK:
			fail("Cannot record " + step)
			return
	var position: Vector3 = game._player.global_position
	var row := {"step": step, "elapsed_us": Time.get_ticks_usec(), "first_step_us": _first_us,
		"longest_frame_us": _longest_us, "memory_bytes": OS.get_static_memory_usage(),
		"xyz": [position.x, position.y, position.z], "picture": picture, "detail": detail}
	if _observer:
		row.state = _observer.snapshot(game, step)
	_events.store_line(JSON.stringify(row))
	_events.flush()
	print("WALK ", step)
	if step == _stop:
		while true:
			OS.delay_msec(100)


func draws(count: int) -> void:
	for i in count:
		await process_frame


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func tap(code: Key) -> void:
	_key(code, true)
	await process_frame
	_key(code, false)
	await process_frame


func button(code: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.pressed = down
		Input.parse_input_event(event)
		await process_frame


func fail(reason: String) -> void:
	printerr("WALK ERROR ", reason)
	quit(1)
