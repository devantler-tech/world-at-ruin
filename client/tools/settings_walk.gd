extends RefCounted
## Only the input path of the first walk may change a choice or leave the
## game. Inspect the live controls and the restored process, never the file.

var _walk
var _host
var _page: SettingsPage


func _init(walk) -> void:
	_walk = walk
	_host = walk.game.get_node("Settings")
	_page = _host.get_node("Page")


func _move(key: Key, count := 1) -> void:
	var direction := {KEY_DOWN: JOY_BUTTON_DPAD_DOWN, KEY_UP: JOY_BUTTON_DPAD_UP,
		KEY_RIGHT: JOY_BUTTON_DPAD_RIGHT, KEY_LEFT: JOY_BUTTON_DPAD_LEFT}
	for i in count:
		await _walk.shortcut(key, direction[key])


func _open(key: Key) -> void:
	await _walk.shortcut(key, JOY_BUTTON_START)
	if not _page.visible:
		_walk.fail("Could not open settings")


func _inspect(step: String) -> void:
	await _walk.draws(3)
	var bounds := _page.get_viewport_rect()
	var focus: Control = _page.get_viewport().gui_get_focus_owner()
	if not focus or not _page.is_ancestor_of(focus) or not bounds.encloses(_page.get_global_rect()):
		_walk.fail("At %s focus %s frame %s in %s" % [step, focus, _page.get_global_rect(), bounds])
		return
	if focus in _page._rows and not _page._scroll.get_global_rect().grow(1).encloses(focus.get_global_rect()):
		_walk.fail("Hidden choice at " + step)
		return
	await _walk.mark(step, focus.name)


func configure() -> void:
	await _open(KEY_F10)
	await _inspect("settings-standard")
	await _move(KEY_LEFT)
	await _move(KEY_DOWN)
	await _move(KEY_LEFT)
	await _move(KEY_DOWN)
	await _move(KEY_RIGHT)
	await _move(KEY_DOWN)
	await _move(KEY_RIGHT)
	await _inspect("reading")
	await _move(KEY_UP, 3)
	await _move(KEY_LEFT)
	await _move(KEY_DOWN)
	await _move(KEY_LEFT)
	await _inspect("sound")
	await _move(KEY_UP)
	await _move(KEY_LEFT)
	await _move(KEY_DOWN, 2)
	await _move(KEY_RIGHT)
	await _inspect("picture")
	await _move(KEY_DOWN, 2)
	await _move(KEY_RIGHT)
	await _move(KEY_UP, 4)
	await _move(KEY_LEFT)
	await _move(KEY_DOWN)
	await _move(KEY_RIGHT)
	await _move(KEY_DOWN)
	await _move(KEY_RIGHT)
	await _inspect("controls")
	var target := "interact_pad" if _walk.pad else "interact_0"
	for i in _page._rows.size():
		if _page.get_viewport().gui_get_focus_owner().name == target:
			break
		await _move(KEY_DOWN)
	await _walk.shortcut(KEY_ENTER, JOY_BUTTON_A)
	await _walk.shortcut(KEY_W, JOY_BUTTON_A)
	await _inspect("conflict")
	if "both use" not in _page._status.text:
		_walk.fail("Conflict did not explain both bindings")
		return
	await _walk.shortcut(KEY_K, JOY_BUTTON_LEFT_SHOULDER)
	await _inspect("remapped")
	await _walk.shortcut(KEY_ESCAPE, JOY_BUTTON_B)
	await _walk.draws(3)
	await _walk.mark("creator-large")


func _check() -> void:
	var v: Dictionary = _host._prefs.values
	var slot := "interact:pad" if _walk.pad else "interact:0"
	var code: int = JOY_BUTTON_LEFT_SHOULDER if _walk.pad else KEY_K
	if not (v.text == 130 and v.contrast and v.reduced_motion and v.speed == 125 and v.invert
			and v.quality == 0 and v.fov == 75 and v.volumes.Master == 95 and v.bindings.get(slot) == code):
		_walk.fail("Choices were lost")


func in_world() -> void:
	_check()
	await _open(KEY_ESCAPE)
	await _inspect("settings")
	await _walk.shortcut(KEY_ESCAPE, JOY_BUTTON_B)


func save_and_quit() -> void:
	await _open(KEY_ESCAPE)
	await _move(KEY_UP)
	await _move(KEY_LEFT)
	await _walk.shortcut(KEY_ENTER, JOY_BUTTON_A)
	await _move(KEY_RIGHT)
	await _inspect("quit")
	await _walk.shortcut(KEY_ENTER, JOY_BUTTON_A)
	await _walk.draws(3)
	_walk.fail("Save and quit did not leave the game")


func verify_restart() -> void:
	_check()
	if _walk.game._creator != null or not _walk.game._player.spawn_point.is_equal_approx(
			_walk.game.get_node("World").shrine_respawn_point()):
		_walk.fail("Character or return point missing on restart")
		return
	await _open(KEY_ESCAPE)
	await _inspect("restored")
	await _walk.shortcut(KEY_ESCAPE, JOY_BUTTON_B)
