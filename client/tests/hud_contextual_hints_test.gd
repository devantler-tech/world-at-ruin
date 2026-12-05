extends Node
## Regression test for contextual control hints (issue #271, Part of #227).
##
## The product problem: the HUD listed the whole control set along the bottom of
## every frame forever, so a wall of text sat over the world whether or not the
## player still needed it.
##
##  1. The bar reveals, then fades to nothing after its dwell. The label
##     keeps its TEXT while faded, so the #194 device-exclusivity guard in
##     `input_device_prompts_test` still reads a real line.
##  2. A device change re-reveals it, with the new device's bindings. This
##     is #194 preserved through the fade: picking up a pad is exactly when the
##     bindings changed under the player and are worth showing again.
##  3. A permanent affordance names the key that brings
##     the full set back, and its label is DERIVED from `InputMap` rather than
##     written out, so a rebinding moves it and the two cannot drift.
##  4. That key, pressed through the real input dispatch, pins the bar
##     against the fade and unpins it again.
##  5. Every HUD colour and font size comes from `UiTheme` (#270), not
##     from engine defaults or a second copy of the palette.
##
## Safe headless: no main.tscn boot and no save IO — the HUD is instantiated
## directly. The test advances the HUD's actual tween without waiting for
## six seconds to elapse.
##
## Run: godot --headless --path client res://tests/hud_contextual_hints_test.tscn

# The protected runner uses this test from main with the proposed HUD. Cover
# the opt-in preview and the approved default while that change crosses main.
const HUD_SCRIPT := preload("res://scripts/hud.gd")
const PREVIEW_ENV := "WAR_CONTEXTUAL_HINTS"
const DWELL_ENV := "WAR_HINT_DWELL_SECONDS"
const SETTLE_SECONDS := 7.0

## Independent literals. Reading `InputDevice`'s own tables here would let the
## test and the code share one wrong value.
const KEYBOARD_TOGGLE := "H"
const PAD_TOGGLE := "RB"

## The shipped viewport (project.godot's `window/size/viewport_*`), restated
## here so a placement assertion is measured against the size the player runs
## rather than whatever window the harness happened to open.
const WINDOW_WIDTH := 1600
const WINDOW_HEIGHT := 900

var _failed := false
var _has_preview := false


func _ready() -> void:
	Player.ensure_input_actions()
	# Headless boots a 64x64 dummy window, which is SMALLER than the hint labels'
	# own minimum size — every Control's rect is then clamped up to its content
	# and the placement assertions below would fail on correct code while
	# telling us nothing. Ask for the shipped viewport so the layout under test
	# is the layout the player gets.
	get_tree().root.size = Vector2i(WINDOW_WIDTH, WINDOW_HEIGHT)
	await get_tree().process_frame
	if get_tree().root.size.x != WINDOW_WIDTH:
		print("TEST FAIL — could not size the test window to %dx%d (got %s); "
			% [WINDOW_WIDTH, WINDOW_HEIGHT, get_tree().root.size]
			+ "the placement assertions would be measuring the dummy window")
		get_tree().quit(1)
		return

	var hud_script: Script = HUD_SCRIPT
	var constants := hud_script.get_script_constant_map()
	_has_preview = constants.has("CONTEXTUAL_HINTS_ENV")
	_check(_has_preview == constants.has("HINT_DWELL_ENV"),
		"the two preview settings are retired together")
	if _failed:
		return
	if _has_preview:
		_check(constants.get("CONTEXTUAL_HINTS_ENV") == PREVIEW_ENV,
			"the preview setting matches the name published to players")
		_check(constants.get("HINT_DWELL_ENV") == DWELL_ENV,
			"the dwell setting matches its published name")
		if _failed:
			return
		await _test_legacy_preview()
		if _failed:
			return
		await _test_styling_comes_from_the_theme(false)
		if _failed:
			return

	await _test_reveals_then_fades()
	if _failed:
		return
	await _test_device_change_rereveals()
	if _failed:
		return
	await _test_affordance_is_derived()
	if _failed:
		return
	await _test_toggle_pins_against_the_fade()
	if _failed:
		return
	await _test_styling_comes_from_the_theme()
	if _failed:
		return

	print("TEST PASS — control hints fade after their dwell, "
		+ "a device change and the derived toggle key both bring it back, "
		+ "and every HUD colour and size comes from UiTheme")
	get_tree().quit(0)


func _test_legacy_preview() -> void:
	var hud := await _build_hud(false)
	_check(hud.hints_visible(), "the legacy default shows the full control set")
	_check(hud.hint_text() == InputDevice.hint_line(InputDevice.KEYBOARD),
		"the legacy default carries the full keyboard control set")
	_check(hud.get("_hint_affordance") == null, "the legacy default has no toggle label")
	_advance_hint_tween(hud, SETTLE_SECONDS)
	_check(hud.hints_visible(), "the legacy default stays visible after the dwell")
	await _press_key(KEY_H)
	await _press_key(KEY_H)
	_check(hud.hints_visible(), "two toggles leave the legacy default visible")
	await _drop_hud(hud)
	if _failed:
		return

	var short_dwell := await _build_hud(true, "0.12")
	_advance_hint_tween(short_dwell, 1.0)
	_check(not short_dwell.hints_visible(), "the legacy preview honors its dwell override")
	await _drop_hud(short_dwell)


# --- 1. reveal, then give the frame back ------------------------------------

func _test_reveals_then_fades() -> void:
	var hud := await _build_hud()

	_check(hud.hints_visible(), "the hint bar reveals at boot")
	_advance_hint_tween(hud, 5.0)
	_check(is_equal_approx(_hints_alpha(hud), 1.0), "the hint bar stays opaque during its dwell")
	if _failed:
		await _drop_hud(hud)
		return

	_advance_hint_tween(hud, 2.0)
	_check(not hud.hints_visible(),
		"the hint bar faded out after its dwell (alpha %.2f)" % _hints_alpha(hud))
	# The #194 guard reads hint_text() on a live HUD. Blanking the TEXT to hide
	# the bar would leave that guard asserting on an empty string, which passes
	# every "contains no pad token" check vacuously.
	_check(hud.hint_text() == InputDevice.hint_line(InputDevice.KEYBOARD),
		"a faded bar keeps its text, so the device-exclusivity guard still has a real line")
	await _drop_hud(hud)


# --- 2. #194 preserved: the bindings changed, so show them ------------------

func _test_device_change_rereveals() -> void:
	var hud := await _build_hud()
	_advance_hint_tween(hud, SETTLE_SECONDS)
	_check(not hud.hints_visible(), "the bar faded before the device change")
	if _failed:
		await _drop_hud(hud)
		return

	await _press_pad(JOY_BUTTON_X)

	_check(hud.hints_visible(), "picking up a pad brings the hint bar back")
	_check(hud.hint_text() == InputDevice.hint_line(InputDevice.PAD),
		"the re-revealed bar shows the PAD bindings, not the keyboard's")
	_check(not hud.hint_text().contains("E interact"),
		"the re-revealed bar dropped the keyboard bindings (#194)")
	if _failed:
		await _drop_hud(hud)
		return

	# And it is a reveal, not a permanent unhide: it fades again.
	_advance_hint_tween(hud, SETTLE_SECONDS)
	_check(not hud.hints_visible(), "the re-revealed bar fades again on its own")
	await _drop_hud(hud)


# --- 3. discoverability, derived not written out ----------------------------

func _test_affordance_is_derived() -> void:
	var hud := await _build_hud()
	var affordance := hud.get("_hint_affordance") as Label

	_check(affordance != null, "the HUD builds a permanent affordance")
	if _failed:
		await _drop_hud(hud)
		return
	_check(affordance.visible and affordance.modulate.a > 0.01,
		"the affordance is on screen, so the control set is never unreachable")
	# PLACEMENT, not just presence. `visible`, `modulate` and `text` all read
	# correct on a label whose rect overhangs the window — and because this one
	# is right-aligned, the text then draws past the edge and the player sees
	# nothing at all. Measured on the first cut of this change: rect 1690px wide
	# in a 1600px viewport, every assertion above green, and the corner empty in
	# the captured frame. Geometry is the only assertion that catches it.
	var view := hud.get_viewport().get_visible_rect()
	var rect := affordance.get_global_rect()
	_check(view.encloses(rect),
		"the affordance's rect stays inside the window (rect %s, window %s)" % [rect, view])
	_check(affordance.text.contains(KEYBOARD_TOGGLE),
		"the affordance names the keyboard key that opens the set (was '%s')" % affordance.text)
	# Derivation, not duplication: the text must be built from the live map.
	_check(affordance.text.contains(InputDevice.binding_label("toggle_hints",
			InputDevice.KEYBOARD, true)),
		"the affordance label is read out of InputMap, so a rebinding moves it")
	if _failed:
		await _drop_hud(hud)
		return

	await _press_pad(JOY_BUTTON_X)
	_check(affordance.text.contains(PAD_TOGGLE),
		"the affordance follows the active device to the pad (was '%s')" % affordance.text)
	_check(not affordance.text.contains(KEYBOARD_TOGGLE),
		"the pad affordance drops the keyboard key (#194 applies here too)")
	await _drop_hud(hud)


# --- 4. the player can pin it -----------------------------------------------

## Driven through `Input.parse_input_event`, so this exercises the real
## dispatch into `_unhandled_input`. Calling the handler directly would pass
## even if the action were never registered or never reached the HUD.
func _test_toggle_pins_against_the_fade() -> void:
	var hud := await _build_hud()
	# Press while the fade is still scheduled, so this catches a toggle that
	# makes the bar visible without cancelling its pending fade.
	await _press_key(KEY_H)
	_advance_hint_tween(hud, SETTLE_SECONDS)
	_check(hud.hints_visible(),
		"a pinned bar survives its dwell — the player asked for it to stay (alpha %.2f)"
			% _hints_alpha(hud))
	if _failed:
		await _drop_hud(hud)
		return

	await _press_key(KEY_H)
	_check(not hud.hints_visible(), "pressing it again hides the control set")
	await _press_key(KEY_H)
	_check(hud.hints_visible(), "the toggle key brings the full set back")
	await _drop_hud(hud)


# --- 5. the look comes from the authored theme ------------------------------

## #270 authored the palette; #271's other half is the HUD actually using it.
## Asserted on the built labels rather than by reading the source, so a second
## hard-coded copy of the same colours would still fail once either drifts.
func _test_styling_comes_from_the_theme(preview_enabled := true) -> void:
	var hud := await _build_hud(preview_enabled)

	var hints := hud.get("_hints") as Label
	_check(hints.get_theme_color("font_color") == UiTheme.BONE_DIM,
		"the hint bar takes its colour from UiTheme.BONE_DIM")
	_check(hints.get_theme_font_size("font_size") == UiTheme.FONT_BODY,
		"the hint bar takes its size from UiTheme.FONT_BODY")

	var toast := hud.get("_toast") as Label
	_check(toast.get_theme_color("font_color") == UiTheme.EMBER,
		"the toast takes its colour from UiTheme.EMBER")
	_check(toast.get_theme_font_size("font_size") == UiTheme.FONT_TOAST,
		"the toast takes its size from UiTheme.FONT_TOAST")

	var prompt := hud.get("_prompt") as Label
	_check(prompt.get_theme_color("font_color") == UiTheme.EMBER,
		"the interaction prompt takes its colour from UiTheme.EMBER")
	_check(prompt.get_theme_font_size("font_size") == UiTheme.FONT_PROMPT,
		"the interaction prompt takes its size from UiTheme.FONT_PROMPT")

	await _drop_hud(hud)


# --- helpers ----------------------------------------------------------------

func _build_hud(preview_enabled := true, dwell := "") -> Hud:
	if _has_preview:
		OS.set_environment(PREVIEW_ENV, "1" if preview_enabled else "")
		OS.set_environment(DWELL_ENV, dwell)
	else:
		# Stale launch settings must leave the approved default and dwell intact.
		OS.set_environment(PREVIEW_ENV, "0")
		OS.set_environment(DWELL_ENV, "0")
	var hud := Hud.new()
	add_child(hud)
	await get_tree().process_frame
	return hud


func _drop_hud(hud: Hud) -> void:
	hud.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _hints_alpha(hud: Hud) -> float:
	var hints := hud.get("_hints") as Label
	return 0.0 if hints == null else hints.modulate.a


func _advance_hint_tween(hud: Hud, seconds: float) -> void:
	var tween := hud.get("_hints_tween") as Tween
	if tween != null and tween.is_valid():
		tween.custom_step(seconds)


func _press_pad(button: int) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame


func _press_key(key: Key) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = key
	down.pressed = true
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await get_tree().process_frame
	var up := InputEventKey.new()
	up.physical_keycode = key
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await get_tree().process_frame


func _check(condition: bool, what: String) -> void:
	if _failed:
		return
	if not condition:
		_failed = true
		print("TEST FAIL — %s" % what)
		get_tree().quit(1)
