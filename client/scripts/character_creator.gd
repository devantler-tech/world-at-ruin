class_name CharacterCreator
extends CanvasLayer
## The character creation screen — the first thing a new wanderer ever does,
## and (early-build testing, maintainer direction 2026-07-17) reachable any
## time with C to reshape the character.
##
## No separate scene, no loading screen: the world stays live behind it. The
## player's own in-world body is the preview — shape sliders drive its blend
## weights immediately; bone sliders rebuild the body on release (bone edits
## are rest-pose surgery, not a per-frame knob). A portrait camera and a
## soft key light are brought along and removed on close.

signal applied(recipe: Dictionary)
signal closed

## One palette for the screen, owned by the theme — these are the two marks the
## theme cannot express as a control style (a heading's colour, the blurb's).
const COL_DIM := UiTheme.BONE_DIM
const COL_EMBER := UiTheme.EMBER

const PRESET_DIR := "res://recipes/"
const PRESETS := ["wanderer", "villager", "elder", "brute"]
## Names this production writer may ORIGINATE. Reader registries deliberately
## grow one retained release earlier; keeping activation in a separate resource
## makes that safe expansion state representable and base-comparable in CI.
const WRITER_VOCABULARY_PATH := "res://registries/character_writer_vocabulary.json"

## What each archetype is, in the player's terms. The recipes carry their own
## `comment`, but those are written for whoever maintains the kit ("first recipe
## on the gender/phenotype axes") — not for someone choosing a body.
const PRESET_BLURBS := {
	"wanderer": "Heroic but human. You wake in the rags the Ruin left you.",
	"villager": "An ordinary body for ordinary people — most of the living are these.",
	"elder": "The village matriarch's silhouette. A woman the Ruin could not kill.",
	"brute": "Mass, reach, and a head built for headbutting.",
}

## How the kit's shape sliders are grouped in the panel, in display order:
## section title, then the shape-name prefixes that belong to it. First match
## wins, so a shape lands in exactly one section.
##
## The kit exposes 29 shape sliders and the panel used to place all of them in
## one undifferentiated run under a single BUILD heading — the "debug panel"
## the first screen of the game read as (#270). Grouping is keyed on the shape
## NAMES rather than a group-specific list. `_shape_names()` takes the
## production-activated subset of the live mesh; anything activated but
## unmatched falls into SHAPE_GROUP_FALLBACK, so writer vocabulary never
## silently vanishes from the screen.
const SHAPE_GROUPS := [
	["ARCHETYPE", ["body_"]],
	["HERITAGE", ["phenotype_"]],
	["TORSO", ["torso_", "shoulders_", "waist_", "belly", "hips_", "buttocks_", "neck_"]],
	["LIMBS", ["arms_", "legs_"]],
	["FACE", ["head_", "chin_", "jaw_", "nose_"]],
]
const SHAPE_GROUP_FALLBACK := "OTHER"

## Bone sliders: label, recipe field, bone key, range. Kept deliberately
## short — the interesting range of each op before skinning artifacts.
const BONE_SLIDERS := [
	["Shoulders", "joint_push", "upperarm", 0.94, 1.15],
	["Hands", "bone_scale", "hand", 0.9, 1.35],
	["Feet", "bone_scale", "foot", 0.9, 1.25],
	["Head", "bone_scale", "head", 0.92, 1.12],
	["Forearms", "bone_girth", "lowerarm", 0.9, 1.25],
	["Calves", "bone_girth", "calf", 0.9, 1.25],
]

## How wide a garment's picture is drawn in an open menu and on a closed one.
const GARMENT_IN_MENU := 56
const GARMENT_ON_BUTTON := 28

var first_run := false

var _player: Player
var _recipe: Dictionary
var _initial_recipe: Dictionary
var _initial_wardrobe: Dictionary
var _wardrobe: WardrobeView
var _stage: CreatorStage
var _leaf: CreatorLeaf
var _shape_sliders := {}
var _bone_sliders := {}
var _outfit_pickers := {}
var _skin_picker: OptionButton
var _sections: Array[Button] = []
var _portraits: Array[ArchetypePortrait] = []
var _garment_pictures: Array[GarmentPicture] = []
var _camera: Camera3D
var _light: DirectionalLight3D
var _syncing := false
var _dragging_frame := false
static var _writer_vocabulary: Dictionary = {}


## Builds and shows the creator over a live player. `initial` is the starting
## recipe (the saved character, or the wanderer preset for a first run).
func open(player: Player, initial: Dictionary, p_first_run: bool) -> void:
	_player = player
	_recipe = initial.duplicate(true)
	_initial_recipe = initial.duplicate(true)
	_initial_wardrobe = player.wardrobe.duplicate()
	first_run = p_first_run
	_player.control_enabled = false
	_player.set_character(_recipe)
	_bind_pad("ui_accept", JOY_BUTTON_A)
	_bind_pad("ui_cancel", JOY_BUTTON_B)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if OS.get_environment("WAR_WARDROBE") == "1":
		_stage = CreatorStage.new()
		add_child(_stage)
		_stage.setup()
		_stage.portrait.dress(_recipe, _player.wardrobe)
		# The studio is opaque. Keep the world ticking but don't paint the
		# whole cave underneath it. Restore on every exit, even a scene swap.
		var screen := get_viewport()
		var was_disabled := screen.disable_3d
		screen.disable_3d = true
		tree_exiting.connect(func() -> void: screen.disable_3d = was_disabled, CONNECT_ONE_SHOT)
	else:
		_build_portrait_rig()
	_build_panel()
	_sync_sliders_from_recipe()


## Godot can supply the D-pad without supplying accept or cancel. Borrow
## those two buttons only while the creator has control of the player.
func _bind_pad(action: StringName, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)
		tree_exiting.connect(func() -> void: InputMap.action_erase_event(action, event), CONNECT_ONE_SHOT)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _wardrobe != null:
		_back_to_body()
		get_viewport().set_input_as_handled()
	elif not first_run:
		_close(false)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	# Track the body — it settles onto the floor for a few ticks after spawn.
	if _camera != null and _player != null:
		var eye := _player.global_position + Vector3(0, 1.0, 0)
		_camera.look_at(eye, Vector3.UP)
	if realize_next_portrait() == null:
		take_next_garment_picture()


## Takes ONE garment picture, once every portrait is done. False when none is left.
func take_next_garment_picture() -> bool:
	for picture in _garment_pictures:
		if not picture.is_taken:
			picture.take()
			return true
	return false


## Builds ONE archetype portrait's body, if any still needs it. Called once per
## frame rather than building the whole roster in `open()`, because a character
## build is the expensive part and four of them in the frame the creator opens
## is exactly the stall the screen must not have. The roster fills in over the
## first few frames instead; every portrait is a backdrop until its turn.
##
## Returns the portrait it built, or null when the roster is complete.
func realize_next_portrait() -> ArchetypePortrait:
	var portrait := ArchetypePortrait.next_unrealized(_portraits)
	if portrait == null:
		return null
	portrait.realize()
	return portrait


func _update_prompts(device: int, blurb: Label, cancel: Button) -> void:
	# The compact leaf writes its own line there. This one would not fit it.
	if _leaf == null:
		var binding := InputDevice.binding_label("character_editor", device, true)
		blurb.text = "You can reshape your body later." if binding == "" \
			else "You can reshape your body later with %s." % binding
	if cancel != null:
		cancel.text = InputDevice.action_prompt("ui_cancel", device, "Cancel")


func _frame_preview(panel: Control) -> void:
	var window := get_viewport().get_visible_rect().size
	if window.y <= 0.0:
		return
	# Keep the normal perspective if the centre has room for half the
	# silhouette, including outstretched hands.
	if window.x * 0.5 - panel.size.x >= window.y * 0.2:
		_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		return
	# Centre the figure in the remaining space without moving the camera
	# into a cave wall. Keep the vertical field of view and shift the
	# projection by half the panel width, expressed on the near plane.
	var height := 2.0 * _camera.near * tan(deg_to_rad(_camera.fov) * 0.5)
	var offset := Vector2(-0.5 * panel.size.x * height / window.y, 0)
	_camera.set_frustum(height, offset, _camera.near, _camera.far)


func _build_portrait_rig() -> void:
	var eye := _player.global_position + Vector3(0, 1.25, 0)
	# The third-person camera sits behind the body looking the way it faces,
	# so "in front of the face" is one camera-forward step ahead of the body.
	var view := _player.get_viewport().get_camera_3d()
	var forward := -view.global_transform.basis.z if view != null else Vector3.FORWARD
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	# Parent the rig next to the player — current_scene is null under test
	# harnesses that instance main.tscn by hand.
	var stage := _player.get_parent()
	_camera = Camera3D.new()
	_camera.fov = 45.0
	stage.add_child(_camera)
	_camera.global_position = eye + forward * 3.4 + Vector3(0.5, 0.0, 0.0).rotated(Vector3.UP, atan2(forward.x, forward.z))
	_camera.look_at(eye, Vector3.UP)
	_camera.make_current()

	_light = DirectionalLight3D.new()
	_light.light_color = Color(1.0, 0.9, 0.78)
	_light.light_energy = 1.4
	stage.add_child(_light)
	_light.global_position = _camera.global_position + Vector3(0, 2, 0)
	_light.look_at(eye, Vector3.UP)


func _build_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "Creator"
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.custom_minimum_size = Vector2(360, 0)
	# The authored look, applied at the panel root so every control below it
	# inherits — this is the whole screen's styling, not per-control overrides
	# scattered through the builders (#270).
	var wardrobe_enabled := _stage != null
	panel.theme = UiTheme.creator_theme(wardrobe_enabled)
	add_child(panel)
	# The stage frames its own portrait and has no camera in the cave.
	if not wardrobe_enabled:
		get_viewport().size_changed.connect(_frame_preview.bind(panel))
		panel.resized.connect(_frame_preview.bind(panel))
		_frame_preview(panel)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var title := Label.new()
	title.text = "SHAPE YOUR WANDERER" if first_run else "RESHAPE YOUR WANDERER"
	title.add_theme_font_size_override("font_size", UiTheme.FONT_TITLE)
	title.add_theme_color_override("font_color", COL_EMBER)
	column.add_child(title)

	var blurb := Label.new()
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.add_theme_font_size_override("font_size", UiTheme.FONT_BODY)
	blurb.add_theme_color_override("font_color", COL_DIM)
	column.add_child(blurb)

	# Use the same switch for both halves of the preview.
	var first_control: Button = null
	if wardrobe_enabled:
		first_control = Button.new()
		first_control.name = "Wardrobe"
		first_control.text = "WARDROBE    ▸"
		first_control.add_theme_font_size_override("font_size", UiTheme.FONT_PROMPT)
		first_control.add_theme_color_override("font_color", COL_EMBER)
		first_control.pressed.connect(_open_wardrobe)
		column.add_child(first_control)

	# The archetypes are the PRIMARY surface: named choices with a line saying
	# what each one is, not a row of terse buttons above a parameter dump. The
	# art direction is explicit that thirty-plus programmer-named sliders as the
	# primary surface is a developer inspector (docs/art-direction/README.md,
	# "UI and UX"), so the numeric controls live behind ADVANCED below.
	# EVERYTHING below the blurb scrolls, and the Wake/Cancel row sits outside it.
	#
	# The roster used to be laid out directly in the column, above a scroll region
	# of its own. That was safe while it was four buttons; adding a portrait to
	# each row made it ~160 px taller and pushed the Wake button off the bottom of
	# the screen at 1600x900 — a first-run player could not start the game with
	# the mouse. Anything that grows the roster would do it again, so the fix is
	# structural rather than a size that happens to fit: the scroll region EXPANDS
	# to take whatever space is left, its content scrolls, and the buttons are
	# pinned below it at every window height.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(330, 0)
	# A gamepad navigates by moving focus, and a ScrollContainer does not follow
	# focus by default — so a controller reaching the OUTFIT/SKIN/ADVANCED rows
	# below the fold would send focus off the visible area with nothing scrolling
	# to meet it. follow_focus keeps the focused control in view (#293 review).
	scroll.follow_focus = true
	column.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 2)
	scroll.add_child(content)

	# Each archetype is a rendered portrait beside its name and blurb. A text
	# roster asks the player to imagine each option and lets them inspect only
	# the one body currently on screen; portraits make the four comparable at a
	# glance, which is the actual function of a character-choice surface (#293).
	var list_presets := [] if wardrobe_enabled else PRESETS
	for preset_name in list_presets:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		content.add_child(row)

		var portrait := ArchetypePortrait.new()
		row.add_child(portrait)
		portrait.setup(preset_name)
		_portraits.append(portrait)

		var text_column := VBoxContainer.new()
		text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_column.add_theme_constant_override("separation", 2)
		row.add_child(text_column)

		# The Button stays the focusable element and stays inside the container
		# layout, so the automatic focus neighbours a pad depends on are
		# unchanged by the portrait sitting next to it (controller_input_test).
		var choice := Button.new()
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.text = String(preset_name).to_upper()
		choice.add_theme_font_size_override("font_size", UiTheme.FONT_SECTION)
		choice.pressed.connect(_on_preset.bind(preset_name))
		text_column.add_child(choice)

		var blurb_text := String(PRESET_BLURBS.get(preset_name, ""))
		if blurb_text != "":
			var caption := Label.new()
			caption.text = blurb_text
			caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			caption.add_theme_color_override("font_color", COL_DIM)
			text_column.add_child(caption)

		if first_control == null:
			first_control = choice

	# Outfit and skin stay on the primary surface: they ARE named choices, which
	# is what the art direction asks the creator to lead with.
	var outfit := _add_section(content, "SAVED OUTFIT" if wardrobe_enabled else "OUTFIT", not wardrobe_enabled)
	# Only regions something can actually be put in. #251 declared the whole
	# specified wardrobe (#222) up front so the vocabulary is settled before the
	# garments arrive, which means most regions have no baked piece yet — and a
	# picker whose only entry is "none" is a row the player cannot use. Showing
	# all thirteen would have added nine dead rows to a screen already faulted
	# for reading as a debug panel (#227). Each region appears when a baked piece
	# is activated in the production writer vocabulary.
	var equipment_registry := CharacterFactory.equipment_registry()
	for slot: String in pickable_regions(equipment_registry):
		for layer: String in pickable_layers(equipment_registry, slot):
			_add_layer_outfit_picker(outfit, slot, layer)
	# Keep saved choices and focus ready. Do not build seven studios
	# for a closed fold. Reuse any pictures already taken in Wardrobe.
	if wardrobe_enabled:
		outfit.visibility_changed.connect(_show_outfit_icons, CONNECT_ONE_SHOT)
	var skin := _add_section(content, "SKIN", not wardrobe_enabled)
	_add_skin_picker(skin)

	# Everything numeric, folded away by default. Grouped rather than dumped, so
	# a player who does open it gets a structure instead of 35 identical rows.
	var advanced := _add_section(content, "ADVANCED — fine shaping", false)
	for group: Array in group_shape_names(_shape_names()):
		_add_heading(advanced, group[0])
		for shape_name: String in group[1]:
			_add_shape_slider(advanced, shape_name)
	_add_heading(advanced, "FRAME")
	for spec: Array in writable_bone_sliders():
		_add_bone_slider(advanced, spec)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	var apply := Button.new()
	apply.text = "Wake" if first_run else "Apply"
	apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_primary_button(apply, wardrobe_enabled)
	apply.pressed.connect(func() -> void: _close(true))
	buttons.add_child(apply)
	var cancel: Button
	if not first_run:
		cancel = Button.new()
		cancel.pressed.connect(func() -> void: _close(false))
		buttons.add_child(cancel)

	# The HUD already saw the input that opened this panel. Standalone
	# previews have no HUD, so let them track their own input.
	var device := get_node_or_null("../Hud/InputDevice") as InputDevice
	if device == null:
		device = InputDevice.new()
		add_child(device)
	device.device_changed.connect(_update_prompts.bind(blurb, cancel))
	_update_prompts(device.active(), blurb, cancel)

	# A pad has no pointer: without an initial focus owner the D-pad and
	# ui_accept have nothing to act on, so a first-run controller player could
	# never reach the mandatory Wake button. Focus the panel's first control —
	# the container layout gives every slider and button automatic focus
	# neighbours from there. (open() adds this node to the tree before calling
	# _build_panel, so the control is focusable here.)
	if wardrobe_enabled:
		_leaf = CreatorLeaf.new()
		_leaf.build(self, panel, scroll, content)
	first_control.grab_focus()


func _open_wardrobe() -> void:
	$Creator.hide()
	_stage.turns.hide()
	_wardrobe = WardrobeView.new()
	add_child(_wardrobe)
	_wardrobe.open(self)


func _back_to_body() -> void:
	_wardrobe.hide()
	_wardrobe.queue_free()
	_wardrobe = null
	_stage.portrait.whole(true)
	_stage.turns.show()
	$Creator.show()
	$Creator/Column/Wardrobe.grab_focus()


## Session looks cover saved clothing. Taking one off reveals that same
## garment, including its original layer order and save version.
func choose_garment(slot: String, layer: String, piece: String) -> void:
	if piece in WardrobeGear.PIECES:
		if _player.wardrobe.get(slot) == piece:
			_player.wardrobe.erase(slot)
		else:
			_player.wardrobe[slot] = piece
	else:
		var current := String(_worn_by_layer(slot).get(layer, ""))
		var uncovered := _uncover_layer(slot, layer)
		if current != piece:
			_set_recipe_equipment(slot, layer, piece)
		elif not uncovered:
			_set_recipe_equipment(slot, layer, "")
	_sync_sliders_from_recipe()
	_rebuild_preview()


func _rebuild_preview() -> void:
	_player.set_character(_recipe)
	if _stage != null:
		_stage.portrait.dress(_recipe, _player.wardrobe)
		_leaf.refresh()


func _uncover_layer(slot: String, layer: String) -> bool:
	var overlay := String(_player.wardrobe.get(slot, ""))
	if overlay != "" and WardrobeGear.PIECES[overlay]["layer"] == layer:
		return _player.wardrobe.erase(slot)
	return false


## Sorts shape names into the SHAPE_GROUPS sections, in declared order, keeping
## each section's shapes in the order the kit reports them. Pure and static so
## the grouping contract (every shape placed exactly once, unknown names kept)
## is testable without booting the game — see tests/creator_sections_test.gd.
##
## Returns an Array of [title, PackedStringArray] pairs; empty sections are
## dropped, so a kit that has no face shapes shows no FACE header.
static func group_shape_names(names: PackedStringArray) -> Array:
	# Plain Arrays, not PackedStringArrays: a PackedStringArray is a VALUE type,
	# so `buckets[title].append(...)` would mutate a copy and silently drop every
	# shape. Converted to packed form on the way out, where the copy is the point.
	var buckets := {}
	for spec: Array in SHAPE_GROUPS:
		buckets[spec[0]] = []
	buckets[SHAPE_GROUP_FALLBACK] = []

	for shape_name: String in names:
		var title := SHAPE_GROUP_FALLBACK
		for spec: Array in SHAPE_GROUPS:
			var matched := false
			for prefix: String in spec[1]:
				if shape_name.begins_with(prefix):
					matched = true
					break
			if matched:
				title = spec[0]
				break
		(buckets[title] as Array).append(shape_name)

	var out: Array = []
	var titles: Array = []
	for spec: Array in SHAPE_GROUPS:
		titles.append(spec[0])
	titles.append(SHAPE_GROUP_FALLBACK)
	for title: String in titles:
		var bucket: Array = buckets[title]
		if not bucket.is_empty():
			out.append([title, PackedStringArray(bucket)])
	return out


## The explicit production-origination boundary. Reader registries are wider
## during expand/bake, so the creator never derives this set from the live kit.
## Malformed configuration fails closed to no writable names; the dedicated
## contract test makes that state loud in CI.
static func writer_vocabulary() -> Dictionary:
	if not _writer_vocabulary.is_empty():
		return _writer_vocabulary
	var file := FileAccess.open(WRITER_VOCABULARY_PATH, FileAccess.READ)
	if file == null:
		push_error("CharacterCreator: writer vocabulary missing: %s" % WRITER_VOCABULARY_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is not Dictionary:
		push_error("CharacterCreator: writer vocabulary is not a JSON object")
		return {}
	var candidate := parsed as Dictionary
	var required := ["bone_keys", "equipment", "shapes", "skins"]
	if candidate.size() != required.size():
		push_error("CharacterCreator: writer vocabulary must contain exactly %s" % str(required))
		return {}
	for key: String in required:
		if key not in candidate:
			push_error("CharacterCreator: writer vocabulary is missing '%s'" % key)
			return {}
	if candidate["equipment"] is not Dictionary \
			or candidate["bone_keys"] is not Dictionary \
			or candidate["shapes"] is not Array \
			or candidate["skins"] is not Array:
		push_error("CharacterCreator: writer vocabulary has an invalid collection type")
		return {}
	for piece_name: Variant in (candidate["equipment"] as Dictionary):
		var slot: Variant = candidate["equipment"][piece_name]
		if piece_name is not String or (piece_name as String).is_empty() \
				or slot is not String or (slot as String).is_empty():
			push_error("CharacterCreator: writer equipment entries must be non-empty name -> slot strings")
			return {}
	var required_bone_fields := ["bone_girth", "bone_scale", "joint_push"]
	var bones := candidate["bone_keys"] as Dictionary
	if bones.size() != required_bone_fields.size():
		push_error("CharacterCreator: writer bone keys must contain exactly %s" % str(required_bone_fields))
		return {}
	for field: String in required_bone_fields:
		if field not in bones or bones[field] is not Array \
				or not _is_nonempty_string_array(bones[field]):
			push_error("CharacterCreator: writer bone field '%s' is missing or invalid" % field)
			return {}
	if not _is_nonempty_string_array(candidate["shapes"]) \
			or not _is_nonempty_string_array(candidate["skins"]):
		push_error("CharacterCreator: writer shapes and skins must be non-empty string arrays")
		return {}
	_writer_vocabulary = candidate
	return _writer_vocabulary


static func _is_nonempty_string_array(value: Variant) -> bool:
	if value is not Array or (value as Array).is_empty():
		return false
	var seen := {}
	for entry: Variant in value:
		if entry is not String or (entry as String).is_empty() or entry in seen:
			return false
		seen[entry] = true
	return true


## Only sliders whose persisted field/key pair is activated for production.
static func writable_bone_sliders() -> Array:
	var out: Array = []
	var bones: Dictionary = writer_vocabulary().get("bone_keys", {})
	for spec: Array in BONE_SLIDERS:
		if String(spec[2]) in (bones.get(String(spec[1]), []) as Array):
			out.append(spec)
	return out


## Reader-only skins may load and round-trip without entering a new save.
static func pickable_skins(registry: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var readers: Dictionary = registry.get("skins", {})
	for skin_name: Variant in writer_vocabulary().get("skins", []):
		var name := String(skin_name)
		if name in readers:
			out.append(name)
	out.sort()
	return out


## Reader-only blend shapes stay invisible until their contract release adds
## them to the explicit writer vocabulary with a capability advance.
static func pickable_shape_names(reader_names: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	var allowed: Array = writer_vocabulary().get("shapes", [])
	for shape_name: String in reader_names:
		if shape_name in allowed:
			out.append(shape_name)
	return out


## A named section the player can fold away, returning the container its rows
## go into. `open` is the section's default state — the numeric-shaping section
## opens CLOSED, because the art direction requires named choices as the primary
## surface with sliders demoted to an advanced section.
func _add_section(into: Container, text: String, open := true) -> Container:
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 2)
	body.visible = open

	var header := Button.new()
	header.toggle_mode = true
	header.button_pressed = open
	header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.text = ("▾  " if open else "▸  ") + text
	header.add_theme_font_size_override("font_size", UiTheme.FONT_SECTION)
	header.add_theme_color_override("font_color", COL_EMBER)
	header.add_theme_color_override("font_pressed_color", COL_EMBER)
	header.toggled.connect(func(is_open: bool) -> void:
		body.visible = is_open
		header.text = ("▾  " if is_open else "▸  ") + text)
	into.add_child(header)

	into.add_child(body)
	_sections.append(header)
	return body


## Opens every foldable section. The first-run capture evidence photographs the
## controls below the fold by scrolling to the bottom, and the advanced section
## is closed by default — so without this the evidence would silently stop
## depicting the shaping controls entirely (#231). Evidence follows the screen;
## the screen does not stay wrong to keep the evidence convenient.
func expand_all_sections() -> void:
	for header: Button in _sections:
		header.button_pressed = true


func _add_heading(into: Container, text: String) -> void:
	var heading := Label.new()
	heading.text = text
	heading.add_theme_font_size_override("font_size", UiTheme.FONT_SECTION)
	heading.add_theme_color_override("font_color", COL_EMBER)
	into.add_child(heading)


func _add_shape_slider(into: Container, shape_name: String) -> void:
	var slider := _labeled_slider(into, CreatorNames.label(shape_name), -0.5, 1.2)
	slider.value_changed.connect(func(v: float) -> void:
		if _syncing:
			return
		_set_recipe_shape(shape_name, v)
		# Through the factory, not the body mesh directly: equipped pieces
		# carry the same shape names and must follow the slider live.
		if _player._character_body != null:
			CharacterFactory.set_shape_weight(_player._character_body, shape_name, v)
		if _stage != null:
			_stage.portrait.shape(shape_name, v)
			_leaf.refresh())
	_shape_sliders[shape_name] = slider


## One OptionButton per recipe-addressable (region, layer) pair.
## "Nothing" plus every production-activated piece that fits there. A region may
## carry clothing with armour over it, so collapsing the pair to one picker
## hides the inner piece and makes a valid layered recipe impossible to edit
## (#253).
##
## Changing one picker rebuilds the body (equipping is composition, not a
## per-frame knob — same contract as the bone sliders) while preserving every
## other layer on the region.
func _add_layer_outfit_picker(into: Container, slot: String, layer: String) -> void:
	var layer_label := "armour" if layer == "armor" else layer
	var row := _new_labeled_row(into, "%s · %s" % [CreatorNames.label(slot), layer_label])
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CreatorNames.add_choice(picker, "", "Nothing")
	for piece_name: String in _pieces_in_slot(CharacterFactory.equipment_registry(), slot, layer):
		_add_garment_choice(picker, piece_name)
	picker.item_selected.connect(func(index: int) -> void:
		if _syncing:
			return
		_uncover_layer(slot, layer)
		var choice := CreatorNames.saved_name_at(picker, index)
		if choice != _worn_by_layer(slot).get(layer, ""):
			_set_recipe_equipment(slot, layer, choice)
		_sync_sliders_from_recipe()
		_rebuild_preview())
	row.add_child(picker)
	if not _outfit_pickers.has(slot):
		_outfit_pickers[slot] = {}
	_outfit_pickers[slot][layer] = picker


## Says on the row that a chosen garment is hidden by another one. Without it,
## choosing goggles under a helm looks like a menu that does nothing. Only the
## words on the button change; the saved name is the item's metadata.
func _say_what_is_hidden(slot: String, visible_pieces: PackedStringArray) -> void:
	var pickers: Dictionary = _outfit_pickers[slot]
	var overlay: Dictionary = WardrobeGear.PIECES.get(_player.wardrobe.get(slot, ""), {})
	for layer: String in pickers:
		var picker := pickers[layer] as OptionButton
		# Choosing the already saved piece (or Nothing) removes its cover.
		picker.allow_reselect = overlay.get("layer") == layer
		var piece_name := CreatorNames.saved_name_at(picker, picker.selected)
		var words := picker.get_item_text(picker.selected)
		if piece_name != "" and piece_name not in visible_pieces:
			words += ", hidden"
		picker.text = words


## Adds a garment to a menu with its picture beside its name.
func _add_garment_choice(picker: OptionButton, piece_name: String) -> void:
	CreatorNames.add_choice(picker, piece_name)
	var index := picker.item_count - 1
	if _stage == null:
		picker.set_item_icon(index, garment_picture(piece_name))
	picker.get_popup().set_item_icon_max_width(index, GARMENT_IN_MENU)
	picker.add_theme_constant_override("icon_max_width", GARMENT_ON_BUTTON)


func _show_outfit_icons() -> void:
	for choices: Dictionary in _outfit_pickers.values():
		for picker: OptionButton in choices.values():
			for index in range(1, picker.item_count):
				picker.set_item_icon(index, garment_picture(CreatorNames.saved_name_at(picker, index)))


## Both surfaces share a single photograph. The wardrobe requests only the
## pieces in the current group, still taken one per frame by the creator.
func garment_picture(piece_name: String, large := false) -> Texture2D:
	var picture: GarmentPicture
	for existing in _garment_pictures:
		if existing.piece_name == piece_name:
			picture = existing
			break
	if picture == null:
		picture = GarmentPicture.new()
		picture.setup(piece_name)
		add_child(picture)
		_garment_pictures.append(picture)
	# When the card outgrows its small menu icon, draw the same mesh
	# once more at double resolution. No second mesh or photograph.
	if large and picture.size == GarmentPicture.PIXELS:
		picture.size *= 2
		if picture.is_taken:
			picture.render_target_update_mode = SubViewport.UPDATE_ONCE
	return picture.get_texture()


## The regions the OUTFIT section offers a picker for: every declared region
## that something can actually be put in, in the kit's declared order.
##
## #251 declared the whole specified wardrobe (#222) up front so the vocabulary
## is settled before the garments arrive, which means most regions have no baked
## piece yet — and a picker whose only entry is "none" is a row the player
## cannot use. Showing all thirteen would have added nine dead rows to a screen
## already faulted for reading as a debug panel (#227).
##
## Pure and static, like `group_shape_names`, so the rule is checkable without
## standing up the UI — and a region appears when its first reader-backed piece
## is activated in the production writer vocabulary.
static func pickable_regions(registry: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for slot: Variant in registry.get("slots", []):
		var region := str(slot)
		if _pieces_in_slot(registry, region).is_empty():
			continue
		out.append(region)
	return out


## The recipe-addressable layers that have at least one production-activated
## piece in this region, in the kit's render order. Base pieces are kit-owned
## and therefore filtered by `_pieces_in_slot`; they never become removable
## creator controls.
static func pickable_layers(registry: Dictionary, slot: String) -> Array[String]:
	var out: Array[String] = []
	for layer: String in CharacterFactory.LAYERS:
		if not _pieces_in_slot(registry, slot, layer).is_empty():
			out.append(layer)
	return out


## Every production-activated piece that can be worn in this region, sorted so
## the picker's order — and the decision to show the picker at all — never
## depends on dictionary iteration order. Shared by both callers on purpose:
## the row is built from exactly the list that decided the row should exist.
static func _pieces_in_slot(registry: Dictionary, slot: String, layer := "") -> Array[String]:
	var out: Array[String] = []
	var pieces: Dictionary = registry.get("pieces", {})
	var allowed: Dictionary = writer_vocabulary().get("equipment", {})
	for piece_name: String in pieces:
		var piece := pieces[piece_name] as Dictionary
		var piece_layer := String(piece.get("layer", ""))
		if String(allowed.get(piece_name, "")) == slot \
				and String(piece.get("slot", "")) == slot and piece_layer != "base" \
				and (layer == "" or piece_layer == layer):
			out.append(piece_name)
	out.sort()
	return out


## Which skin the body wears — "clay" is the untextured kit body.
func _add_skin_picker(into: Container) -> void:
	var row := _new_labeled_row(into, CreatorNames.label("skin"))
	_skin_picker = OptionButton.new()
	_skin_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CreatorNames.add_choice(_skin_picker, "", "Bare clay")
	for skin_name: String in pickable_skins(CharacterFactory.skins_registry()):
		CreatorNames.add_choice(_skin_picker, skin_name)
	_skin_picker.item_selected.connect(func(index: int) -> void:
		if _syncing:
			return
		if index == 0:
			_recipe.erase("skin")
		else:
			_recipe["skin"] = CreatorNames.saved_name_at(_skin_picker, index)
		_restamp_version()
		_rebuild_preview())
	row.add_child(_skin_picker)


func _add_bone_slider(into: Container, spec: Array) -> void:
	var slider := _labeled_slider(into, spec[0], spec[3], spec[4])
	# Arrow keys and the D-pad change the value without ending a drag.
	# Keep the expensive body rebuild at mouse release when dragging.
	var apply_value := func(value: float) -> void:
		if not _syncing and not _dragging_frame:
			_set_recipe_bone(spec[1], spec[2], value)
			_rebuild_preview()
	slider.value_changed.connect(apply_value)
	slider.drag_started.connect(func() -> void: _dragging_frame = true)
	slider.drag_ended.connect(func(changed: bool) -> void:
		_dragging_frame = false
		if changed:
			apply_value.call(slider.value))
	_bone_sliders[spec[0]] = slider


func _labeled_slider(into: Container, text: String, minimum: float, maximum: float) -> HSlider:
	var row := _new_labeled_row(into, text)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = 0.01
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	return slider


## The production-activated subset of the live kit's shape list.
## equip_hide_* shapes are composition plumbing (skin tucked under a worn
## piece), never a slider; reader-only expansions stay hidden until contract.
func _shape_names() -> PackedStringArray:
	var reader_names := PackedStringArray()
	var mesh := _player.character_mesh()
	if mesh != null:
		for i in mesh.mesh.get_blend_shape_count():
			var shape_name := String(mesh.mesh.get_blend_shape_name(i))
			if not shape_name.begins_with(CharacterFactory.HIDE_SHAPE_PREFIX):
				reader_names.append(shape_name)
	return pickable_shape_names(reader_names)


func _set_recipe_shape(shape_name: String, value: float) -> void:
	if not _recipe.has("shapes"):
		_recipe["shapes"] = {}
	if is_zero_approx(value):
		_recipe["shapes"].erase(shape_name)
	else:
		_recipe["shapes"][shape_name] = value


func _set_recipe_bone(field: String, key: String, value: float) -> void:
	if not _recipe.has(field):
		_recipe[field] = {}
	if is_equal_approx(value, 1.0):
		_recipe[field].erase(key)
	else:
		_recipe[field][key] = value


## Equipment entered the recipe format at version 2 and skin at version 3, so
## a recipe only claims the newest version its fields need — older saves stay
## untouched at their own version.
## Puts a piece on one layer of a region, or takes it off. The focused UI test
## proves each edit leaves every untouched layer byte-identical.
func _set_recipe_equipment(slot: String, layer: String, piece_name: String) -> void:
	if not _recipe.has("equipment"):
		_recipe["equipment"] = {}

	# Preserve every untouched name in its original order. Persisted list order
	# is not render order (the kit owns that), but editing armour must not churn
	# the clothing value underneath it — player state changes only where the
	# player acted.
	var registry_pieces: Dictionary = CharacterFactory.equipment_registry().get("pieces", {})
	var current: Variant = (_recipe["equipment"] as Dictionary).get(slot, null)
	var names: Array = current if current is Array else ([] if current == null else [current])
	var updated: Array[String] = []
	var replaced := false
	for entry: Variant in names:
		var existing_name := String(entry)
		var existing_layer := String((registry_pieces.get(existing_name, {}) as Dictionary).get("layer", ""))
		if existing_layer == layer:
			if piece_name != "" and not replaced:
				updated.append(piece_name)
			replaced = true
		else:
			updated.append(existing_name)
	if not replaced and piece_name != "":
		# A newly occupied layer is inserted in kit order. Existing untouched
		# names stay byte-identical and keep their relative order.
		var target_rank := CharacterFactory.LAYERS.find(layer)
		var insert_at := updated.size()
		for i in updated.size():
			var existing_layer := String((registry_pieces.get(updated[i], {}) as Dictionary).get("layer", ""))
			if CharacterFactory.LAYERS.find(existing_layer) > target_rank:
				insert_at = i
				break
		updated.insert(insert_at, piece_name)

	if updated.is_empty():
		_recipe["equipment"].erase(slot)
	elif updated.size() == 1:
		_recipe["equipment"][slot] = updated[0]
	else:
		_recipe["equipment"][slot] = updated
	if _recipe["equipment"].is_empty():
		_recipe.erase("equipment")
	_restamp_version()


## What is currently worn on a region, as layer -> piece. Accepts both recipe
## forms: a bare piece name, or the list a region-with-layers uses.
func _worn_by_layer(slot: String) -> Dictionary:
	var out: Dictionary = {}
	var pieces: Dictionary = CharacterFactory.equipment_registry().get("pieces", {})
	var value: Variant = (_recipe.get("equipment", {}) as Dictionary).get(slot, null)
	if value == null:
		return out
	var names: Array = value if value is Array else [value]
	for entry: Variant in names:
		var piece_name := String(entry)
		if piece_name in pieces:
			out[String((pieces[piece_name] as Dictionary).get("layer", ""))] = piece_name
	return out


func _restamp_version() -> void:
	if int(_recipe.get("version", 0)) > CharacterFactory.RECIPE_WRITE_VERSION:
		return
	# The layered list form is version 4 and is checked FIRST: a recipe that
	# uses it must never be stamped 3, or the save would understate its own
	# shape and a version-3 client would read the list as one piece name and
	# refuse to load the character (#246).
	if _uses_layered_equipment():
		_recipe["version"] = CharacterFactory.LAYERED_EQUIPMENT_VERSION
	elif _recipe.has("skin"):
		_recipe["version"] = 3
	elif _recipe.has("equipment"):
		_recipe["version"] = 2
	else:
		_recipe["version"] = 1


## Does any region hold more than one piece? Saving must not downgrade the
## version out from under the layered list form.
func _uses_layered_equipment() -> bool:
	for slot: String in (_recipe.get("equipment", {}) as Dictionary):
		if _recipe["equipment"][slot] is Array:
			return true
	return false


func _on_preset(preset_name: String) -> void:
	var recipe = CharacterFactory.load_recipe(PRESET_DIR + preset_name + ".json")
	if recipe == null:
		return
	_recipe = recipe.duplicate(true)
	_recipe.erase("comment")
	_player.wardrobe.clear()
	_rebuild_preview()
	_sync_sliders_from_recipe()


func _sync_sliders_from_recipe() -> void:
	_syncing = true
	var shapes: Dictionary = _recipe.get("shapes", {})
	for shape_name: String in _shape_sliders:
		(_shape_sliders[shape_name] as HSlider).value = shapes.get(shape_name, 0.0)
	for spec: Array in writable_bone_sliders():
		(_bone_sliders[spec[0]] as HSlider).value = _recipe.get(spec[1], {}).get(spec[2], 1.0)
	var visible_pieces := WardrobeGear.visible_pieces(_recipe.get("equipment", {}), _player.wardrobe)
	for slot: String in _outfit_pickers:
		var worn := _worn_by_layer(slot)
		var pickers: Dictionary = _outfit_pickers[slot]
		for layer: String in pickers:
			CreatorNames.select_saved_name(pickers[layer], String(worn.get(layer, "")))
		_say_what_is_hidden(slot, visible_pieces)
	if _skin_picker != null:
		CreatorNames.select_saved_name(_skin_picker, String(_recipe.get("skin", "")))
	_syncing = false
	if _leaf != null:
		_leaf.refresh()


## Why `candidate` cannot be emitted by this production writer, or "" when it
## can. Vocabulary already present in `initial` is preservation, not
## origination: an expansion reader must be able to round-trip a future name
## before that name is activated for new saves.
static func writer_vocabulary_problem(initial: Dictionary, candidate: Dictionary) -> String:
	var vocabulary := writer_vocabulary()
	if vocabulary.is_empty():
		return "the production writer vocabulary is unavailable"

	var reader_only_problem := CharacterFactory.reader_only_write_problem(candidate, initial)
	if reader_only_problem != "":
		return reader_only_problem

	var initial_shapes: Dictionary = initial.get("shapes", {}) \
		if initial.get("shapes", {}) is Dictionary else {}
	var candidate_shapes: Dictionary = candidate.get("shapes", {}) \
		if candidate.get("shapes", {}) is Dictionary else {}
	var allowed_shapes: Array = vocabulary.get("shapes", [])
	for shape_name: String in candidate_shapes:
		if shape_name not in initial_shapes and shape_name not in allowed_shapes:
			return "shape '%s' is reader-only and cannot be newly originated" % shape_name

	var allowed_bones: Dictionary = vocabulary.get("bone_keys", {})
	for field: String in ["bone_girth", "bone_scale", "joint_push"]:
		var initial_values: Dictionary = initial.get(field, {}) \
			if initial.get(field, {}) is Dictionary else {}
		var candidate_values: Dictionary = candidate.get(field, {}) \
			if candidate.get(field, {}) is Dictionary else {}
		var allowed_keys: Array = allowed_bones.get(field, [])
		for key: String in candidate_values:
			if key not in initial_values and key not in allowed_keys:
				return "bone key '%s.%s' is reader-only and cannot be newly originated" % [field, key]

	var allowed_equipment: Dictionary = vocabulary.get("equipment", {})
	var candidate_equipment: Dictionary = candidate.get("equipment", {}) \
		if candidate.get("equipment", {}) is Dictionary else {}
	for slot: String in candidate_equipment:
		var value: Variant = candidate_equipment[slot]
		var names: Array = value if value is Array else [value]
		for entry: Variant in names:
			var piece_name := String(entry)
			if _recipe_has_equipment_pair(initial, slot, piece_name):
				continue
			if String(allowed_equipment.get(piece_name, "")) != slot:
				return "equipment pair '%s -> %s' is reader-only and cannot be newly originated" \
					% [slot, piece_name]

	var skin_name := String(candidate.get("skin", ""))
	var initial_skin := String(initial.get("skin", ""))
	if skin_name != "" and skin_name != initial_skin \
			and skin_name not in (vocabulary.get("skins", []) as Array):
		return "skin '%s' is reader-only and cannot be newly originated" % skin_name
	return ""


static func _recipe_has_equipment_pair(recipe: Dictionary, slot: String, piece_name: String) -> bool:
	var equipment: Variant = recipe.get("equipment", {})
	if equipment is not Dictionary or slot not in (equipment as Dictionary):
		return false
	var value: Variant = equipment[slot]
	var names: Array = value if value is Array else [value]
	return piece_name in names


func _close(apply_changes: bool) -> void:
	if apply_changes:
		var problem := writer_vocabulary_problem(_initial_recipe, _recipe)
		if problem != "":
			push_error("CharacterCreator: refusing to apply recipe — %s" % problem)
			return
		applied.emit(_recipe)
	elif not first_run:
		# Rebuild the body the recipe on disk describes.
		_player.wardrobe = _initial_wardrobe
		var saved = CharacterStore.load_saved()
		_player.set_character(saved if saved is Dictionary else _initial_recipe)
	_player.control_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _camera != null:
		_camera.queue_free()
	if _light != null:
		_light.queue_free()
	closed.emit()
	queue_free()


## Common row shell; controls retain their own values and mutation callbacks.
func _new_labeled_row(into: Container, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	into.add_child(row)
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(130, 0)
	row.add_child(label)
	return row
