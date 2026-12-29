extends Node
## A new player needs the walking controls when Wake gives them the body.

var _boot: IsolatedBoot


func _ready() -> void:
	_boot = IsolatedBoot.new("user://creator_hud_probe.json")
	var game := _boot.boot()
	if game == null:
		_fail("could not isolate the first run")
		return
	add_child(game)
	await get_tree().process_frame
	await get_tree().process_frame
	var hud := game.get_node("Hud") as Hud
	if game.get("_creator") == null or hud._hints.is_visible_in_tree() or hud._hint_affordance.is_visible_in_tree():
		_fail("gameplay controls are showing through the creator")
		return
	# Spend the full hint interval in the menu without sleeping in the test.
	hud._hints_tween.custom_step(Hud.HINT_DWELL_SECONDS + Hud.HINT_FADE_SECONDS + 1.0)
	for i in 64:
		var focus := get_viewport().gui_get_focus_owner()
		var wake: bool = focus is Button and focus.text == "Wake"
		for down in [true, false]:
			var event := InputEventKey.new()
			event.keycode = KEY_ENTER if wake else KEY_DOWN
			event.pressed = down
			Input.parse_input_event(event)
			await get_tree().process_frame
		if wake:
			break
	if game.get("_creator") != null or not hud.hints_visible() or not hud._hint_affordance.is_visible_in_tree():
		_fail("controls did not appear when the player woke")
		return
	if not _boot.real_save_untouched():
		_fail("the first walk changed a real save")
		return
	print("TEST PASS — walking controls start at Wake")
	get_tree().quit(0)


func _fail(reason: String) -> void:
	if not _boot.real_save_untouched():
		reason += " — the first walk changed a real save"
	push_error("TEST FAIL — " + reason)
	get_tree().quit(1)
