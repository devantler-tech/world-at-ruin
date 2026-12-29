extends Node
## A real creator and its later wardrobe share a viewport with the HUD.
## Resizing and switching groups must never multiply a previously set size.

const COMPACT := Vector2i(800, 450)
const WIDE := Vector2i(2400, 800)

var _screen := SubViewport.new()
var _reader := ReadingStyle.new()
var _problem := ""
var _portrait_resized := false


func _ready() -> void:
	_screen.size = COMPACT
	add_child(_screen)
	_screen.add_child(_reader)
	await _surface_changes()
	await _creator_changes()
	if _problem != "":
		print("TEST FAIL — ", _problem)
		get_tree().quit(1)
		return
	print("TEST PASS — larger type and stronger contrast follow new controls and reset without drift")
	get_tree().quit()


func _check(condition: bool, message: String) -> void:
	if not condition and _problem == "":
		_problem = message


func _surface_changes() -> void:
	var hud := Hud.new()
	_screen.add_child(hud)
	var hint := hud._hint_affordance
	var log_size := hud._devlog_label.get_theme_font_size("normal_font_size")
	var outside := Label.new()
	add_child(outside)
	_reader.apply(130, true)
	_check(hint.get_theme_font_size("font_size") == 16, "hint did not grow")
	_check(hint.get_theme_color("font_color") == Color.WHITE, "hint stayed dim")
	_check(hud._devlog_label.get_theme_font_size("normal_font_size") == roundi(log_size * 1.3), "log did not grow")
	_check(not outside.has_theme_color_override("font_color"), "another scene inherited the setting")
	var plate := Label3D.new()
	plate.font_size = 36
	_screen.add_child(plate)
	var button := Button.new()
	button.theme = UiTheme.creator_theme()
	_screen.add_child(button)
	await get_tree().process_frame
	_check(plate.font_size == 47 and plate.outline_modulate == Color.BLACK, "new nameplate missed the change")
	_check(button.get_theme_font_size("font_size") == 16, "new button missed the change")
	_reader.apply(115, false)
	_check(hint.get_theme_font_size("font_size") == 14, "hint scaled twice")
	_check(hint.get_theme_color("font_color") == UiTheme.BONE_DIM, "contrast did not switch off")
	_reader.apply(100, false)
	_check(plate.font_size == 36 and not button.has_theme_font_size_override("font_size"), "reset lost inheritance")
	_check(hint.get_theme_font_size("font_size") == UiTheme.FONT_BODY, "reset lost the original hint size")
	hud.queue_free()


func _creator_changes() -> void:
	_reader.apply(130, true)
	OS.set_environment("WAR_WARDROBE", "")
	var plain := await _open_creator()
	for portrait: ArchetypePortrait in plain._portraits:
		portrait._viewport.size_changed.connect(func() -> void: _portrait_resized = true)
	for percent in [100, 115, 130]:
		_reader.apply(percent, percent == 130)
		await get_tree().process_frame
	_check(not _portrait_resized, "caption reflow cleared a portrait texture")
	_check_menu(plain, 16)
	_reader.apply(100, false)
	_check(plain.get_node("Creator").size.x == 360, "panel did not reset")
	plain.queue_free()
	await get_tree().process_frame
	_reader.apply(130, true)
	OS.set_environment("WAR_WARDROBE", "1")
	var creator := await _open_creator()
	for extent: Vector2i in [COMPACT, WIDE, COMPACT]:
		_screen.size = extent
		for _i in 3:
			await get_tree().process_frame
		_check_portraits(creator, CreatorStage.units(extent))
	var scroll := creator.find_children("*", "ScrollContainer", true, false).front() as ScrollContainer
	_check(not scroll.get_h_scroll_bar().visible, "outfit labels need horizontal scrolling")
	_check_menu(creator, 17)
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_A
	for down in [true, false]:
		event.pressed = down
		_screen.push_input(event, true)
	await get_tree().process_frame
	var view := creator._wardrobe
	if view == null:
		_problem = "the pad could not reach the wardrobe"
		return
	for extent: Vector2i in [COMPACT, WIDE, COMPACT]:
		_screen.size = extent
		for group: Button in view._groups.get_children():
			group.grab_focus()
			await get_tree().process_frame
			_check_view(view, group)
	_reader.apply(100, false)
	await get_tree().process_frame
	_check(view._title.get_theme_font_size("font_size") == 24, "wardrobe did not reset")
	var label := creator._leaf._roster.get_child(0).get_node("Name") as Label
	_check(label.get_theme_font_size("font_size") == 14, "portrait name did not reset")


func _open_creator() -> CharacterCreator:
	var creator := CharacterCreator.new()
	var player := Player.new()
	_screen.add_child(player)
	_screen.add_child(creator)
	creator.open(player, {"version": 3}, true)
	for _i in 2:
		await get_tree().process_frame
	return creator


func _check_menu(creator: CharacterCreator, large: int) -> void:
	var picker := creator.find_children("*", "OptionButton", true, false).front() as OptionButton
	_check(picker.get_popup().get_theme_font_size("font_size") == large, "outfit menu stayed small")


## The names under the portraits grow once, and stay inside their own seal.
func _check_portraits(creator: CharacterCreator, unit: float) -> void:
	var large := roundi(roundi(14 * unit) * 1.3)
	for turn: Button in creator._stage.turns.get_children():
		_check(turn.get_theme_font_size("font_size") == large, "a turn button missed the change")
	for seal: Button in creator._leaf._roster.get_children():
		var label := seal.get_node("Name") as Label
		_check(label.get_theme_font_size("font_size") == large, "%s has the wrong size" % seal.name)
		_check(seal.get_global_rect().encloses(label.get_global_rect()), "%s left its seal" % seal.name)
		_check(not label.get_global_rect().intersects(seal.get_node("Bust").get_global_rect()), "%s covers its portrait" % seal.name)


func _check_view(view: WardrobeView, group: Button) -> void:
	var width := view._portrait.position.x
	var hint := view._hint.get_global_rect()
	_check(view._title.get_theme_font_size("font_size") == (24 if _screen.size == COMPACT else 43), "the large heading grew")
	_check(view._hint.get_theme_font_size("font_size") == (17 if _screen.size == COMPACT else 30), "wrong hint size")
	var regions := view._groups.get_global_rect()
	_check(regions.end.y <= view._actions.get_global_rect().position.y, "the last region fell behind the buttons")
	_check(hint.end.x < width and hint.end.y <= group.get_parent().position.y, "hint overlaps a control or the portrait")
	_check(group.get_theme_color("font_color") == UiTheme.EMBER, "selection lost as the group changed")
	_check(view.get_global_rect().encloses(view._actions.get_global_rect()), "actions fell below the window")
	for card: Button in view._cards.get_children():
		var words := card.get_node("Row/Words") as VBoxContainer
		_check(card.get_global_rect().encloses(words.get_global_rect()), "cropped lettering on " + String(card.name))
