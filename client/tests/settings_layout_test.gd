extends Node
## Measure the real type and plates after the reading preference settles.
## The input test already covers live editing, persistence and both entry points.

var _page := SettingsPage.new()
var _reader := ReadingStyle.new()
var _failures := PackedStringArray()


func _ready() -> void:
	add_child(_reader)
	add_child(_page)
	_page.setup(GamePreferences.new())
	for window in [Vector2i(800, 450), Vector2i(2400, 800)]:
		get_window().size = window
		_page.present(true, "")
		await _measure()
	if _failures.is_empty():
		print("TEST PASS — settings plates, focus and text fit in both windows at all three reading sizes")
	else:
		push_error("TEST FAIL — " + ", ".join(_failures))
	get_tree().quit(0 if _failures.is_empty() else 1)


func _measure() -> void:
	for percent in [100, 115, 130, 100]:
		_reader.apply(percent, percent == 130)
		for index in SettingsPage.TABS.size():
			_page._choose_tab(index)
			await _settle()
			_section(index, percent)
	_page._choose_tab(0)
	_reader.apply(130, true)
	await _settle()
	# Exercise the long prompt, five-column picker and a failed save.
	_page._edit(_page.find_child("character_editor_0", true, false))
	await _settle()
	_fit_words()
	_page._back()
	_page._confirm(SettingsPage.QUIT)
	_page.warn_before_quit(GamePreferences.CHANGED)
	await _settle()
	_fit_words()


func _settle() -> void:
	for frame in 3:
		await get_tree().process_frame


func _section(index: int, percent: int) -> void:
	var tab := _page._tabs[index]
	var first := _page._rows[0]
	if not tab.button_pressed or not first.has_focus():
		_failures.append("section and focus disagree on " + tab.text)
	if first.get_theme_font_size("font_size") != roundi(14 * percent / 100.0):
		_failures.append("row size drift on " + tab.text)
	var back := _page._footer[0]
	if back.get_theme_stylebox("normal") != first.get_theme_stylebox("normal"):
		_failures.append("Back takes priority over " + first.text)
	if not _page.get_theme_stylebox("panel") is StyleBoxTexture or not first.get_theme_stylebox("focus") is StyleBoxTexture:
		_failures.append("missing forged frame or focus")
	var area := _page._scroll.get_global_rect()
	for row in _page._rows:
		if row.has_meta("slot") and row.name != "move_forward_0":
			continue
		if not area.encloses(row.get_global_rect()):
			_failures.append("initial choice out of reach on " + tab.text + " " + row.text)
	_fit_words()


func _fit_words() -> void:
	if not get_viewport().get_visible_rect().encloses(_page.get_global_rect()):
		_failures.append("frame outside window")
	for item: Control in _page.find_children("*", "Control", true, false):
		if not item.is_visible_in_tree() or not (item is Button or item is Label):
			continue
		if item == _page._status:
			if item.get_visible_line_count() < item.get_line_count():
				_failures.append("truncated message")
			continue
		var text_size := item.get_theme_font_size("font_size")
		var font := item.get_theme_font("font")
		var width := font.get_string_size(item.text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
		var room := item.size.x
		if item is Button:
			room -= item.get_theme_stylebox("normal").get_minimum_size().x
		elif item == _page._heading:
			room -= 66  # Two split suns and the gap beside each.
		if width > room + 1:
			_failures.append("clipped word on " + item.text)
