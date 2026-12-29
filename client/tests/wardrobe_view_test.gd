extends Node
## Exercise the same buttons a player reaches. A real viewport per size lets
## a headless run test clipping and keyboard navigation at actual UI scales.

const SIZES := [Vector2i(800, 450), Vector2i(960, 540), Vector2i(1024, 576), Vector2i(1280, 720),
	Vector2i(1600, 900), Vector2i(1920, 1080)]
const ORDER := ["head", "neck", "torso", "hands", "waist", "pelvis", "legs",
	"feet", "ring_l", "ring_r", "trinket_1", "trinket_2"]

var _screen := SubViewport.new()
var _player := Player.new()
var _creator := CharacterCreator.new()
var _problem := ""
var _shots := OS.get_environment("WAR_WARDROBE_SHOT_DIR")


func _ready() -> void:
	var isolation := SaveIsolation.new("user://wardrobe_view_boot_probe.json")
	if not _shots.is_empty() and DisplayServer.get_name() == "headless":
		print("TEST FAIL — take wardrobe pictures on a display")
		get_tree().quit(1)
		return
	if not isolation.begin():
		_problem = "could not isolate character saves"
	else:
		_screen.size = SIZES[0]
		_screen.own_world_3d = true
		add_child(_screen)
		_screen.add_child(_player)
		_screen.add_child(_creator)
		await _switched_off()
		OS.set_environment("WAR_WARDROBE", "1")
		_creator.open(_player, CharacterFactory.load_recipe("res://recipes/wanderer.json"), false)
		await get_tree().process_frame
		for size: Vector2i in SIZES:
			await _keyboard(size)
			print("Wardrobe keyboard ", size)
			if not _problem.is_empty():
				break
		if _problem.is_empty():
			await _other_inputs()
		if _problem.is_empty():
			await _first_run()
	_check(isolation.real_save_untouched(), "touched a player's save")
	if not _problem.is_empty():
		print("TEST FAIL — %s" % _problem)
		get_tree().quit(1)
		return
	print("TEST PASS — wardrobe keyboard at six sizes, pointer, controller, layers, Wake and cancel")
	get_tree().quit(0)


## Without the opt-in the creator starts on its first archetype, as before.
func _switched_off() -> void:
	for value in ["", "0", "true"]:
		OS.set_environment("WAR_WARDROBE", value)
		var plain := CharacterCreator.new()
		_screen.add_child(plain)
		plain.open(_player, CharacterFactory.load_recipe("res://recipes/wanderer.json"), true)
		await get_tree().process_frame
		_check(plain.find_child("Wardrobe", true, false) == null, "WAR_WARDROBE=%s showed the wardrobe" % value)
		var focused := _screen.gui_get_focus_owner() as Button
		_check(focused != null and plain.is_ancestor_of(focused), "the plain creator has no focus")
		plain.queue_free()
		await get_tree().process_frame


func _keyboard(size: Vector2i) -> void:
	_screen.size = size
	await get_tree().process_frame
	_key(KEY_ENTER)
	await get_tree().process_frame
	var view := _creator._wardrobe
	if view == null:
		_check(false, "Enter did not open the wardrobe")
		return
	_check(view.size == Vector2(size), "wardrobe does not fit %s" % size)
	await _shoot("torso")
	_key(KEY_UP)
	_key(KEY_UP)
	for slot: String in ORDER:
		await get_tree().process_frame
		_check(view._slot == slot, "cannot focus %s" % slot)
		_check(view._cards.get_child_count() >= 3, "missing cards in %s" % slot)
		_check(view._portrait.position.x >= view._cards.get_rect().end.x, "portrait covers cards")
		for item: Control in view.find_children("*", "Control", true, false):
			_check(view.get_global_rect().encloses(item.get_global_rect()), "outside %s: %s" % [size, item.name])
		for card: Button in view._cards.get_children():
			var row := card.get_node("Row") as HBoxContainer
			_check(card.get_global_rect().encloses(row.get_global_rect()), "cropped card " + String(card.name))
			_check(row.get_node("Icon").texture != null, "card has no picture")
		_key(KEY_RIGHT)
		for index in 3:
			_check(_screen.gui_get_focus_owner() == view._cards.get_child(index), "cannot reach %s choice %d" % [slot, index])
			if index < 2:
				_key(KEY_DOWN)
		_key(KEY_LEFT)
		if slot != "trinket_2":
			_key(KEY_DOWN)
		if not _problem.is_empty():
			return
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_check(_player.wardrobe.get("trinket_2") == "sun_dial_2", "keyboard choice did not reach player")
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_check(view._portrait._detail and view._portrait._angle < 0, "keyboard could not turn and inspect")
	_key(KEY_ENTER)
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	_check(not view._portrait._detail and is_zero_approx(view._portrait._angle), "could not restore view")
	for step in 3:
		_key(KEY_LEFT)
	_check(_screen.gui_get_focus_owner() == view._actions.get_child(-1), "could not leave turntable")
	for step in 3:
		_key(KEY_UP)
	_key(KEY_ENTER)
	_check(_player.wardrobe.is_empty(), "selecting again did not remove the item")
	for step in 3:
		_key(KEY_DOWN)
	_check(_screen.gui_get_focus_owner() == view._actions.get_child(-1), "cannot reach Apply")
	_key(KEY_ESCAPE)
	_check(_creator._wardrobe == null, "Esc did not return to the creator")
	await get_tree().process_frame


func _other_inputs() -> void:
	_pad(JOY_BUTTON_A)
	await get_tree().process_frame
	var view := _creator._wardrobe
	if view == null:
		_check(false, "controller did not open wardrobe")
		return
	_pad(JOY_BUTTON_DPAD_RIGHT)
	_pad(JOY_BUTTON_DPAD_DOWN)
	_pad(JOY_BUTTON_A)
	_check(_player.wardrobe.get("torso") == "cinder_jack", "controller did not dress the character")
	_check(_creator._recipe.equipment.torso == "shirt_ragged", "session changed saved shirt")
	await _shoot("jacket")
	_click(view._groups.get_node("head"))
	await get_tree().process_frame
	_click(view._cards.get_node("relic_goggles"))
	_click(view._cards.get_node("reed_hat"))
	_check(_creator._recipe.equipment.get("head") == "relic_goggles", "session lost saved eyewear")
	_check("Hidden" in view._cards.get_node("relic_goggles/Row/Words/State").text, "covered goggles unmarked")
	_click(view._inspect)
	_click(view._turns.get_child(0))
	_check(view._portrait._detail and view._portrait._angle < 0, "Inspect or Turn left did nothing")
	await _shoot("hat")
	_click(view._cards.get_node("ruin_drake_helm"))
	_check(_creator._recipe.equipment.get("head") == ["relic_goggles", "ruin_drake_helm"], "mouse flattened layers")
	_check("head" not in _player.wardrobe, "old helmet did not replace new")
	_click(view._actions.get_child(1))
	_check(_player.wardrobe.is_empty(), "cancel left session pieces on")
	await get_tree().process_frame


func _first_run() -> void:
	_screen.size = SIZES[0]
	_creator = CharacterCreator.new()
	_screen.add_child(_creator)
	var initial: Dictionary = CharacterFactory.load_recipe("res://recipes/wanderer.json")
	_creator.open(_player, initial, true)
	var applied := []
	_creator.applied.connect(func(recipe: Dictionary) -> void: applied.append(recipe))
	await get_tree().process_frame
	_key(KEY_ENTER)
	await get_tree().process_frame
	_pad(JOY_BUTTON_B)
	_check(_creator._wardrobe == null and not _creator.is_queued_for_deletion(), "B closed first run")
	await get_tree().process_frame
	_key(KEY_ENTER)
	await get_tree().process_frame
	_key(KEY_RIGHT)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	await _shoot("wake")
	_key(KEY_DOWN)
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_check(_player.wardrobe.get("torso") == "cinder_jack", "Wake lost the session")
	_check(applied == [initial], "Wake changed the saved outfit or was unreachable")
	if applied.is_empty() or not CharacterStore.save_recipe(applied[0]):
		_check(false, "could not write accepted character")
		return
	await get_tree().process_frame
	var saved = CharacterStore.load_saved()
	if not saved is Dictionary:
		_check(false, "could not reload the saved outfit")
		return
	_check(saved.equipment.torso == "shirt_ragged", "saved a temporary garment")
	_creator = CharacterCreator.new()
	_screen.add_child(_creator)
	_creator.open(_player, saved, false)
	_check(_wears("cinder_jack"), "reopening the creator lost a session choice")
	var menu: OptionButton = _creator._outfit_pickers.torso.clothing
	_check(menu.allow_reselect, "cannot uncover the saved piece from its menu")
	menu.item_selected.emit(menu.selected)
	_check(_wears("shirt_ragged") and _creator._recipe == saved, "restoring the saved piece changed the recipe")
	_creator.choose_garment("torso", "clothing", "kiln_mantle")
	_check(_wears("kiln_mantle"), "session change did not reach player mesh")
	_key(KEY_ESCAPE)
	_check(_wears("cinder_jack") and not _wears("kiln_mantle"), "cancel failed to restore session")


func _wears(piece: String) -> bool:
	var skeleton := CharacterFactory.find_skeleton(_player._character_body)
	return skeleton.has_node(CharacterFactory.EQUIP_PREFIX + piece)


## Optional reproducible evidence, only on a real or virtual display.
func _shoot(label: String) -> void:
	if _shots.is_empty():
		return
	while _creator._garment_pictures.any(func(picture: GarmentPicture) -> bool: return not picture.is_taken):
		await get_tree().process_frame
	_screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for frame in 4:
		await RenderingServer.frame_post_draw
	var image := _screen.get_texture().get_image()
	var file := "%s-%dx%d.png" % [label, _screen.size.x, _screen.size.y]
	_check(image != null and image.save_png(_shots.path_join(file)) == OK, "could not capture " + file)
	_screen.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	_press(event)


func _pad(code: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = code
	_press(event)


func _click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = control.get_global_rect().get_center()
	_press(event)


func _press(event: InputEvent) -> void:
	event.pressed = true
	_screen.push_input(event, true)
	event.pressed = false
	_screen.push_input(event, true)


func _check(ok: bool, message: String) -> void:
	if not ok and _problem.is_empty():
		_problem = message
