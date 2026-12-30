extends CanvasLayer
## One opt-in window above either the creator or the game. The world and
## network continue to tick. Never rebuild a character to change a setting.

var _game
var _prefs: GamePreferences
var _camera: ViewOptions
var _reader: ReadingStyle
var _page: SettingsPage
var _open: Button
var _shade: ColorRect
var _notice: Label
var _focus: Control
var _mouse := Input.MOUSE_MODE_VISIBLE
var _playing := false
var _unsaved := ""
var _windowed_size := Vector2i.ZERO


func _ready() -> void:
	set_process_input(false)
	if OS.get_environment("WAR_SETTINGS") != "1":
		queue_free()
		return
	_game = get_parent()
	_game.ready.connect(_mount, CONNECT_ONE_SHOT)


func _mount() -> void:
	if _game._player == null:
		return
	layer = 20
	_camera = ViewOptions.new()
	_reader = ReadingStyle.new()
	_page = SettingsPage.new()
	_open = Button.new()
	_shade = ColorRect.new()
	_notice = Label.new()
	if _prefs == null:
		_prefs = GamePreferences.new()
	var message := _prefs.read()
	_camera.attach(_game._player)
	_game.add_child(_reader)
	_open.name = "Open"
	_open.theme = UiTheme.creator_theme()
	_open.focus_mode = Control.FOCUS_NONE
	_open.custom_minimum_size = Vector2(0, 34)
	_open.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_open.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_open.offset_top = 12
	_open.offset_right = -14
	_open.offset_left = -158
	_open.pressed.connect(_show)
	add_child(_open)
	_notice.name = "Notice"
	_notice.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_notice.offset_top = 54
	_notice.offset_left = -324
	_notice.offset_right = -14
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_theme_color_override("font_color", UiTheme.BONE)
	_notice.add_theme_color_override("font_outline_color", Color.BLACK)
	_notice.add_theme_constant_override("outline_size", 4)
	_notice.add_theme_font_size_override("font_size", 14)
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_notice)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.color = Color(0.03, 0.02, 0.01, 0.7)
	_shade.hide()
	add_child(_shade)
	_page.name = "Page"
	add_child(_page)
	_page.setup(_prefs)
	_page.changed.connect(_change)
	_page.dismissed.connect(_close)
	_page.leave.connect(_leave)
	_game._hud._device.device_changed.connect(_label)
	_label(_game._hud.active_device())
	_apply("all")
	_game._hud._device.device_changed.emit(_game._hud.active_device())
	set_process_input(true)
	if message != "":
		_notice.text = message
		get_tree().create_timer(9.0).timeout.connect(_notice.hide)


func _label(device: int) -> void:
	_open.text = "Start  ·  Settings" if device == InputDevice.PAD else "F10  ·  Settings"
	_open.reset_size()


func _process(_delta: float) -> void:
	if not is_instance_valid(_game) or _game._player == null:
		return
	# The wardrobe uses the full width. Its Back button leads to this shortcut.
	var dressing: bool = _game._creator != null and _game._creator.has_node("Wardrobe")
	_open.visible = not dressing and not _page.visible
	if dressing:
		_notice.hide()


func _input(event: InputEvent) -> void:
	if _page.visible:
		_page.handle(event)
		return
	if not event.is_pressed() or event.is_echo():
		return
	var world: bool = _game._creator == null
	var toggle: bool = event is InputEventKey and event.keycode == KEY_F10
	toggle = toggle or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START)
	if world:
		toggle = toggle or (event is InputEventKey and event.keycode == KEY_ESCAPE)
		toggle = toggle or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT)
	if toggle:
		get_viewport().set_input_as_handled()
		_show()


func _show() -> void:
	_focus = get_viewport().gui_get_focus_owner()
	_mouse = Input.mouse_mode
	_playing = _game._player.control_enabled
	_game._player.control_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_notice.hide()
	_open.hide()
	_shade.show()
	_page.present(_game._creator == null, _unsaved)


func _close() -> void:
	_page.hide()
	_shade.hide()
	_game._player.control_enabled = _playing
	Input.mouse_mode = _mouse
	if is_instance_valid(_focus) and _focus.is_visible_in_tree():
		_focus.grab_focus()
	_focus = null
	_game._hud._device.device_changed.emit(_game._hud.active_device())
	if _unsaved != "":
		_notice.text = _unsaved
		_notice.show()


func _change(key: String) -> void:
	_apply(key)
	_unsaved = _prefs.save()
	_page.status("Settings saved." if _unsaved.is_empty() else _unsaved)


func _apply(key: String) -> void:
	var v := _prefs.values
	if key in ["all", "bindings"]:
		_prefs.bindings.apply(v.bindings)
	if key in ["all", "volumes"]:
		for index in AudioServer.get_bus_count():
			var volume := int(v.volumes.get(AudioServer.get_bus_name(index), 100))
			AudioServer.set_bus_volume_db(index, linear_to_db(maxi(1, volume) / 100.0))
			AudioServer.set_bus_mute(index, volume == 0)
	if key in ["all", "quality"]:
		PictureQuality.apply(get_viewport(), v.quality)
	if key in ["all", "fullscreen"] and DisplayServer.get_name() != "headless":
		_screen(v.fullscreen)
	if key in ["all", "fps"]:
		Engine.max_fps = v.fps
	if key in ["all", "speed", "invert", "fov", "reduced_motion"]:
		_camera.apply(v.speed, v.invert, v.fov, v.reduced_motion)
		_game._hud.land_title.less_motion = v.reduced_motion
	if key in ["all", "contrast", "text"]:
		_reader.apply(v.text, v.contrast)
		_game._hud.fit_reading(v.text, v.contrast)


func _screen(full: bool) -> void:
	var window := get_window()
	if full and window.mode != Window.MODE_FULLSCREEN:
		_windowed_size = window.size
		window.mode = Window.MODE_FULLSCREEN
	elif not full and window.mode == Window.MODE_FULLSCREEN:
		window.mode = Window.MODE_WINDOWED
		if _windowed_size != Vector2i.ZERO:
			window.size = _windowed_size


func _leave(force: bool) -> void:
	if not force:
		if not _unsaved.is_empty():
			_unsaved = _prefs.save()
		var saved := _flush_progress()
		if not saved or _unsaved != "":
			_page.warn_before_quit("Progress may be missing on restart." if not saved else _unsaved)
			return
	get_tree().quit()


## Retry only queued writes, in dependency order. A latched refusal can
## clear the queue without saving, so never use emptiness as the sole test.
func _flush_progress() -> bool:
	_game._discovery_persistence_retry_in = 0.0
	_game._reward_persistence_retry_in = 0.0
	_game._quest_persistence_retry_in = 0.0
	_game._persist_pending_discoveries(0.0)
	_game._persist_pending_reward_claims(0.0)
	_game._persist_pending_quest_progress(0.0)
	var mastery: MasteryPersistence = _game._mastery_persistence
	if mastery != null:
		mastery.flush()
		if mastery._pending or mastery._stopped:
			return false
	return not _game._save_blocked and SaveVault.can_write(SaveVault.vault_path()) \
		and _game._discovery_persistence_pending.is_empty() \
		and _game._reward_persistence_pending.is_empty() and not _game._quest_persistence_pending
