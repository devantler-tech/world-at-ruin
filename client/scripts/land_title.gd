class_name LandTitle
extends Control
## The name of a land the player has just reached: large letters over a thin ember
## line that opens from the middle, and below it how many lands are found.
## It fades by itself and never takes input.

const LETTER_GAP := 9
const TOP := 176.0
const HEIGHT := 112.0
## Half the length of the open line, in pixels.
const LINE_REACH := 210.0
const LINE_Y := 60.0
const OPEN_TIME := 0.9
const HOLD_TIME := 2.6
const FADE_TIME := 1.3

var less_motion := false
var _name := Label.new()
var _count := Label.new()
var _tween: Tween
var _shade: GradientTexture2D
## How far the line is open, 0 to 1.
var _open := 0.0:
	set(value):
		_open = value
		queue_redraw()


func _init() -> void:
	name = "LandTitle"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_top = TOP
	offset_bottom = TOP + HEIGHT
	var spaced := FontVariation.new()
	spaced.base_font = ThemeDB.fallback_font
	spaced.spacing_glyph = LETTER_GAP
	_name.add_theme_font_override("font", spaced)
	_line(_name, 0.0, UiTheme.FONT_LAND, UiTheme.BONE)
	_line(_count, LINE_Y + 10.0, UiTheme.FONT_TOAST, UiTheme.EMBER)
	# A soft dark patch, so the letters stay readable in front of a bright sky.
	var gradient := Gradient.new()
	gradient.set_color(0, Color(UiTheme.ASH_DEEP, 0.55))
	gradient.set_color(1, Color(UiTheme.ASH_DEEP, 0.0))
	_shade = GradientTexture2D.new()
	_shade.gradient = gradient
	_shade.fill = GradientTexture2D.FILL_RADIAL
	_shade.fill_from = Vector2(0.5, 0.5)
	_shade.fill_to = Vector2(1.0, 0.5)


func announce(land: String, found: int, total: int) -> void:
	_name.text = land.to_upper()
	_count.text = "%d of %d lands found" % [found, total]
	hush()
	_open = 1.0 if less_motion else 0.0
	_tween = create_tween()
	if less_motion:
		modulate.a = 1.0
	else:
		_tween.tween_property(self, "modulate:a", 1.0, OPEN_TIME * 0.6)
		_tween.parallel().tween_property(self, "_open", 1.0, OPEN_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_interval(HOLD_TIME)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)


## Whether a land is being named right now.
func showing() -> bool:
	return _tween != null and _tween.is_running()


## Takes the title off the screen at once.
func hush() -> void:
	if _tween != null:
		_tween.kill()
	modulate.a = 0.0


## What the title said last, as one sentence.
func said() -> String:
	return "" if _name.text.is_empty() else "%s. %s." % [_name.text, _count.text]


func _draw() -> void:
	var middle := Vector2(size.x * 0.5, LINE_Y)
	var patch := Vector2(LINE_REACH * 3.2, HEIGHT * 2.2)
	draw_texture_rect(_shade, Rect2(middle - patch * 0.5, patch), false)
	var clear := Color(UiTheme.EMBER, 0.0)
	for side: float in [-1.0, 1.0]:
		var end := middle + Vector2(side * LINE_REACH * _open, 0.0)
		draw_polyline_colors([middle, end], [UiTheme.EMBER, clear], 2.0, true)
	var mark := 5.0 * _open
	if mark > 0.5:
		draw_colored_polygon([middle + Vector2(0, -mark), middle + Vector2(mark, 0), middle + Vector2(0, mark), middle + Vector2(-mark, 0)], UiTheme.EMBER)


func _line(label: Label, top: float, font_size: int, color: Color) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(UiTheme.ASH_DEEP, 0.8))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	label.offset_top = top


## How far the middle of the letters is from the middle of the screen, in pixels.
func off_centre() -> float:
	return absf(_name.get_global_rect().get_center().x - get_viewport_rect().get_center().x)
