extends Node
## Inspect the actual owning controls; literal layout expectations stay here.
var _failed := false

func _ready() -> void:
	var creator := CharacterCreator.new()
	var host := VBoxContainer.new()
	creator.call("_add_region_outfit_picker", host, "torso")
	creator.set("_outfit_pickers", {})
	creator.call("_add_layer_outfit_picker", host, "torso", "armor")
	creator.call("_add_skin_picker", host)
	var slider: HSlider = creator.call("_labeled_slider", host, "shape", -0.5, 0.75)
	var expected := [CreatorNames.label("torso"), CreatorNames.label("torso") + " · armour",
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
	_check_saved_names(host)
	host.free()
	creator.free()
	if not _failed:
		print("TEST PASS — outfit, skin and slider rows retain labels, child order and dimensions")
		get_tree().quit(0)

## What a choice saves is the kit's own name, whatever its visible text says.
func _check_saved_names(host: Node) -> void:
	var outfit := host.get_child(0).get_child(1) as OptionButton
	_check(CreatorNames.saved_name_at(outfit, 0) == ""
		and CreatorNames.saved_name_at(outfit, 1) == "shirt_ragged", "outfit saved names changed")
	var skin := host.get_child(2).get_child(1) as OptionButton
	CreatorNames.select_saved_name(skin, "skin_male_light")
	_check(CreatorNames.saved_name_at(skin, skin.selected) == "skin_male_light",
		"a saved skin did not select its own choice")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error("TEST FAIL — " + message)
		get_tree().quit(1)
