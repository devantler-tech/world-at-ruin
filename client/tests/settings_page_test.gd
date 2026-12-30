extends Node
## Drive the page through the viewport. The fixture supplies the same player
## and HUD as the world, but no terrain, character creation or network boot.
## Every device runs its whole walk in a small and in a very wide window. The
## first step picks the largest text, and it stays until the final reset.

const WINDOWS := [Vector2i(800, 450), Vector2i(2400, 800)]

class Stage extends Node:
	var _player := Player.new()
	var _hud := Hud.new()
	var _creator := Button.new()
	var _save_blocked := true
	var _discovery_persistence_pending := []
	var _reward_persistence_pending := []
	var _quest_persistence_pending := false
	var _discovery_persistence_retry_in := 1.0
	var _reward_persistence_retry_in := 1.0
	var _quest_persistence_retry_in := 1.0
	var _mastery_persistence: MasteryPersistence
	var attempts := ""

	func _persist_pending_discoveries(_delta: float) -> void:
		attempts += "D"

	func _persist_pending_reward_claims(_delta: float) -> void:
		attempts += "R"

	func _persist_pending_quest_progress(_delta: float) -> void:
		attempts += "Q"


var _stage: Stage
var _host: Node
var _page: SettingsPage
var _window := WINDOWS[0]
var _path := PrivateStaging.write_path("user://settings_page") + ".json"
var _save := SaveIsolation.new("user://settings_page_world.json")
var _problem := ""


func _ready() -> void:
	if not _save.begin() or FileAccess.file_exists(_path):
		_check(_save.real_save_untouched(), "changed real player state")
		push_error("TEST FAIL — no private settings probe")
		get_tree().quit(1)
		return
	for window: Vector2i in WINDOWS:
		await _walk(window)
	_check(_save.real_save_untouched(), "changed real player state")
	if _problem.is_empty():
		print("TEST PASS — settings by keyboard, mouse and controller in both windows, conflicts and safe return")
	else:
		push_error("TEST FAIL — " + _problem)
	get_tree().quit(0 if _problem.is_empty() else 1)


func _walk(window: Vector2i) -> void:
	if not _problem.is_empty():
		return
	_window = window
	get_window().size = window
	_stage = Stage.new()
	_host = preload("res://scripts/settings_host.gd").new()
	_stage.add_child(_stage._player)
	_stage.add_child(_stage._hud)
	_stage.add_child(_stage._creator)
	var prefs := GamePreferences.new(_path)
	_host._prefs = prefs
	_stage.add_child(_host)
	add_child(_stage)
	_stage._player.set_physics_process(false)
	_stage._player.control_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_stage._hud.set_creating(true)
	_check(not _stage._hud.get_node("Build").visible, "build label behind the creator")
	_stage._creator.grab_focus()
	await get_tree().process_frame
	_page = _host._page
	_check(_host._prefs == prefs and _page != null, "page did not mount on the isolated file")
	if _problem.is_empty():
		await _keyboard()
	if _problem.is_empty():
		await _mouse()
	if _problem.is_empty():
		_stage._creator.queue_free()
		_stage._creator = null
		_stage._player.control_enabled = true
		_stage._hud.set_creating(false)
		_check(_stage._hud.get_node("Build").visible, "build label missing in the world")
		await _controller()
	if _problem.is_empty():
		await _quit_warning()
	if _problem.is_empty():
		await _reset()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_path))
	_stage.queue_free()
	await get_tree().process_frame
	if not _problem.is_empty():
		_problem += " at %s" % window


func _keyboard() -> void:
	await _tap([KEY_F10])
	_check(_page.visible and not _page._footer[2].visible, "creator settings missing or offered world quit")
	await _tap([KEY_LEFT, KEY_DOWN, KEY_LEFT])
	_check(_host._prefs.values.text == 130 and _page._tabs[0].get_theme_font_size("font_size") > 14, "largest text not live")
	_geometry()
	await _tap([KEY_UP, KEY_RIGHT, KEY_TAB, KEY_DOWN, KEY_DOWN, KEY_ENTER, KEY_S])
	_check(_page._dialog == "bind" and "Move back" in _page._status.text, "keyboard conflict lost")
	_geometry()
	await _tap([KEY_G])
	_check(InputDevice.binding_label("move_forward", InputDevice.KEYBOARD, true) == "G", "keyboard choice not applied")
	await _tap([KEY_ESCAPE, KEY_F10])
	await _go_round(KEY_DOWN, KEY_LEFT, KEY_RIGHT, false)
	await _tap([KEY_ESCAPE])
	_check(not _page.visible and _stage._creator.has_focus() and not _stage._player.control_enabled, "did not return to creator")


func _mouse() -> void:
	await _click(_host._open)
	await _click(_page.find_child("move_forward_0", true, false))
	await _click(_page.find_child("key%d" % KEY_A, true, false))
	_check(_page._dialog == "bind" and "Move left" in _page._status.text, "picker missed a duplicate")
	await _click(_page.find_child("key%d" % KEY_F, true, false))
	_check(InputDevice.binding_label("move_forward", InputDevice.KEYBOARD, true) == "F", "picker failed to bind")
	await _click(_page._tabs[1])
	_geometry()
	await _click(_page._rows[1], 1)
	_check(get_viewport().scaling_3d_scale == 0.5, "Low did not reduce the 3D image")
	await _click(_page._rows[2], 1)
	_check(Engine.max_fps == 30, "frame limit not applied")
	await _click(_page._rows[3], 1)
	_check(_stage._player._camera.fov == 75.0, "view did not widen")
	# Stay windowed in a standalone test, including on an interactive desktop.
	await _click(_page._tabs[2])
	await _click(_page._rows[0], -1)
	_check(_host._prefs.values.volumes.Master == 95 and is_equal_approx(AudioServer.get_bus_volume_db(0), linear_to_db(0.95)), "left click did not lower sound")
	await _click(_page._rows[0], 1)
	_check(_host._prefs.values.volumes.Master == 100, "right click did not raise sound")
	await _click(_page._rows[0], 1)
	_check(AudioServer.is_bus_mute(0), "muting Everything did not reach the audio server")
	_geometry()
	await _click(_page._footer[0])
	_check(not _page.visible and _stage._creator.has_focus(), "mouse could not return")


func _controller() -> void:
	await _tap([JOY_BUTTON_START], true)
	_check(_page.visible and not _stage._player.control_enabled, "Start did not suspend movement")
	await _go_round(JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, true)
	await _tap([JOY_BUTTON_B, JOY_BUTTON_START], true)
	for i in _page._rows.size():
		await _tap([JOY_BUTTON_DPAD_DOWN], true)
		var focus := get_viewport().gui_get_focus_owner()
		_geometry()
		if focus != null and focus.name == "jump_pad":
			break
	_check(_page.find_child("jump_pad", true, false).has_focus(), "could not reach pad bindings")
	await _tap([JOY_BUTTON_A, JOY_BUTTON_X], true)
	_check(_page._dialog == "bind" and "Interact" in _page._status.text, "controller conflict lost")
	_geometry()
	await _tap([JOY_BUTTON_LEFT_SHOULDER], true)
	_check(InputDevice.binding_label("jump", InputDevice.PAD) == "LB", "pad change not live")
	_geometry()
	await _resize(WINDOWS[1] if _window == WINDOWS[0] else WINDOWS[0])
	await _resize(_window)
	for i in _page._rows.size():
		if _page._rows[-1].has_focus():
			break
		await _tap([JOY_BUTTON_DPAD_DOWN], true)
		_geometry()
	_check(_page._rows[-1].has_focus(), "controller did not reach the last binding")
	await _tap([JOY_BUTTON_B], true)
	_check("LB jump" in _stage._hud.hint_text(), "gameplay prompt did not update")
	_check(not _page.visible and _stage._player.control_enabled, "B did not resume play")
	var reload := GamePreferences.new(_path)
	_check(reload.read() == "" and reload.values == _host._prefs.values, "settings did not reach disk")


func _quit_warning() -> void:
	await _tap([KEY_ESCAPE, KEY_UP, KEY_LEFT, KEY_ENTER, KEY_RIGHT, KEY_ENTER])
	_check(_stage.attempts == "DRQ" and _page._rows.size() == 3, "missing progress warning")
	_check(_page._rows[0].has_focus() and _page._rows[1].text == "Retry", "unsafe default after refused quit")
	_geometry()
	# The second attempt encounters queued work instead of a blocked character.
	_stage._save_blocked = false
	_stage._reward_persistence_pending.append("wardens_shrine")
	await _tap([KEY_RIGHT, KEY_ENTER])
	_check(_stage.attempts == "DRQDRQ" and _page._rows.size() == 3, "retry duplicated or bypassed warning")
	await _tap([KEY_ENTER, KEY_ESCAPE])
	_check(not _page.visible and _stage._player.control_enabled, "Keep playing did not return to the world")


func _reset() -> void:
	await _tap([JOY_BUTTON_START, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_A], true)
	_check(_page._dialog == "defaults" and _page._rows[0].has_focus(), "reset needs a safe confirmation")
	await _tap([JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_A, JOY_BUTTON_B], true)
	var reload := GamePreferences.new(_path)
	var standard := reload.values.duplicate(true)
	_check(reload.read() == "" and reload.values == standard, "reset did not persist")
	_check(Engine.max_fps == 0 and _stage._player._camera.fov == 70.0, "picture reset was not live")
	_check(not AudioServer.is_bus_mute(0) and InputDevice.binding_label("jump", InputDevice.PAD) == "A", "reset was not live")


## Go round every section with directions alone. Stand on each choice, change it
## and set it back. Down from the last choice leads to Back, then to the section.
func _go_round(down: int, left: int, right: int, pad: bool) -> void:
	var sections := {}
	for turn in SettingsPage.TABS.size():
		await _tap([right], pad)
		var tab := _page._tabs[_page._section]
		_check(tab.has_focus(), "a direction did not lead to a section")
		sections[tab.text] = true
		for row: Button in _page._rows.duplicate():
			await _tap([down], pad)
			_check(row.has_focus(), "cannot stand on %s in %s" % [row.name, tab.text])
			_geometry()
			if not _problem.is_empty():
				return
			# Full screen would take over the desktop of whoever runs this.
			if row.has_meta("step") and row.name != "fullscreen":
				var before := row.text
				await _tap([right], pad)
				_check(row.text != before, "cannot change %s" % row.name)
				_geometry()
				await _tap([left], pad)
				_check(row.text == before, "cannot set %s back" % row.name)
		await _tap([down], pad)
		_check(_page._footer[0].has_focus(), "cannot reach Back from " + tab.text)
		await _tap([down], pad)
	_check(sections.size() == SettingsPage.TABS.size(), "sections out of reach")


func _resize(size: Vector2i) -> void:
	get_window().size = size
	# One change can reach the page twice in a frame. It must scroll once.
	_page._scroll.resized.emit()
	for frame in 3:
		await get_tree().process_frame
	_geometry(Vector2(size))


func _geometry(expected := Vector2(_window)) -> void:
	var screen := get_viewport().get_visible_rect()
	_check(screen.size == expected and screen.encloses(_page.get_global_rect()), "page exceeds the window")
	var body := _page._scroll.get_global_rect()
	for item in _page._tabs + _page._footer + [_page._heading, _page._status]:
		if item.is_visible_in_tree():
			_check(screen.encloses(item.get_global_rect()), "clipped text on " + item.text)
	var bar := _page._scroll.get_v_scroll_bar()
	if bar.visible:
		var track := bar.get_global_rect()
		_check(track.size.x >= 12 and _page._body.get_global_rect().end.x <= track.position.x,
			"scrollbar covers the buttons")
	for row in _page._rows:
		var box := row.get_global_rect()
		_check(box.position.x >= body.position.x and box.end.x <= body.end.x, "wide row " + row.text)
		if row.has_focus():
			_check(body.encloses(box), "focus outside scroll area on %s at %s" % [row.text, screen.size])


func _click(button: Button, side := 0) -> void:
	if button == null:
		_check(false, "button missing from picker")
		return
	var pointer := InputEventMouseMotion.new()
	pointer.position = button.get_global_rect().get_center()
	pointer.position.x += button.size.x * 0.25 * side
	Input.parse_input_event(pointer)
	await get_tree().process_frame
	var mouse := InputEventMouseButton.new()
	mouse.position = pointer.position
	mouse.button_index = MOUSE_BUTTON_LEFT
	await _press(mouse)


func _tap(codes: Array, pad := false) -> void:
	for code: int in codes:
		if pad:
			var button := InputEventJoypadButton.new()
			button.button_index = code
			await _press(button)
		else:
			var key := InputEventKey.new()
			key.physical_keycode = code
			key.keycode = code
			await _press(key)


func _press(event: InputEvent) -> void:
	for down in [true, false]:
		event.pressed = down
		Input.parse_input_event(event)
		await get_tree().process_frame
	await get_tree().process_frame


func _check(condition: bool, why: String) -> void:
	if not condition and _problem.is_empty():
		_problem = why
