extends Node
## Inspect the actual owning controls; literal layout expectations stay here.
var _failed := false

func _ready() -> void:
	var creator := CharacterCreator.new()
	var host := VBoxContainer.new()
	creator.call("_add_layer_outfit_picker", host, "torso", "clothing")
	creator.set("_outfit_pickers", {})
	creator.call("_add_layer_outfit_picker", host, "torso", "armor")
	creator.call("_add_skin_picker", host)
	var slider: HSlider = creator.call("_labeled_slider", host, "shape", -0.5, 0.75)
	var expected := [CreatorNames.label("torso") + " · clothing", CreatorNames.label("torso") + " · armour",
		CreatorNames.label("skin"), "shape"]
	_check(host.get_child_count() == 4, "row count changed")
	for i in host.get_child_count():
		var row := host.get_child(i) as HBoxContainer
		_check(row != null and row.get_child_count() == 2, "row child structure changed")
		if row == null or row.get_child_count() != 2:
			continue
		var label := row.get_child(0) as Label
		_check(label != null and label.text == expected[i], "row label/order changed")
		_check(label != null and label.custom_minimum_size == Vector2(130, 0), "label width changed")
		_check(row.get_theme_constant("separation") == 8, "row spacing changed")
		_check(row.get_child(1) is OptionButton if i < 3 else row.get_child(1) is HSlider,
			"control type/order changed")
		_check((row.get_child(1) as Control).size_flags_horizontal == Control.SIZE_EXPAND_FILL,
			"control expansion changed")
	_check(slider.min_value == -0.5 and slider.max_value == 0.75 and slider.step == 0.01,
		"slider range changed")
	_check_choices(host)
	_check_every_choice_has_a_name()
	host.free()
	creator.free()
	if not _failed:
		print("TEST PASS — outfit, skin and slider rows retain labels, child order and dimensions")
		get_tree().quit(0)

## The words on screen are for the player; what a choice saves is the kit's own
## name. Reading the text back would write "Ragged shirt" into a saved character.
func _check_choices(host: Node) -> void:
	var outfit := host.get_child(0).get_child(1) as OptionButton
	_check(outfit.get_item_text(0) == "Nothing" and CreatorNames.saved_name_at(outfit, 0) == "",
		"the choice that wears nothing changed")
	_check(outfit.get_item_text(1) == "Ragged shirt"
		and CreatorNames.saved_name_at(outfit, 1) == "shirt_ragged",
		"an outfit choice no longer pairs a readable name with its saved name")
	var skin := host.get_child(2).get_child(1) as OptionButton
	CreatorNames.select_saved_name(skin, "skin_male_light")
	_check(skin.text == "Light, male", "a saved skin did not select its readable name")


## Everything a player can choose needs written words, and no two choices of one
## kind may read the same. A new piece fails here until someone names it.
func _check_every_choice_has_a_name() -> void:
	var vocabulary := CharacterCreator.writer_vocabulary()
	for kind: String in ["equipment", "skins", "shapes"]:
		var saved_names: Variant = vocabulary[kind]
		var seen := {}
		_check(not saved_names.is_empty(), "no %s to check" % kind)
		for saved_name: String in saved_names:
			var shown := CreatorNames.label(saved_name)
			_check(CreatorNames.NAMES.has(saved_name), "'%s' has no name in CreatorNames" % saved_name)
			_check(shown not in seen, "two %s are both shown as '%s'" % [kind, shown])
			seen[shown] = true


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error("TEST FAIL — " + message)
		get_tree().quit(1)
