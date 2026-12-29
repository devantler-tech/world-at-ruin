class_name CreatorLeaf
extends RefCounted
## The compact creator uses a row of four portrait seals. Only the text
## beneath them changes on focus. The three folds stay in the scroll area
## and the exit never scrolls out of reach.

var _roster := HBoxContainer.new()
var _caption := Label.new()
var _creator: CharacterCreator
var _panel: PanelContainer
var _presets: Dictionary = {}


func build(creator: CharacterCreator, panel: PanelContainer, scroll: ScrollContainer, content: VBoxContainer) -> void:
	_creator = creator
	_panel = panel
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var column := panel.get_node("Column") as VBoxContainer
	var entry := column.get_node("Wardrobe") as Button
	var title := column.get_child(0) as Label
	var words := column.get_child(1) as Label
	title.text = "THE WANDERER" if creator.first_run else "RESHAPE"
	words.text = "Picking a portrait replaces your shape and outfit."
	words.autowrap_mode = TextServer.AUTOWRAP_OFF
	words.add_theme_color_override("font_color", UiTheme.MUTED)
	entry.text = "WARDROBE    ›"
	entry.add_theme_font_override("font", UiTheme.heading_font(2))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(_roster)
	content.add_child(_caption)
	_caption.add_theme_color_override("font_color", UiTheme.MUTED)
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for preset: String in CharacterCreator.PRESETS:
		_seal(preset)
	# Entry → portraits in their original order → the first fold.
	var first := _roster.get_child(0) as Button
	entry.focus_neighbor_bottom = entry.get_path_to(first)
	for choice: Button in _roster.get_children():
		choice.focus_neighbor_top = choice.get_path_to(entry)
		choice.focus_neighbor_bottom = choice.get_path_to(creator._sections[0])
		choice.focus_next = choice.get_path_to(creator._sections[0])
		if choice.get_index() < _roster.get_child_count() - 1:
			choice.focus_next = choice.get_path_to(_roster.get_child(choice.get_index() + 1))
	content.move_child(_roster, 0)
	content.move_child(_caption, 1)
	_creator._stage.resized.connect(_layout)
	_panel.minimum_size_changed.connect(_fit)
	_layout()


func _seal(preset: String) -> void:
	var choice := Button.new()
	choice.name = preset
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.accessibility_name = preset.capitalize()
	choice.pressed.connect(_creator._on_preset.bind(preset))
	choice.focus_entered.connect(_describe.bind(preset))
	choice.focus_exited.connect(_describe_current)
	_roster.add_child(choice)
	var ground := TextureRect.new()
	ground.name = "Ground"
	ground.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ground.texture = CreatorStage.patina()
	choice.add_child(ground)
	var portrait := ArchetypePortrait.new()
	portrait.name = "Bust"
	choice.add_child(portrait)
	portrait.setup(preset)
	portrait.viewport().transparent_bg = true
	# Stretching a settled thumbnail reallocates its render target. The
	# engine also wakes a container's viewport when it becomes visible.
	# Refresh one frame in either case, then keep the cached image.
	portrait.resized.connect(_refresh_image.bind(portrait))
	portrait.visibility_changed.connect(_refresh_image.bind(portrait))
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-28, -109, 0)
	rim.light_color = Color("99d6ff")
	rim.light_energy = 1.8
	portrait.viewport().add_child(rim)
	_creator._portraits.append(portrait)
	var label := Label.new()
	label.name = "Name"
	label.text = preset.capitalize()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", UiTheme.heading_font(0))
	choice.add_child(label)
	_presets[preset] = CharacterFactory.load_recipe(ArchetypePortrait.recipe_path(preset))


func _refresh_image(portrait: ArchetypePortrait) -> void:
	if portrait.is_settled() and portrait.is_visible_in_tree():
		portrait.viewport().render_target_update_mode = SubViewport.UPDATE_ONCE


func _describe(preset: String) -> void:
	_caption.text = CharacterCreator.PRESET_BLURBS[preset]


func _describe_current() -> void:
	_caption.text = ""
	for choice: Button in _roster.get_children():
		if choice.has_focus():
			_describe(choice.name)
			return
	for preset: String in _presets:
		if _matches(preset):
			_describe(preset)
			return
	_caption.text = "Your own shape. Pick a portrait to start again."


func _matches(preset: String) -> bool:
	for field in ["shapes", "bone_scale", "bone_girth", "joint_push"]:
		if _creator._recipe.get(field, {}) != _presets[preset].get(field, {}):
			return false
	return true


func refresh() -> void:
	for choice: Button in _roster.get_children():
		var selected := _matches(choice.name)
		UiTheme.style_choice(choice, &"chosen" if selected else &"plain")
		choice.get_node("Name").add_theme_color_override("font_color", UiTheme.EMBER if selected else UiTheme.BONE)
		choice.accessibility_name = String(choice.name).capitalize() + (", chosen" if selected else "")
	_describe_current()


func _fit() -> void:
	# Container minimums change asynchronously on e.g. a 4K → 800 resize.
	# Refit once the old-size text stops holding the exit row off screen.
	var screen := _creator._stage.size
	_panel.size = Vector2(roundf(screen.x * CreatorStage.DIVIDE), screen.y)


func _layout() -> void:
	var screen := _creator._stage.size
	var s := CreatorStage.units(screen)
	var margin := roundi(12 * s)
	var font := roundi(13 * s)
	var column := _panel.get_node("Column") as VBoxContainer
	_panel.add_theme_stylebox_override("panel", UiTheme.forged_panel(margin))
	_panel.custom_minimum_size.x = 0
	_panel.theme.set_font_size("font_size", "Label", font)
	UiTheme.size_sliders(_panel.theme, s)
	for kind in ["Button", "OptionButton", "PopupMenu"]:
		_panel.theme.set_font_size("font_size", kind, font)
	var title := column.get_child(0) as Label
	title.add_theme_font_size_override("font_size", roundi(24 * s))
	CreatorStage.inscribe(title, s)
	column.add_theme_constant_override("separation", roundi(5 * s))
	column.get_child(1).add_theme_font_size_override("font_size", font)
	column.get_child(1).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.get_child(2).add_theme_font_size_override("font_size", roundi(15 * s))
	column.get_child(2).custom_minimum_size.y = roundf(30 * s)
	_roster.get_parent().add_theme_constant_override("separation", roundi(4 * s))
	_roster.add_theme_constant_override("separation", roundi(5 * s))
	_caption.custom_minimum_size.y = roundf(39 * s)
	for choice: Button in _roster.get_children():
		choice.custom_minimum_size.y = roundf(126 * s)
		for plate: Control in [choice.get_node("Bust"), choice.get_node("Ground")]:
			plate.custom_minimum_size = Vector2.ZERO
			plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, roundi(5 * s))
			plate.offset_bottom = -roundf(26 * s)
		var label := choice.get_node("Name") as Label
		label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		label.offset_top = -roundf(25 * s)
		label.offset_bottom = -roundf(4 * s)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", roundi(14 * s))
	for header: Button in _creator._sections:
		header.add_theme_font_override("font", UiTheme.heading_font(1))
		header.add_theme_font_size_override("font_size", font)
		header.custom_minimum_size.y = roundf(27 * s)
	for row: HBoxContainer in _roster.get_parent().find_children("*", "HBoxContainer", true, false):
		if row == _roster:
			continue
		row.get_child(0).custom_minimum_size.x = roundf(130 * s)
		row.custom_minimum_size.y = roundf(28 * s)
		var picker := row.get_child(1) as OptionButton
		if picker != null and picker != _creator._skin_picker:
			picker.add_theme_constant_override("icon_max_width", roundi(CharacterCreator.GARMENT_ON_BUTTON * s))
			for index in range(1, picker.item_count):
				picker.get_popup().set_item_icon_max_width(index, roundi(CharacterCreator.GARMENT_IN_MENU * s))
	for heading: Label in _creator._sections[-1].get_parent().get_child(-1).find_children("*", "Label", false, false):
		heading.add_theme_font_size_override("font_size", font)
	var actions := column.get_child(-1) as HBoxContainer
	actions.custom_minimum_size.y = roundf(36 * s)
	actions.get_child(0).add_theme_font_size_override("font_size", roundi(16 * s))
	_fit()
