class_name SettingsPage
extends SettingsFrame
## A single surface. The same row can be stepped with directions, activated
## with Enter/A, or clicked on either side. Only the middle column scrolls.

signal changed(section: String)
signal dismissed
signal leave(force: bool)

const TABS := ["Controls", "Picture", "Sound", "Reading"]
const HINTS := [
	"Move up or down to a row. Use left or right to change it, or select a binding.",
	"Quality changes the 3D picture. Text stays sharp.",
	"Zero silences a group. Everything controls the whole mix.",
	"Less motion steadies the camera and stops the view widening when you run.",
]
const BACK := "back"
const RESET := "defaults"
const QUIT := "quit"
var _prefs: GamePreferences
var _tabs: Array[Button] = []
var _rows: Array[Button] = []
var _footer: Array[Button] = []
var _body := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _status := Label.new()
var _heading := Label.new()
var _prompt := Label.new()
var _strip := HBoxContainer.new()
var _section := 0
var _revealing := false
var _slot := {}
var _dialog := ""
var _origin := ""
var _message := ""
var _columns := 1
var _can_quit := false


func setup(prefs: GamePreferences) -> void:
	_prefs = prefs
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	add_child(column)
	_heading.text = "SETTINGS"
	_heading.custom_minimum_size.y = 38
	_heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_heading.add_theme_color_override("font_color", UiTheme.EMBER)
	_heading.add_theme_font_size_override("font_size", 26)
	CreatorStage.inscribe(_heading, 1.0)
	column.add_child(_heading)
	# The inscription has capitals only. Give questions and binding names
	# the space normally occupied by the tabs, including digits and punctuation.
	_prompt.custom_minimum_size.y = 46
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt.add_theme_font_override("font", UiTheme.heading_font())
	_prompt.add_theme_font_size_override("font_size", 18)
	column.add_child(_prompt)
	_strip.add_theme_constant_override("separation", 6)
	column.add_child(_strip)
	for i in TABS.size():
		var tab := _button(_strip, "tab%d" % i, TABS[i], _choose_tab.bind(i))
		tab.toggle_mode = true
		_stamp(tab, i)
		_tabs.append(tab)
	_scroll.follow_focus = true
	# Keep a draggable thumb for mice without wheels. The creator theme's
	# zero-margin style otherwise gives the track no minimum width.
	var bar := _scroll.get_v_scroll_bar()
	# ScrollContainer reserves the track style's minimum width. Setting
	# custom_minimum_size on the bar alone leaves it on top of the rows.
	var track := StyleBoxFlat.new()
	track.bg_color = UiTheme.ASH_DEEP
	track.content_margin_left = 7
	track.content_margin_right = 7
	bar.add_theme_stylebox_override("scroll", track)
	var thumb := StyleBoxFlat.new()
	thumb.bg_color = UiTheme.EMBER_DIM
	thumb.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("grabber", thumb)
	_scroll.resized.connect(_reveal)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.add_theme_constant_override("separation", 5)
	_scroll.add_child(_body)
	# A hidden label starts one pixel wide. Do not let its temporary
	# one-letter lines inflate the frame before the first container sort.
	_status.max_lines_visible = 3
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 42
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", UiTheme.MUTED)
	_status.add_theme_font_size_override("font_size", 13)
	column.add_child(_status)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	column.add_child(foot)
	_footer.append(_button(foot, BACK, "Back", _back))
	_footer.append(_button(foot, RESET, "Restore defaults", _confirm.bind(RESET)))
	_footer.append(_button(foot, QUIT, "Save and quit", _confirm.bind(QUIT)))
	hide()


func present(can_quit: bool, message: String) -> void:
	_can_quit = can_quit
	_message = message
	_dialog = ""
	_section = 0
	show()
	_show_section()
	_tabs[0].grab_focus()


func status(message: String) -> void:
	_message = message
	_status.text = message if message != "" else HINTS[_section]


func _button(parent: Control, id: String, title: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.name = id.replace(":", "_").replace("/", "_")
	btn.text = title
	btn.custom_minimum_size.y = 36
	btn.add_theme_font_size_override("font_size", 14)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn


func _clean() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_rows.clear()
	_scroll.scroll_vertical = 0
	_columns = 1
	_slot = {}
	_strip.visible = _dialog == ""
	_prompt.visible = not _strip.visible
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == _section)
	_footer[1].visible = _dialog == ""
	_footer[2].visible = _dialog == "" and _can_quit
	_footer[0].text = "Back" if _dialog == "" else "Cancel"


func _choose_tab(index: int) -> void:
	_section = index
	_show_section()
	_focus(_rows[0])


func _show_section() -> void:
	if _message == "Settings saved.":
		_message = ""
	_dialog = ""
	_clean()
	match _section:
		Section.CONTROLS:
			_cycle("speed", "Camera speed", range(25, 201, 25), [], "%")
			_switch("invert", "Invert vertical look")
			for pad in [false, true]:
				_caption("CONTROLLER" if pad else "KEYBOARD")
				for slot in _prefs.bindings.slots():
					if slot.pad == pad:
						_binding(slot)
		Section.PICTURE:
			_cycle("fullscreen", "Screen", [false, true], ["Window", "Full screen"])
			_cycle("quality", "Quality", [0, 1, 2], ["Low", "Balanced", "Full"])
			_cycle("fps", "Frame limit", [0, 30, 60, 120], ["No limit", "30 fps", "60 fps", "120 fps"])
			_cycle("fov", "Field of view", range(60, 91, 5), [], "°")
		Section.SOUND:
			for bus: String in _prefs.values.volumes:
				var title := "Everything" if bus == "Master" else bus
				_cycle(bus, title, range(0, 101, 5), [], "%", true)
		Section.READING:
			_cycle("text", "Text size", [100, 115, 130], ["Standard", "Large", "Largest"])
			_switch("contrast", "Stronger contrast")
			_switch("reduced_motion", "Less motion")
	status(_message)


func _caption(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", UiTheme.heading_font(2))
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", UiTheme.EMBER)
	label.custom_minimum_size.y = 24
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_body.add_child(label)


func _row(id: String, title: String) -> Button:
	var line := HBoxContainer.new()
	_body.add_child(line)
	var gutter := line.add_spacer(false)
	gutter.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	gutter.custom_minimum_size.x = 18
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 15)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_stretch_ratio = 1.4
	line.add_child(label)
	var row := _button(line, id, "", _activate.bind(_rows.size()))
	if _section != Section.CONTROLS:
		row.custom_minimum_size.y = 41
	row.accessibility_description = title
	line.draw.connect(_draw_pointer.bind(line, row))
	row.focus_entered.connect(line.queue_redraw)
	row.focus_exited.connect(line.queue_redraw)
	# The rule ends at the button, which the container moves after the first draw.
	row.item_rect_changed.connect(line.queue_redraw)
	_rows.append(row)
	return row


func _binding(slot: Dictionary) -> void:
	var row := _row(slot.id, slot.label)
	row.text = _prefs.bindings.label(slot.id, _prefs.values.bindings)
	row.set_meta("slot", slot)


func _switch(id: String, title: String) -> void:
	_cycle(id, title, [false, true], ["Off", "On"])


func _cycle(id: String, title: String, options: Array, names := [], suffix := "", volume := false) -> void:
	var btn := _row(id, title)
	var source: Dictionary = _prefs.values.volumes if volume else _prefs.values
	var index := options.find(source[id])
	if index < 0 and names.is_empty():
		options.append(source[id])
		options.sort()
		index = options.find(source[id])
	var step := func(direction: int) -> void:
		var at := wrapi(options.find(source[id]) + direction, 0, options.size())
		source[id] = options[at]
		_describe(btn, options, names, suffix, at)
		changed.emit("volumes" if volume else id)
	btn.set_meta("step", step)
	btn.draw.connect(_draw_arrows.bind(btn))
	btn.gui_input.connect(_point.bind(btn))
	_describe(btn, options, names, suffix, index)


func _describe(btn: Button, options: Array, names: Array, suffix: String, at: int) -> void:
	btn.text = str(options[at]) + suffix if names.is_empty() else String(names[at])


func _point(event: InputEvent, btn: Button) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		btn.set_meta("reverse", event.position.x < btn.size.x * 0.4)


func _activate(index: int) -> void:
	var btn := _rows[index]
	if btn.has_meta("slot"):
		_edit(btn)
	else:
		var reverse: bool = btn.get_meta("reverse", false)
		btn.set_meta("reverse", false)
		btn.get_meta("step").call(-1 if reverse else 1)


func _edit(btn: Button) -> void:
	_origin = btn.name
	_dialog = "bind"
	var slot: Dictionary = btn.get_meta("slot")
	_clean()
	_slot = slot
	_prompt.text = ("Change button for " if slot.pad else "Change key for ") + slot.label
	_columns = 4 if slot.pad else 5
	var grid := GridContainer.new()
	grid.columns = _columns
	_body.add_child(grid)
	var choices := GameBindings.pad_choices() if slot.pad else GameBindings.key_choices()
	for code: int in choices:
		var title := GameBindings.pad_name(code) if slot.pad else OS.get_keycode_string(code)
		var choice := _button(grid, "key%d" % code, title, _picked.bind(code))
		choice.custom_minimum_size.y = 34
		_rows.append(choice)
	_status.text = "Press a button or choose one above." if slot.pad else "Press a key or click a key above."
	_focus(_rows[0])


func _picked(code: int) -> void:
	if _slot.pad:
		var joy := InputEventJoypadButton.new()
		joy.button_index = code
		_assign(joy)
	else:
		var key := InputEventKey.new()
		key.physical_keycode = code
		_assign(key)


func _assign(event: InputEvent) -> void:
	var problem := _prefs.bindings.assign(_slot.id, event, _prefs.values.bindings)
	if problem != "":
		_status.text = problem + " Choose another."
		return
	changed.emit("bindings")
	_back()


func _confirm(kind: String) -> void:
	_origin = kind
	_dialog = kind
	_clean()
	_prompt.text = "Restore all settings?" if kind == RESET else "Save and leave the world?"
	var choices := HBoxContainer.new()
	_body.add_child(choices)
	_rows.append(_button(choices, "stay", "Keep playing" if kind != RESET else "Keep my choices", _back))
	_rows.append(_button(choices, "confirm", "Restore" if kind == RESET else "Save and quit", _commit))
	_columns = 2
	_status.text = "Your character and progress will not change." if kind == RESET else "Keep your saved character and progress."
	_focus(_rows[0])


func _commit() -> void:
	if _dialog == RESET:
		_prefs.reset()
		changed.emit("all")
		_back()
	else:
		leave.emit(false)


func warn_before_quit(message: String) -> void:
	_status.text = message
	_prompt.text = "Some changes could not be saved"
	if _columns == 2:
		_rows[1].text = "Retry"
		_rows.append(_button(_rows[0].get_parent(), "anyway", "Quit anyway", leave.emit.bind(true)))
		_columns = 3
	_focus(_rows[0])


func _back() -> void:
	if _dialog.is_empty():
		dismissed.emit()
		return
	_show_section()
	for btn in _rows + _footer:
		if btn.name == _origin:
			_focus(btn)
			return
	_focus(_tabs[_section])


func _focus(button: Button) -> void:
	button.grab_focus()
	if button in _rows:
		_reveal()


func _reveal() -> void:
	# A resize can change the scroll range. After a rebind the replacement
	# rows also have no geometry until the next container sort. The rows move
	# only after the scroll, so a second reveal in the same frame would measure
	# their old place and scroll twice as far.
	if _revealing:
		return
	_revealing = true
	await get_tree().process_frame
	_revealing = false
	var focus := get_viewport().gui_get_focus_owner()
	if focus in _rows:
		_scroll.ensure_control_visible(focus)


func _move(horizontal: int, vertical: int) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus in _tabs:
		if horizontal:
			_section = wrapi(_tabs.find(focus) + horizontal, 0, _tabs.size())
			_show_section()
			_focus(_tabs[_section])
		else:
			_focus(_rows[0] if vertical > 0 else _footer[0])
	elif focus in _rows:
		var i := _rows.find(focus)
		if horizontal and focus.has_meta("step"):
			focus.get_meta("step").call(horizontal)
		else:
			var j := i + horizontal + vertical * _columns
			if j < 0:
				_focus(_tabs[_section] if _dialog == "" else _footer[0])
			elif j >= _rows.size():
				_focus(_footer[0])
			else:
				_focus(_rows[j])
	elif focus in _footer and horizontal:
		var count := 1 if _dialog != "" else (3 if _can_quit else 2)
		_focus(_footer[wrapi(_footer.find(focus) + horizontal, 0, count)])
	else:
		_focus(_rows[-1] if vertical < 0 else (_tabs[_section] if _dialog == "" else _rows[0]))


## Consume digital input before the world, creator or log can see it.
## Mouse events still use Godot's normal GUI hit testing.
func handle(event: InputEvent) -> void:
	if event is InputEventMouse:
		return
	get_viewport().set_input_as_handled()
	if not event.is_pressed() or event.is_echo():
		return
	var key: int = event.keycode if event is InputEventKey else KEY_NONE
	var pad: int = event.button_index if event is InputEventJoypadButton else -1
	if key in [KEY_ESCAPE, KEY_F10] or pad in [JOY_BUTTON_B, JOY_BUTTON_START]:
		_back()
	elif _dialog == "bind" and ((event is InputEventKey and not _slot.pad) or (pad >= 0 and _slot.pad)):
		_assign(event)
	elif key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] or pad == JOY_BUTTON_A:
		var owner := get_viewport().gui_get_focus_owner() as Button
		if owner in _rows and owner.has_meta("step"):
			owner.get_meta("step").call(1)
		elif owner != null and is_ancestor_of(owner):
			owner.pressed.emit()
	elif key == KEY_UP or pad == JOY_BUTTON_DPAD_UP:
		_move(0, -1)
	elif key in [KEY_DOWN, KEY_TAB] or pad == JOY_BUTTON_DPAD_DOWN:
		_move(0, 1)
	elif key == KEY_LEFT or pad == JOY_BUTTON_DPAD_LEFT:
		_move(-1, 0)
	elif key == KEY_RIGHT or pad == JOY_BUTTON_DPAD_RIGHT:
		_move(1, 0)
