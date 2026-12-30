class_name SettingsFrame
extends PanelContainer
## Use the same etched iron and brass edges as the character screens.
## All marks are drawn on their controls and have no input area of their own.

enum Section { CONTROLS, PICTURE, SOUND, READING }


func _ready() -> void:
	theme = UiTheme.creator_theme(true)
	add_theme_stylebox_override("panel", UiTheme.forged_panel(16))
	minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	var visible_size := get_viewport_rect().size
	size = (visible_size - Vector2(30, 26)).min(Vector2(896, 630))
	position = ((visible_size - size) / 2.0).floor()


func _stamp(tab: Button, section: Section) -> void:
	tab.custom_minimum_size.y = 46
	tab.add_theme_font_override("font", UiTheme.heading_font())
	# Keep the sign clear of the word even at the largest text size.
	for state in ["normal", "hover", "pressed"]:
		var plate := tab.get_theme_stylebox(state).duplicate() as StyleBox
		plate.content_margin_left = 38
		tab.add_theme_stylebox_override(state, plate)
	tab.add_theme_stylebox_override("hover_pressed", tab.get_theme_stylebox("pressed"))
	tab.add_theme_color_override("font_hover_pressed_color", UiTheme.PARCHMENT)
	tab.draw.connect(_draw_sign.bind(tab, section))


func _draw_sign(tab: Button, section: Section) -> void:
	var ink := UiTheme.EMBER if tab.button_pressed else UiTheme.MUTED
	var center := Vector2(25, tab.size.y * 0.5)
	if tab.button_pressed:
		# This notch stays with the section when the hot rim moves to a value.
		var foot := Vector2(tab.size.x * 0.5, tab.size.y - 5)
		tab.draw_line(foot - Vector2(32, 0), foot + Vector2(32, 0), ink)
		tab.draw_colored_polygon([foot + Vector2(-5, 0), foot + Vector2(0, -4), foot + Vector2(5, 0)], ink)
	tab.draw_set_transform(center)
	match section:
		Section.CONTROLS:
			# Four arrowheads around a square rivet.
			for i in 4:
				tab.draw_set_transform(center, i * PI * 0.5)
				tab.draw_colored_polygon([Vector2(-2, -3), Vector2(-2, -7), Vector2(-5, -7),
					Vector2(0, -13), Vector2(5, -7), Vector2(2, -7), Vector2(2, -3)], ink)
			tab.draw_rect(Rect2(-1.5, -1.5, 3, 3), ink)
		Section.PICTURE:
			tab.draw_rect(Rect2(-11, -8, 22, 16), ink, false, 1.6, true)
			tab.draw_circle(Vector2(5, -3), 2, ink, true, -1, true)
			tab.draw_colored_polygon([Vector2(-9, 6), Vector2(-3, -4), Vector2(2, 3),
				Vector2(5, 0), Vector2(9, 6)], ink)
		Section.SOUND:
			# Cast bell, clapper and two ringing shoulders.
			tab.draw_circle(Vector2(0, -9), 2, ink)
			tab.draw_circle(Vector2(0, 8), 2.4, ink)
			tab.draw_colored_polygon([Vector2(-9, 5), Vector2(-6, 1), Vector2(-5, -5),
				Vector2(-2, -8), Vector2(2, -8), Vector2(5, -5), Vector2(6, 1), Vector2(9, 5)], ink)
			for angle in [0, PI]:
				tab.draw_arc(Vector2(0, -2), 10, angle - 0.47, angle + 0.47, 10, ink, 1.6, true)
		Section.READING:
			for side in [-1, 1]:
				tab.draw_set_transform(center, 0, Vector2(side, 1))
				tab.draw_polyline([Vector2(0, 9), Vector2(5, 6), Vector2(11, 6),
					Vector2(11, -8), Vector2(5, -8), Vector2(0, -5), Vector2(0, 9)], ink, 1.6, true)
				for y in [-2, 2]:
					tab.draw_line(Vector2(3, y), Vector2(8, y - 2), ink, 1.3, true)
	tab.draw_set_transform(Vector2.ZERO)


func _draw_pointer(line: Control, button: Button) -> void:
	if not button.has_focus():
		return
	var mid := line.size.y * 0.5
	line.draw_colored_polygon([Vector2(5, mid), Vector2(10, mid - 7),
		Vector2(15, mid), Vector2(10, mid + 7)], UiTheme.EMBER)
	line.draw_line(Vector2(21, line.size.y - 2), Vector2(button.position.x - 8, line.size.y - 2),
		Color(UiTheme.EMBER_DIM, 0.65))


func _draw_arrows(button: Button) -> void:
	var ink := UiTheme.EMBER if button.has_focus() else UiTheme.MUTED
	for side in [-1, 1]:
		var tip := button.size * 0.5 + Vector2(side * (button.size.x * 0.5 - 17), 0)
		var inset := Vector2(-side * 6, 6)
		button.draw_polyline([tip + inset, tip, tip + Vector2(inset.x, -6)], ink, 2, true)
