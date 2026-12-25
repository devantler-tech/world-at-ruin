extends Node
## Contract-stage regression for independently editable outfit layers (#253,
## under wardrobe epic #222).
##
## v0.50.0 baked capability-2 reads without a production writer. This test pins
## the writer that follows it, offered to every player since #336:
##
##  1. The creator exposes distinct clothing and armour controls.
##  2. Editing either real UI control preserves the untouched layer.
##  3. The layered writer remains active when later vocabulary contracts raise
##     writes to 5 and independent reader expansions raise the
##     project-wide read ceiling to 7.
##
## Run: godot --headless --path client res://tests/creator_outfit_layers_test.tscn


func _ready() -> void:
	var player := Player.new()
	add_child(player)
	var creator := CharacterCreator.new()
	add_child(creator)
	creator.open(player, _layered_recipe(), false)
	var feet_pickers := _feet_pickers(creator)
	var clothing := feet_pickers[0] as OptionButton
	var armour := feet_pickers[1] as OptionButton
	if clothing == null or armour == null or clothing == armour \
			or clothing.disabled or armour.disabled:
		_fail("the creator did not expose distinct enabled clothing and armour controls")
		return

	# Both are worn on opening, so the shoes are under the boots.
	if clothing.text != "Cloth shoes, hidden" or armour.text != "Worn boots":
		_fail("the rows did not say what is hidden: '%s', '%s'" % [clothing.text, armour.text])
		return

	if not SaveContractStage.refusal_reason().is_empty():
		_fail(SaveContractStage.refusal_reason())
		return

	var feet_layers := CharacterCreator.pickable_layers(
		CharacterFactory.equipment_registry(), "feet")
	if feet_layers != ["clothing", "armor"]:
		_fail("the baked contract-stage controls lost the feet layer order: %s" % str(feet_layers))
		return

	# Exercise the actual player control rather than calling the mutator directly:
	# selecting bare armour must leave the exact clothing value untouched.
	if not _select_item(armour, ""):
		return
	var equipment: Dictionary = creator._recipe.get("equipment", {})
	if equipment.get("feet", null) != "shoes_cloth":
		_fail("removing feet armour changed the clothing layer: %s" % str(equipment.get("feet", null)))
		return
	if clothing.text != "Cloth shoes":
		_fail("shoes without boots over them still read '%s'" % clothing.text)
		return

	if not _select_item(armour, "boots_worn"):
		return
	equipment = creator._recipe.get("equipment", {})
	if equipment.get("feet", null) != ["shoes_cloth", "boots_worn"] \
			or int(creator._recipe.get("version", 0)) != CharacterFactory.LAYERED_EQUIPMENT_VERSION:
		_fail("the capability-2 writer did not persist and stamp both layers: %s" % str(creator._recipe))
		return
	if clothing.text != "Cloth shoes, hidden":
		_fail("putting boots over the shoes left their row at '%s'" % clothing.text)
		return

	if not _select_item(clothing, ""):
		return
	equipment = creator._recipe.get("equipment", {})
	if equipment.get("feet", null) != "boots_worn":
		_fail("removing feet clothing changed the armour layer: %s" % str(equipment.get("feet", null)))
		return
	if int(creator._recipe.get("version", 0)) != 2:
		_fail("the single remaining armour piece did not return to recipe version 2")
		return

	print("TEST PASS — capability-2 writer edits independent outfit controls without flattening player state")
	get_tree().quit(0)


func _layered_recipe() -> Dictionary:
	return {
		"version": CharacterFactory.LAYERED_EQUIPMENT_VERSION,
		"equipment": {
			"torso": "shirt_ragged",
			"legs": "pants_wool",
			"feet": ["shoes_cloth", "boots_worn"],
		},
	}


## Returns [clothing picker, armour picker].
func _feet_pickers(creator: CharacterCreator) -> Array:
	var clothing: OptionButton = null
	var armour: OptionButton = null
	for node: Node in creator.find_children("*", "OptionButton", true, false):
		var picker := node as OptionButton
		var names := _item_names(picker)
		if "shoes_cloth" in names:
			if clothing != null:
				_fail("the creator exposes shoes_cloth in more than one picker")
				return [null, null]
			clothing = picker
		if "boots_worn" in names:
			if armour != null:
				_fail("the creator exposes boots_worn in more than one picker")
				return [null, null]
			armour = picker
	return [clothing, armour]


func _item_names(picker: OptionButton) -> Array[String]:
	var out: Array[String] = []
	for i in picker.item_count:
		out.append(CreatorNames.saved_name_at(picker, i))
	return out


func _select_item(picker: OptionButton, item_name: String) -> bool:
	for i in picker.item_count:
		if CreatorNames.saved_name_at(picker, i) == item_name:
			picker.select(i)
			picker.item_selected.emit(i)
			return true
	_fail("the picker does not offer '%s': %s" % [item_name, str(_item_names(picker))])
	return false


func _fail(message: String) -> void:
	push_error(message)
	print("TEST FAIL — %s" % message)
	get_tree().quit(1)
