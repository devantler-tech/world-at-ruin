class_name UiTheme
extends RefCounted
## The game's authored UI look, built in code like every other surface in this
## client ("as code" — see AGENTS.md). Before this existed every control in the
## character creator rendered in Godot's stock grey, which is what made the
## first screen of the game read as a debug panel (#270).
##
## The palette is the world's own: ash for surfaces, ember for anything the
## player is meant to act on, bone for text. Nothing here is decoration for its
## own sake — the styling exists so a control's STATE is legible at a glance
## (what has focus, what is being dragged, what is disabled), which stock grey
## does not convey.

## Ash — the dark rock the panels are cut from, darkest first.
const ASH_DEEP := Color(0.055, 0.05, 0.045)
const ASH := Color(0.09, 0.08, 0.072)
const ASH_RAISED := Color(0.135, 0.12, 0.107)

## Ember — heat. Reserved for what the player acts on and what has focus.
const EMBER := Color(1.0, 0.62, 0.25)
const EMBER_DIM := Color(0.55, 0.35, 0.18)

## Bone — text and inert marks.
const BONE := Color(0.88, 0.84, 0.76)
const BONE_DIM := Color(0.88, 0.84, 0.76, 0.55)

const FONT_BODY := 12
const FONT_SECTION := 13
const FONT_TITLE := 18
## The HUD's two raised sizes. Larger than body text because both speak over the
## 3D view rather than inside a panel: a toast is the only channel some messages
## have, and the interaction prompt has to be readable without breaking the
## player's attention away from what they are reaching for.
const FONT_TOAST := 16
const FONT_PROMPT := 15
## The name of a land, shown large for a moment when the player first reaches it.
const FONT_LAND := 38

## The surface every panel is cut from. Shared so the HUD's dev log and the
## creator's panels stay one material rather than two that drift.
const PANEL_BG := Color(0.07, 0.06, 0.055, 0.93)

## Warm brass picks a part. Verdigris marks something actually worn. Rose
## oxide identifies a layer underneath. Pair both with words on the card.
const WORN := Color("a3efda")
const HIDDEN := Color("ffbca8")
const MUTED := Color("d5c7b2")
const PARCHMENT := Color("faeacf")
const PLATE := preload("res://scripts/forged_plate.gd")
const INSCRIPTION := preload("res://scripts/inscription.gd")
static var _capitals: Dictionary[int, Font] = {}


## The creator's theme. Built fresh per call: a Theme is a Resource, and a
## shared mutable one would let any screen's later override leak into every
## other screen that had already applied it.
static func creator_theme(forged := false) -> Theme:
	var theme := Theme.new()
	theme.default_font_size = FONT_BODY

	_style_popup(theme)
	size_sliders(theme)
	_style_labels(theme)
	_style_scrollbar(theme)
	if forged:
		_style_forged(theme)
	else:
		_style_panel(theme)
		_style_buttons(theme)
	return theme


static func _flat(bg: Color, border: Color, width: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(radius)
	return box


static func _style_panel(theme: Theme) -> void:
	theme.set_stylebox("panel", "PanelContainer", panel_box(14))


## A panel surface with the given inner padding. Public because the HUD's dev
## log is a PanelContainer built outside any Theme — it is one node, so giving
## it a whole Theme resource would cost more than it explains — and it must
## still be cut from the same stone as the creator's panels.
static func panel_box(content_margin: int) -> StyleBoxFlat:
	var panel := _flat(PANEL_BG, EMBER_DIM, 1, 0)
	panel.set_content_margin_all(content_margin)
	return panel


## Buttons and dropdowns read as cut stone that warms when the player reaches
## for them. Focus gets its OWN ember border rather than sharing hover's, so a
## pad player can always see where they are — the creator is reachable with no
## pointer at all, and stock grey gave that state no mark whatsoever.
static func _style_buttons(theme: Theme) -> void:
	for control in ["Button", "OptionButton"]:
		theme.set_stylebox("normal", control, _button_box(ASH_RAISED, EMBER_DIM, 1))
		theme.set_stylebox("hover", control, _button_box(ASH_RAISED.lightened(0.12), EMBER, 1))
		theme.set_stylebox("pressed", control, _button_box(ASH, EMBER, 1))
		theme.set_stylebox("focus", control, _button_box(Color(0, 0, 0, 0), EMBER, 2))
		theme.set_stylebox("disabled", control, _button_box(ASH_DEEP, Color(0.3, 0.28, 0.25), 1))
		theme.set_color("font_color", control, BONE)
		theme.set_color("font_hover_color", control, Color(1.0, 0.95, 0.86))
		theme.set_color("font_pressed_color", control, EMBER)
		theme.set_color("font_disabled_color", control, BONE_DIM)
		theme.set_font_size("font_size", control, FONT_BODY)


## The one action a screen exists for. Filled with ember, so the button that
## starts the game is the first thing the eye finds and not the last.
static func style_primary_button(button: Button, forged := false) -> void:
	if forged:
		_style_forged_primary(button)
		return
	var states := {
		"normal": _button_box(EMBER, EMBER, 1),
		"hover": _button_box(EMBER.lightened(0.2), EMBER.lightened(0.2), 1),
		"pressed": _button_box(EMBER_DIM, EMBER, 1),
		"focus": _button_box(Color(0, 0, 0, 0), BONE, 2),
	}
	for state: String in states:
		var box: StyleBoxFlat = states[state]
		box.content_margin_top = 9
		box.content_margin_bottom = 9
		button.add_theme_stylebox_override(state, box)
	for colour in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(colour, ASH_DEEP)
	button.add_theme_color_override("font_pressed_color", BONE)
	button.add_theme_font_size_override("font_size", FONT_PROMPT)


static func _button_box(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var box := _flat(bg, border, width, 2)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box


## An OptionButton opens a SEPARATE PopupMenu, which does not inherit the
## button styling above — so without this the authored surface snapped back to
## stock engine grey the moment a player opened the outfit or skin dropdown,
## which is a primary first-run interaction.
static func _style_popup(theme: Theme) -> void:
	var panel := _flat(ASH, EMBER_DIM, 1, 2)
	panel.set_content_margin_all(4)
	theme.set_stylebox("panel", "PopupMenu", panel)
	theme.set_stylebox("hover", "PopupMenu", _flat(ASH_RAISED.lightened(0.12), Color(0, 0, 0, 0), 0, 2))

	var separator := _flat(EMBER_DIM, Color(0, 0, 0, 0), 0, 0)
	separator.content_margin_top = 1
	separator.content_margin_bottom = 1
	theme.set_stylebox("separator", "PopupMenu", separator)

	theme.set_color("font_color", "PopupMenu", BONE)
	theme.set_color("font_hover_color", "PopupMenu", Color(1.0, 0.95, 0.86))
	theme.set_color("font_disabled_color", "PopupMenu", BONE_DIM)
	theme.set_color("font_separator_color", "PopupMenu", EMBER)
	theme.set_font_size("font_size", "PopupMenu", FONT_BODY)


## A slider's track is a groove cut into the panel; the filled part glows ember
## so the player can read every value in the column at a glance instead of
## hunting for grabber positions against identical grey bars.
static func size_sliders(theme: Theme, units := 1.0) -> void:
	var track := _flat(ASH_DEEP, Color(0, 0, 0, 0), 0, 2)
	track.content_margin_top = roundf(3 * units)
	track.content_margin_bottom = track.content_margin_top
	theme.set_stylebox("slider", "HSlider", track)

	var filled := _flat(EMBER_DIM, Color(0, 0, 0, 0), 0, 2)
	filled.content_margin_top = track.content_margin_top
	filled.content_margin_bottom = track.content_margin_top
	theme.set_stylebox("grabber_area", "HSlider", filled)
	theme.set_stylebox("grabber_area_highlight", "HSlider", _flat(EMBER, Color(0, 0, 0, 0), 0, 2))

	var pixels := roundi(12 * units)
	theme.set_icon("grabber", "HSlider", _grabber_icon(EMBER, pixels))
	theme.set_icon("grabber_highlight", "HSlider", _grabber_icon(Color(1.0, 0.82, 0.55), pixels))
	theme.set_icon("grabber_disabled", "HSlider", _grabber_icon(Color(0.4, 0.37, 0.33), pixels))


## The grabber is drawn rather than shipped as a PNG so the whole look stays in
## code with the rest of the client, and so it can never drift from the palette
## constants above.
static func _grabber_icon(color: Color, size: int) -> ImageTexture:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var centre := (size - 1) * 0.5
	for y in size:
		for x in size:
			var distance := Vector2(x - centre, y - centre).length()
			if distance <= centre - 1.5:
				image.set_pixel(x, y, color)
			elif distance <= centre - 0.5:
				# One soft edge ring — a hard-edged circle at this size reads as
				# a square once the panel scales.
				image.set_pixel(x, y, Color(color.r, color.g, color.b, 0.45))
	return ImageTexture.create_from_image(image)


static func _style_labels(theme: Theme) -> void:
	theme.set_color("font_color", "Label", BONE)
	theme.set_font_size("font_size", "Label", FONT_BODY)


## The stock scrollbar is a bright grey slab that competes with the controls it
## scrolls. This one recedes into the panel until it is grabbed.
static func _style_scrollbar(theme: Theme) -> void:
	theme.set_stylebox("scroll", "VScrollBar", _flat(ASH_DEEP, Color(0, 0, 0, 0), 0, 3))
	theme.set_stylebox("grabber", "VScrollBar", _flat(ASH_RAISED, Color(0, 0, 0, 0), 0, 3))
	theme.set_stylebox("grabber_highlight", "VScrollBar", _flat(EMBER_DIM, Color(0, 0, 0, 0), 0, 3))
	theme.set_stylebox("grabber_pressed", "VScrollBar", _flat(EMBER, Color(0, 0, 0, 0), 0, 3))


## Three baked sizes keep the narrow cuts legible across window sizes.
## Reuse the same page across both screens and bound the cache on resize.
static func title_font(pixels: int) -> Font:
	var scale := clampi(roundi(pixels / 36.0), 1, 3)
	if not _capitals.has(scale):
		var face := FontVariation.new()
		face.base_font = INSCRIPTION.make(scale)
		face.spacing_glyph = 2 * scale
		_capitals[scale] = face
	return _capitals[scale]


static func heading_font(tracking := 1) -> Font:
	var face := FontVariation.new()
	face.base_font = ThemeDB.fallback_font
	face.variation_embolden = 0.34
	face.spacing_glyph = tracking
	return face


static func forged_panel(margin: int) -> StyleBoxTexture:
	var box := PLATE.box(&"panel")
	box.set_content_margin_all(margin)
	return box


static func style_choice(button: Button, mode: StringName) -> void:
	button.add_theme_stylebox_override("normal", PLATE.box(mode))
	button.add_theme_stylebox_override("hover", _lit(mode))


## Reserve the same space for a stamped sign in every state, independently
## of the font's advance or the number of characters in the region name.
static func style_region(button: Button, active: bool, inset: int) -> void:
	var normal: StyleBox = PLATE.box(&"chosen") if active else StyleBoxEmpty.new()
	var faces := {
		"normal": normal, "hover": _lit(&"chosen" if active else &"plain"),
		"pressed": PLATE.box(&"chosen"),
	}
	for state: String in faces:
		var box: StyleBox = faces[state]
		box.content_margin_left = inset
		button.add_theme_stylebox_override(state, box)
	button.add_theme_color_override("font_color", EMBER if active else BONE)


static func _lit(mode: StringName) -> StyleBoxTexture:
	var box := PLATE.box(mode)
	box.modulate_color = Color(1.23, 1.18, 1.09)
	return box


static func _style_forged_primary(button: Button) -> void:
	for state in ["normal", "hover", "pressed"]:
		var box := PLATE.box(&"primary", 9)
		if state == "hover":
			box.modulate_color = Color(1.14, 1.18, 1.21)
		elif state == "pressed":
			box.modulate_color = Color(0.9, 0.9, 0.9)
		button.add_theme_stylebox_override(state, box)
	for colour in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(colour, ASH_DEEP)
	button.add_theme_font_override("font", heading_font())
	button.add_theme_font_size_override("font_size", FONT_PROMPT)


static func _style_forged(theme: Theme) -> void:
	theme.set_stylebox("focus", "HSlider", PLATE.box(&"focus"))
	theme.set_stylebox("panel", "PanelContainer", forged_panel(14))
	theme.set_stylebox("panel", "PopupMenu", forged_panel(9))
	theme.set_stylebox("hover", "PopupMenu", PLATE.box(&"chosen"))
	theme.set_color("font_color", "Label", PARCHMENT)
	theme.set_color("font_shadow_color", "Label", Color("080502d0"))
	theme.set_constant("shadow_offset_x", "Label", 0)
	theme.set_constant("shadow_offset_y", "Label", 1)
	for control in ["Button", "OptionButton"]:
		theme.set_stylebox("normal", control, PLATE.box(&"plain"))
		theme.set_stylebox("hover", control, _lit(&"plain"))
		theme.set_stylebox("pressed", control, PLATE.box(&"chosen"))
		theme.set_stylebox("focus", control, PLATE.box(&"focus"))
		theme.set_stylebox("disabled", control, PLATE.box(&"disabled"))
		theme.set_color("font_color", control, PARCHMENT)
		theme.set_color("font_hover_color", control, Color.WHITE)
		theme.set_color("font_pressed_color", control, Color("ffd889"))
		theme.set_color("font_focus_color", control, PARCHMENT)
		theme.set_color("font_disabled_color", control, Color("bab2a6"))
		theme.set_font("font", control, heading_font(0))
		theme.set_font_size("font_size", control, FONT_BODY)
