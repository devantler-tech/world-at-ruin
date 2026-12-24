class_name CreatorNames
extends RefCounted
## What the character creator calls each choice on screen.
##
## Saved characters hold the kit's own names ("shirt_ragged"), and those can
## never change. A menu item carries the saved name as its metadata, so the
## words a player reads can be improved without touching a save. Never read a
## choice back from its visible text.


## The words shown for a body region, a shape or a control.
static func label(saved_name: String) -> String:
	return saved_name.replace("_", " ")


## Adds a choice whose text is for the player and whose metadata is for the save.
static func add_choice(picker: OptionButton, saved_name: String, text := "") -> void:
	picker.add_item(text if text != "" else saved_name)
	picker.set_item_metadata(picker.item_count - 1, saved_name)


## The saved name behind a choice; "" is the choice that wears nothing.
static func saved_name_at(picker: OptionButton, index: int) -> String:
	return String(picker.get_item_metadata(index))


## Selects the choice holding this saved name, or the first one when the menu
## does not offer it.
static func select_saved_name(picker: OptionButton, saved_name: String) -> void:
	picker.select(0)
	for index in picker.item_count:
		if saved_name_at(picker, index) == saved_name:
			picker.select(index)
