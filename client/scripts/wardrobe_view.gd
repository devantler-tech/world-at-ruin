class_name WardrobeView
extends Control
## Compare the three garments in one region with the player's current look.
## Every operation is an ordinary focusable button, including the turntable.

const REGIONS := {
	"head": "Head", "neck": "Neck", "torso": "Torso", "hands": "Hands",
	"waist": "Waist", "pelvis": "Hips", "legs": "Legs", "feet": "Feet",
	"ring_l": "Left ring", "ring_r": "Right ring",
	"trinket_1": "Trinket I", "trinket_2": "Trinket II",
}
const DIVIDE := 0.56
const MUTED := Color(0.78, 0.73, 0.65)
const GILT := Color(0.78, 0.55, 0.31)

var _creator: CharacterCreator
var _portrait := WardrobePortrait.new()
var _groups := VBoxContainer.new()
var _cards := VBoxContainer.new()
var _actions := HBoxContainer.new()
var _turns := HBoxContainer.new()
var _title := Label.new()
var _hint := Label.new()
var _metal := ShaderMaterial.new()
var _inspect: Button
var _slot := ""


func open(creator: CharacterCreator) -> void:
	_creator = creator
	name = "Wardrobe"
	theme = UiTheme.creator_theme()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.set_anchors_preset(PRESET_FULL_RECT)
	_metal.shader = preload("res://shaders/wardrobe.gdshader")
	background.material = _metal
	add_child(background)
	var inlay := Control.new()
	inlay.draw.connect(_draw_inlay.bind(inlay))
	add_child(inlay)
	add_child(_portrait)
	_portrait.setup()
	for section: Control in [_groups, _cards, _actions, _turns, _title, _hint]:
		add_child(section)
	_title.text = "WARDROBE"
	_title.add_theme_color_override("font_color", UiTheme.EMBER)
	_hint.text = "Choose again to remove. Session pieces last until you quit."
	_hint.add_theme_color_override("font_color", MUTED)
	for slot: String in REGIONS:
		var region := _button(_groups, REGIONS[slot], _enter_group.bind(slot))
		region.name = slot
		region.alignment = HORIZONTAL_ALIGNMENT_LEFT
		region.focus_entered.connect(_show_group.bind(slot))
		region.size_flags_vertical = SIZE_EXPAND_FILL
		var tab := StyleBoxEmpty.new()
		tab.content_margin_left = 10
		region.add_theme_stylebox_override("normal", tab)
	_groups.add_theme_constant_override("separation", 1)
	_button(_actions, "Back to body", creator._back_to_body)
	if not creator.first_run:
		_button(_actions, "Cancel", creator._close.bind(false))
	var apply := _button(_actions, "Wake" if creator.first_run else "Apply", creator._close.bind(true))
	UiTheme.style_primary_button(apply)
	_button(_turns, "Turn left", _portrait.turn.bind(-1))
	_inspect = _button(_turns, "Inspect", _refresh)
	_inspect.toggle_mode = true
	_button(_turns, "Turn right", _portrait.turn.bind(1))
	_redress()
	_groups.get_node("torso").grab_focus()
	resized.connect(_layout)
	resized.connect(inlay.queue_redraw)
	_layout()


func _button(container: Container, words: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = words
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.pressed.connect(action)
	container.add_child(button)
	return button


func _layout() -> void:
	var scale_factor := clampf(minf(size.x / 800.0, size.y / 450.0), 1.0, 1.9)
	var margin := roundf(13 * scale_factor)
	var split := roundf(size.x * DIVIDE)
	var top := roundf(72 * scale_factor)
	var bottom := size.y - roundf(63 * scale_factor)
	var region_width := roundf(split * 0.24)
	var font := roundi(12 + (scale_factor - 1.0) * 5.0)
	theme.set_font_size("font_size", "Button", font)
	_title.add_theme_font_size_override("font_size", roundi(20 * scale_factor))
	_hint.add_theme_font_size_override("font_size", font)
	_title.position = Vector2(margin, margin * 0.55).round()
	_hint.position = Vector2(margin, top * 0.55).round()
	_groups.position = Vector2(margin, top)
	_groups.size = Vector2(region_width, bottom - top)
	_cards.position = Vector2(margin * 2 + region_width, top)
	_cards.size = Vector2(split - margin - _cards.position.x, bottom - top)
	_cards.add_theme_constant_override("separation", roundi(7 * scale_factor))
	for card: Button in _cards.get_children():
		var extent := minf((_cards.size.y - margin) / _cards.get_child_count(), _cards.size.x * 0.37)
		var icon := card.get_node("Row/Icon") as TextureRect
		icon.custom_minimum_size.x = roundf(extent - margin)
		icon.texture = _creator.garment_picture(card.name, icon.custom_minimum_size.x > GarmentPicture.PIXELS.x)
		card.get_node("Row/Words/Name").add_theme_font_size_override("font_size", font + 4)
		for label: String in ["Info", "State"]:
			card.get_node("Row/Words/" + label).add_theme_font_size_override("font_size", font)
	_actions.position = Vector2(margin, bottom + margin)
	_actions.size = Vector2(split - margin * 2, size.y - bottom - margin * 2)
	_turns.position = Vector2(split + margin, bottom + margin)
	_turns.size = Vector2(size.x - split - margin * 2, _actions.size.y)
	_portrait.position = Vector2(split, 0)
	_portrait.size = Vector2(size.x - split, bottom + margin)
	_metal.set_shader_parameter("floor_height", _portrait.size.y * 0.929 / size.y)


func _draw_inlay(panel: Control) -> void:
	var split := roundf(size.x * DIVIDE)
	var middle := Vector2((size.x + split) * 0.5, size.y * 0.45)
	var radius := minf(size.x - split, size.y) * 0.43
	var bronze := Color(GILT, 0.29)
	for r: float in [radius, radius - 4.0]:
		panel.draw_arc(middle, r, 0, TAU, 144, bronze, 1.0, true)
	for step in 48:
		var ray := Vector2.RIGHT.rotated(TAU * step / 48)
		panel.draw_line(middle + ray * radius, middle + ray * (radius + (8 if step % 4 == 0 else 3)), bronze)
	panel.draw_line(Vector2(split, 0), Vector2(split, size.y), GILT)
	panel.draw_rect(Rect2(Vector2.ONE * 3, size - Vector2.ONE * 6), bronze, false)


func _enter_group(slot: String) -> void:
	_show_group(slot)
	_cards.get_child(0).grab_focus()


func _show_group(slot: String) -> void:
	if _slot == slot:
		return
	_slot = slot
	for card in _cards.get_children():
		_cards.remove_child(card)
		card.queue_free()
	for group: Button in _groups.get_children():
		var active := group.name == slot
		group.add_theme_color_override("font_color", UiTheme.EMBER if active else UiTheme.BONE)
		group.text = ("◆  " if active else "    ") + REGIONS[group.name]
	var registry := CharacterFactory.equipment_registry()
	for layer: String in CharacterFactory.LAYERS:
		for piece in CharacterCreator._pieces_in_slot(registry, slot, layer):
			_add_card(piece, layer)
		for piece: String in WardrobeGear.PIECES:
			var entry: Dictionary = WardrobeGear.PIECES[piece]
			if entry.slot == slot and entry.layer == layer:
				_add_card(piece, layer)
	var first := _cards.get_child(0) as Button
	for region: Button in _groups.get_children():
		region.focus_neighbor_right = region.get_path_to(first)
	var last := _cards.get_child(-1) as Button
	last.focus_neighbor_bottom = last.get_path_to(_actions.get_child(-1))
	_actions.get_child(-1).focus_neighbor_top = _actions.get_child(-1).get_path_to(last)
	_layout()
	_refresh()


func _add_card(piece: String, layer: String) -> void:
	var card := _button(_cards, "", _select.bind(piece, layer))
	card.name = piece
	card.size_flags_vertical = SIZE_EXPAND_FILL
	card.focus_neighbor_left = card.get_path_to(_groups.get_node(_slot))
	card.focus_neighbor_right = card.get_path_to(_turns.get_child(0))
	var row := HBoxContainer.new()
	row.name = "Row"
	row.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 7)
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(row)
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.name = "Words"
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(words)
	var category := "Armour" if layer == "armor" else "Clothing"
	if _slot in WardrobeGear.JEWELLERY:
		category = "Jewellery"
	var lifetime := "Session" if piece in WardrobeGear.PIECES else "Saved"
	for field: String in ["Name", "Info", "State"]:
		var label := Label.new()
		label.name = field
		words.add_child(label)
	words.get_node("Name").text = CreatorNames.label(piece)
	words.get_node("Info").text = "%s   ·   %s" % [category, lifetime]
	words.get_node("Info").add_theme_color_override("font_color", MUTED)


func _select(piece: String, layer: String) -> void:
	_creator.choose_garment(_slot, layer, piece)
	_redress()
	_refresh()


func _redress() -> void:
	_portrait.dress(_creator._recipe, _creator._player.wardrobe)


func _refresh() -> void:
	var session := _creator._player.wardrobe
	var shown := WardrobeGear.visible_pieces(_creator._recipe.get("equipment", {}), session)
	var saved := _creator._worn_by_layer(_slot).values()
	var inspect_piece := ""
	for card: Button in _cards.get_children():
		var piece := String(card.name)
		var selected: bool = piece in saved or session.get(_slot) == piece
		var state := card.get_node("Row/Words/State") as Label
		state.text = ""
		if piece in shown:
			inspect_piece = piece
			state.text = "◆  Worn"
		elif selected:
			state.text = "◇  Hidden"
		state.add_theme_color_override("font_color", UiTheme.EMBER)
		var box := UiTheme.panel_box(4)
		box.bg_color = Color(0.27, 0.18, 0.10, 0.8) if selected else Color(0.17, 0.15, 0.13, 0.72)
		box.border_color = GILT if selected else Color(0.31, 0.26, 0.21)
		card.add_theme_stylebox_override("normal", box)
		card.accessibility_name = "%s, %s, %s" % [CreatorNames.label(piece), card.get_node("Row/Words/Info").text, state.text]
	_inspect.disabled = inspect_piece == ""
	if _inspect.disabled:
		_inspect.button_pressed = false
	_inspect.text = "Full view" if _inspect.button_pressed else "Inspect"
	_metal.set_shader_parameter("full_length", not _inspect.button_pressed)
	_portrait.inspect(inspect_piece, _inspect.button_pressed)
