class_name SettingsFrame
extends PanelContainer
## A worked rim, a small sun and faint irregular seams in dark stone.
## Redraw on resize only. No animation, external textures or extra viewport.

func _ready() -> void:
	theme = UiTheme.creator_theme()
	var box := UiTheme.panel_box(18)
	box.bg_color = Color("1b1715")
	box.shadow_size = 12
	box.shadow_color = Color(0, 0, 0, 0.55)
	add_theme_stylebox_override("panel", box)
	resized.connect(_fit)
	minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	var visible_size := get_viewport_rect().size
	size = (visible_size - Vector2(30, 26)).min(Vector2(896, 630))
	position = ((visible_size - size) / 2.0).floor()
	queue_redraw()


func _draw() -> void:
	var ink := Color("815e3e")
	var rim := Rect2(Vector2(5, 5), size - Vector2(10, 10))
	draw_rect(rim, Color(ink, 0.45), false)
	for x in [rim.position.x, rim.end.x]:
		for y in [rim.position.y, rim.end.y]:
			var p := Vector2(x, y)
			var dx := 1 if x < size.x * 0.5 else -1
			var dy := 1 if y < size.y * 0.5 else -1
			draw_line(p + Vector2(0, 12 * dy), p + Vector2(12 * dx, 0), ink, 1.0, true)
	var center := Vector2(38, 38)
	draw_arc(center, 10, 0, TAU, 48, UiTheme.EMBER, 1.4, true)
	for tick in 16:
		var ray := Vector2.RIGHT.rotated(tick * TAU / 16.0)
		draw_line(center + 12 * ray, center + (18 if tick % 4 == 0 else 15) * ray, ink, 1.0, true)
	draw_colored_polygon(PackedVector2Array([center + Vector2(0, -8), center + Vector2(4, 0),
		center + Vector2(0, 8), center - Vector2(4, 0)]), UiTheme.EMBER)
	var grain := RandomNumberGenerator.new()
	grain.seed = 2064
	for i in 380:
		var start := Vector2(grain.randf_range(12, size.x - 42), grain.randf_range(8, size.y - 8))
		draw_line(start, start + Vector2(grain.randf_range(1, 26), -1), Color(ink, 0.06))
