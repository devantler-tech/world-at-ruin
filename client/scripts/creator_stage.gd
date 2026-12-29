class_name CreatorStage
extends Control
## One stage behind both leaves of the creator. Only the live portrait needs
## to redraw during a turn. No cave camera, control or caption crosses it.

const DIVIDE := 0.56

var portrait := WardrobePortrait.new()
var turns := HBoxContainer.new()
var _painting := SubViewport.new()
var _ground := Control.new()
var _scale := 1.0


func setup() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var back := ColorRect.new()
	back.color = UiTheme.ASH_DEEP
	back.set_anchors_preset(PRESET_FULL_RECT)
	add_child(back)
	_painting.disable_3d = true
	_painting.size = Vector2i(1056, 1173)
	add_child(_painting)
	var backdrop := ColorRect.new()
	backdrop.material = ShaderMaterial.new()
	backdrop.material.shader = preload("res://shaders/wardrobe.gdshader")
	backdrop.set_anchors_preset(PRESET_FULL_RECT)
	_painting.add_child(backdrop)
	_painting.render_target_update_mode = SubViewport.UPDATE_ONCE
	var sky := TextureRect.new()
	sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sky.texture = _painting.get_texture()
	add_child(sky)
	_ground.clip_contents = true
	_ground.draw.connect(_draw_ground)
	add_child(_ground)
	add_child(portrait)
	portrait.setup()
	portrait.framing.connect(func(weight: float) -> void:
		_ground.modulate.a = weight
		_ground.queue_redraw())
	theme = UiTheme.creator_theme(true)
	add_child(turns)
	for direction in [-1, 1]:
		var button := Button.new()
		button.text = "Turn left" if direction < 0 else "Turn right"
		button.pressed.connect(portrait.turn.bind(direction))
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		turns.add_child(button)
	resized.connect(_layout.bind(sky))
	turns.minimum_size_changed.connect(_fit_turns)
	_layout(sky)


func _layout(sky: TextureRect) -> void:
	_scale = units(size)
	var split := roundf(size.x * DIVIDE)
	var bottom := roundf(size.y - 60 * _scale)
	sky.position = Vector2(split, 0)
	sky.size = Vector2(size.x - split, bottom)
	portrait.position = sky.position
	portrait.size = sky.size
	_ground.position = sky.position
	_ground.size = sky.size
	_ground.queue_redraw()
	turns.add_theme_constant_override("separation", roundi(6 * _scale))
	theme.set_font_size("font_size", "Button", roundi(14 * _scale))
	_fit_turns()


func _fit_turns() -> void:
	var margin := roundf(12 * _scale)
	turns.position = Vector2(portrait.position.x + margin, portrait.size.y + margin)
	turns.size = size - turns.position - Vector2.ONE * margin


static func units(extent: Vector2) -> float:
	return maxf(1.0, minf(extent.x / 800.0, extent.y / 450.0))


func _draw_ground() -> void:
	var foot := _ground.size * portrait.ground_position
	_ground.draw_set_transform(foot, 0, Vector2(1.0, 0.146) * _scale * portrait.ground_scale)
	var rim := Color(0.8, 0.58, 0.35, 0.64)
	_ground.draw_circle(Vector2.ZERO, 117, Color(0.26, 0.2, 0.17, 0.34))
	for radius in [116, 105, 78]:
		_ground.draw_arc(Vector2.ZERO, radius, 0, TAU, 128, rim, 2.8, true)
	for n in 40:
		var ray := Vector2.RIGHT.rotated(n * TAU / 40.0)
		_ground.draw_line(ray * 103, ray * (80 if n % 5 == 0 else 96), rim, 1.8)
	for n in 10:
		_ground.draw_circle(Vector2.ZERO, 92 - 4 * n, Color(0, 0, 0, 0.06))
	for side in ["l", "r"]:
		var contact := _ground.size * portrait.sole(side)
		_ground.draw_set_transform(contact, 0, Vector2(1.0, 0.19) * _scale * portrait.ground_scale)
		for n in 9:
			_ground.draw_circle(Vector2.ZERO, 25 - n * 1.7, Color(0, 0, 0, 0.20))


## A split sun, struck from two broken crescents. Neither edge of the
## inscription depends on spacing inside the words.
static func inscribe(title: Label, scale_factor: float) -> void:
	title.add_theme_font_override("font", UiTheme.title_font(title.get_theme_font_size("font_size")))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if not title.draw.is_connected(_draw_seal.bind(title)):
		title.draw.connect(_draw_seal.bind(title))
	title.set_meta("units", scale_factor)
	title.queue_redraw()


static func _draw_seal(title: Label) -> void:
	var unit: float = title.get_meta("units")
	var line := Color(0.82, 0.58, 0.31)
	var face := title.get_theme_font("font")
	var span := face.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x
	var space := (title.size.x - span) * 0.5 / unit
	for side in [-1, 1]:
		var anchor := title.size * 0.5 + Vector2(side * (span * 0.5 + 23 * unit), 0)
		title.draw_set_transform(anchor, 0, Vector2(side, 1) * unit)
		title.draw_line(Vector2(10, 0), Vector2(space - 28, 0), line, 0.9, true)
		title.draw_line(Vector2(15, 3), Vector2(space - 42, 3), Color(line, 0.48), 0.8, true)
		for start in [-1.22, PI - 1.22]:
			title.draw_arc(Vector2.ZERO, 7, start, start + 2.44, 16, line, 1.3, true)
		title.draw_colored_polygon(PackedVector2Array([Vector2(0, -11), Vector2(3, 0), Vector2(0, 11), Vector2(-3, 0)]), UiTheme.EMBER)
	title.draw_set_transform(Vector2.ZERO)


## A cold highlight behind dark cloth and a warmer rim under the collar.
## One small cached texture, shared by every portrait and brass setting.
static var _enamel: GradientTexture2D


static func patina() -> GradientTexture2D:
	if _enamel == null:
		_enamel = GradientTexture2D.new()
		_enamel.width = 192
		_enamel.height = 192
		_enamel.fill = GradientTexture2D.FILL_RADIAL
		_enamel.fill_from = Vector2(0.52, 0.39)
		_enamel.fill_to = Vector2(1.0, 0.80)
		_enamel.gradient = Gradient.new()
		_enamel.gradient.colors = PackedColorArray([Color("798d93"), Color("202329")])
	return _enamel
