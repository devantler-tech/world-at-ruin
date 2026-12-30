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

var _creator: CharacterCreator
var _portrait: WardrobePortrait
## Set while the player reads with larger text: the rows start below the hint,
## however many lines it takes.
var enlarged := false
var _plate := Panel.new()
var _groups := VBoxContainer.new()
var _cards := VBoxContainer.new()
var _actions := HBoxContainer.new()
var _turns := HBoxContainer.new()
var _title := Label.new()
var _hint := Label.new()
var _inspect: Button
var _slot := ""
var _mount_glow := GradientTexture2D.new()


func open(creator: CharacterCreator) -> void:
	_creator = creator
	name = "Wardrobe"
	theme = UiTheme.creator_theme(true)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_portrait = creator._stage.portrait
	_mount_glow.width = 224
	_mount_glow.height = 224
	_mount_glow.fill = GradientTexture2D.FILL_RADIAL
	_mount_glow.fill_from = Vector2(0.5, 0.5)
	_mount_glow.fill_to = Vector2(1.0, 0.5)
	_mount_glow.gradient = Gradient.new()
	_mount_glow.gradient.colors = PackedColorArray([Color("798385"), Color("26272a"), Color("171719"), Color.TRANSPARENT])
	_mount_glow.gradient.offsets = PackedFloat32Array([0.0, 0.8, 0.976, 1.0])
	for section: Control in [_plate, _groups, _cards, _actions, _turns, _title, _hint]:
		add_child(section)
	_title.text = "WARDROBE"
	_title.add_theme_color_override("font_color", UiTheme.EMBER)
	_hint.text = "Choose again to remove. Session pieces last until you quit."
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_color", UiTheme.MUTED)
	for slot: String in REGIONS:
		var region := _button(_groups, REGIONS[slot], _enter_group.bind(slot))
		region.name = slot
		region.alignment = HORIZONTAL_ALIGNMENT_LEFT
		region.focus_entered.connect(_show_group.bind(slot))
		region.size_flags_vertical = SIZE_EXPAND_FILL
		region.draw.connect(_mark.bind(region))
	_button(_actions, "Back to body", creator._back_to_body)
	if not creator.first_run:
		_button(_actions, "Cancel", creator._close.bind(false))
	var apply := _button(_actions, "Wake" if creator.first_run else "Apply", creator._close.bind(true))
	UiTheme.style_primary_button(apply, true)
	_button(_turns, "Turn left", _portrait.turn.bind(-1))
	_inspect = _button(_turns, "Inspect", _inspect_toggled)
	_inspect.toggle_mode = true
	_button(_turns, "Turn right", _portrait.turn.bind(1))
	_groups.get_node("torso").grab_focus()
	resized.connect(_layout)
	# After a large-to-small resize, minimums from the previous font
	# can still hold boxes open until the containers finish sorting.
	for section: Control in [_groups, _cards, _actions, _turns, _title, _hint]:
		section.minimum_size_changed.connect(_fit_sections)
	_layout()


func _button(container: Container, words: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = words
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.pressed.connect(action)
	container.add_child(button)
	return button


func _layout() -> void:
	var s := CreatorStage.units(size)
	var margin := roundi(12 * s)
	var font := roundi(13 * s)
	_plate.add_theme_stylebox_override("panel", UiTheme.forged_panel(0))
	theme.set_font_size("font_size", "Button", font)
	_title.add_theme_font_size_override("font_size", roundi(24 * s))
	_hint.add_theme_font_size_override("font_size", font)
	CreatorStage.inscribe(_title, s)
	_groups.add_theme_constant_override("separation", roundi(2 * s))
	_cards.add_theme_constant_override("separation", roundi(7 * s))
	_fit_sections()
	for card: Button in _cards.get_children():
		var extent := minf((size.y - roundf(130 * s) - margin) / _cards.get_child_count(), 108 * s)
		var inset := roundi(7 * s)
		var row := card.get_node("Row") as HBoxContainer
		row.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, inset)
		row.add_theme_constant_override("separation", roundi(11 * s))
		var icon := row.get_node("Icon") as TextureRect
		icon.custom_minimum_size.x = roundf(extent - 2 * inset)
		icon.texture = _creator.garment_picture(card.name, icon.custom_minimum_size.x > GarmentPicture.PIXELS.x)
		row.get_node("Words").add_theme_constant_override("separation", roundi(3 * s))
		row.get_node("Words/Name").add_theme_font_size_override("font_size", roundi(17 * s))
		for label: String in ["Info", "State"]:
			row.get_node("Words/" + label).add_theme_font_size_override("font_size", font)
	for group: Button in _groups.get_children():
		UiTheme.style_region(group, group.name == _slot, roundi(32 * s))
		group.queue_redraw()
	for row: HBoxContainer in [_actions, _turns]:
		row.add_theme_constant_override("separation", roundi(6 * s))
	_actions.get_child(-1).add_theme_font_size_override("font_size", roundi(16 * s))


func _fit_sections() -> void:
	var s := CreatorStage.units(size)
	var margin := roundi(12 * s)
	var split := roundf(size.x * CreatorStage.DIVIDE)
	var top := roundf(70 * s)
	var bottom := roundf(size.y - 60 * s)
	var region_width := roundf(116 * s)
	_plate.size = Vector2(split, size.y)
	_title.position = Vector2(margin, roundf(10 * s))
	_title.size = Vector2(split - margin * 2, roundf(30 * s))
	_hint.position = Vector2(margin, roundf(41 * s))
	_hint.size = Vector2(_title.size.x, roundf(22 * s))
	if enlarged:
		_hint.position.y = maxf(_hint.position.y, _title.position.y + _title.get_minimum_size().y)
		top = maxf(top, _hint.position.y + _hint.get_minimum_size().y + roundf(3 * s))
	_groups.position = Vector2(margin, top)
	_groups.size = Vector2(region_width, bottom - top)
	_cards.position = Vector2(margin * 2 + region_width, top)
	_cards.size = Vector2(split - margin - _cards.position.x, bottom - top)
	_actions.position = Vector2(margin, bottom + margin)
	_actions.size = Vector2(split - margin * 2, size.y - bottom - margin * 2)
	_turns.position = Vector2(split + margin, bottom + margin)
	_turns.size = Vector2(size.x - split - margin * 2, _actions.size.y)


## Small stamped signs for each body region, cut on a 16-unit square.
func _mark(tab: Button) -> void:
	var unit := CreatorStage.units(size)
	var ink := UiTheme.EMBER if tab.name == _slot else UiTheme.MUTED
	var center := Vector2(17 * unit, tab.size.y * 0.5)
	tab.draw_set_transform(center, 0, Vector2.ONE * unit)
	var path: PackedVector2Array
	match String(tab.name):
		"head":
			path = [Vector2(-6, 6), Vector2(-6, -2), Vector2(-3, -6), Vector2(3, -6), Vector2(6, -2), Vector2(6, 6), Vector2(2, 4), Vector2(2, 0), Vector2(4, -1), Vector2(-4, -1), Vector2(-2, 0), Vector2(-2, 4), Vector2(-6, 6)]
		"neck":
			tab.draw_arc(Vector2(0, -3), 6, 0, PI, 14, ink, 1.4, true)
			path = [Vector2(-2, 3), Vector2(0, 6), Vector2(2, 3)]
		"torso":
			path = [Vector2(-6, -4), Vector2(-3, -6), Vector2(0, -3), Vector2(3, -6), Vector2(6, -4), Vector2(4, 4), Vector2(0, 6), Vector2(-4, 4), Vector2(-6, -4)]
		"hands":
			path = [Vector2(-3, 6), Vector2(-6, 0), Vector2(-5, -2), Vector2(-3, 0), Vector2(-3, -6), Vector2(4, -5), Vector2(5, 0), Vector2(2, 6), Vector2(-3, 6)]
		"waist":
			tab.draw_rect(Rect2(-7, -2, 14, 4), ink, false, 1.2)
			tab.draw_rect(Rect2(-2, -3, 4, 6), ink)
		"pelvis":
			path = [Vector2(-4, -5), Vector2(4, -5), Vector2(7, 4), Vector2(0, 6), Vector2(-7, 4), Vector2(-4, -5)]
		"legs":
			path = [Vector2(-5, 6), Vector2(-4, -6), Vector2(4, -6), Vector2(5, 6), Vector2(2, 6), Vector2(0, -1), Vector2(-2, 6), Vector2(-5, 6)]
		"feet":
			path = [Vector2(-5, 5), Vector2(-5, -6), Vector2(1, -6), Vector2(1, 0), Vector2(6, 3), Vector2(6, 5), Vector2(-5, 5)]
		"ring_l", "ring_r":
			tab.draw_arc(Vector2(0, 1), 5, 0, TAU, 20, ink, 1.4, true)
			tab.draw_rect(Rect2(-2, -6, 4, 4), ink)
		_:
			path = [Vector2(0, -6), Vector2(5, 0), Vector2(0, 6), Vector2(-5, 0), Vector2(0, -6)]
			tab.draw_circle(Vector2.ZERO, 1.5, ink)
	if not path.is_empty():
		tab.draw_polyline(path, ink, 1.3, true)
	tab.draw_set_transform(Vector2.ZERO)


func _enter_group(slot: String) -> void:
	_show_group(slot)
	_cards.get_child(0).grab_focus()


func _show_group(slot: String) -> void:
	if _slot == slot:
		return
	_slot = slot
	_inspect.button_pressed = false
	for card in _cards.get_children():
		_cards.remove_child(card)
		card.queue_free()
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
	var mount := Control.new()
	mount.set_anchors_preset(PRESET_FULL_RECT)
	mount.show_behind_parent = true
	mount.mouse_filter = MOUSE_FILTER_IGNORE
	mount.draw.connect(_mount.bind(mount))
	mount.resized.connect(mount.queue_redraw)
	icon.add_child(mount)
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
	words.get_node("Name").add_theme_font_override("font", UiTheme.heading_font(0))
	words.get_node("Info").text = "%s   ·   %s" % [category, lifetime]
	words.get_node("Info").add_theme_color_override("font_color", UiTheme.MUTED)


func _select(piece: String, layer: String) -> void:
	_creator.choose_garment(_slot, layer, piece)
	_refresh()


func _inspect_toggled() -> void:
	_refresh()
	if not _inspect.button_pressed:
		_portrait.whole()


func _refresh() -> void:
	var session := _creator._player.wardrobe
	var shown := WardrobeGear.visible_pieces(_creator._recipe.get("equipment", {}), session)
	var saved := _creator._worn_by_layer(_slot).values()
	var inspect_piece := ""
	for card: Button in _cards.get_children():
		var piece := String(card.name)
		var selected: bool = piece in saved or session.get(_slot) == piece
		var state := card.get_node("Row/Words/State") as Label
		var finish := &"plain"
		state.text = ""
		if piece in shown:
			inspect_piece = piece
			state.text = "◆  Worn"
			finish = &"worn"
		elif selected:
			state.text = "◇  Hidden"
			finish = &"hidden"
		state.add_theme_color_override("font_color", UiTheme.WORN if piece in shown else UiTheme.HIDDEN)
		UiTheme.style_choice(card, finish)
		card.accessibility_name = "%s, %s, %s" % [CreatorNames.label(piece), card.get_node("Row/Words/Info").text, state.text]
	_inspect.disabled = inspect_piece == ""
	if _inspect.disabled:
		_inspect.button_pressed = false
	_inspect.text = "Full view" if _inspect.button_pressed else "Inspect"
	if _inspect.disabled:
		_inspect.text = "No item"
	_portrait.inspect(inspect_piece, _inspect.button_pressed, _slot)


func _mount(plate: Control) -> void:
	var r := minf(plate.size.x, plate.size.y) * 0.5
	var mid := plate.size * 0.5
	var rim := Color(0.88, 0.67, 0.45, 0.55)
	plate.draw_texture_rect(_mount_glow, Rect2(mid - Vector2.ONE * r, Vector2.ONE * r * 2), false)
	for theta in [0.17, PI + 0.17]:
		plate.draw_arc(mid, r, theta, theta + 2.8, 42, rim, 1.0, true)
