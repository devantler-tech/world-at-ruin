extends RefCounted
## Walk the actual first-run menu. Follow focus rather than assuming a row
## number. The number of outfit choices changes as garments are released.


func play(walk) -> void:
	var creator: CharacterCreator = walk.game._creator
	if creator == null or not creator.first_run:
		walk.fail("No first-run creator")
		return
	var wardrobe := creator.has_node("Creator/Column/Wardrobe")
	var dressed := false
	var chosen := false
	var shaped := false
	var head := 0.0
	for step in 90:
		var focus: Control = walk.game.get_viewport().gui_get_focus_owner()
		if focus == null:
			walk.fail("Lost focus during creation")
			return
		if focus is OptionButton and not dressed and _row(focus) == "Head · clothing":
			await _choose(walk)
			await _down(walk)
			await _choose(walk)
			if focus.selected == 0:
				walk.fail("Goggles were not selected")
				return
			dressed = true
			await walk.mark("outfit")
		elif focus is Button:
			# The portrait row puts the name on the button and the words on a child label.
			var villager: bool = focus.name == &"villager" if wardrobe else focus.text == "VILLAGER"
			if not chosen and villager:
				await _choose(walk)
				await walk.mark("body")
				if creator._recipe.get("skin") != "skin_male_deep":
					walk.fail("Could not select the Villager")
					return
				chosen = true
				if wardrobe:
					await _dress(walk)
					dressed = creator._recipe.get("equipment", {}).get("head") == "relic_goggles"
			elif not chosen and wardrobe and String(focus.name) in CharacterCreator.PRESETS:
				await _right(walk)
				continue
			elif "ADVANCED" in focus.text:
				await _choose(walk)
				await walk.draws(2)
			elif focus.text == "Wake":
				if not (chosen and dressed and shaped and head > 1.0):
					walk.fail("Reached Wake without completing the character")
					return
				await _choose(walk)
				await walk.mark("applied")
				if walk.game._creator != null or not walk.game._player.control_enabled:
					walk.fail("Wake did not release the player")
				return
		elif focus is HSlider:
			if _row(focus) == "Round face":
				var before: float = focus.value
				await _right(walk)
				shaped = focus.value > before
				await walk.mark("face")
			elif _row(focus) == "Head":
				for _i in 3:
					await _right(walk)
				head = focus.value
				await walk.mark("frame")
				print("WALK_FRAME slider=", head, " recipe=", creator._recipe.get("bone_scale", {}).get("head", 1.0))
		await _down(walk)
	walk.fail("Could not reach Wake")


func _row(control: Control) -> String:
	return control.get_parent().get_child(0).text


func _dress(walk) -> void:
	# Wardrobe is directly above every portrait.
	await walk.shortcut(KEY_UP, JOY_BUTTON_DPAD_UP)
	await _choose(walk)
	await walk.draws(2)
	# The wardrobe opens on Torso, two rows below Head.
	for _i in 2:
		await walk.shortcut(KEY_UP, JOY_BUTTON_DPAD_UP)
	await _choose(walk)
	await _choose(walk)
	await walk.mark("outfit")
	if walk.pad:
		await walk.button(JOY_BUTTON_B)
	else:
		await walk.tap(KEY_ESCAPE)
	await walk.draws(2)


func _choose(walk) -> void:
	if walk.pad:
		await walk.button(JOY_BUTTON_A)
	else:
		await walk.tap(KEY_ENTER)


func _right(walk) -> void:
	if walk.pad:
		await walk.button(JOY_BUTTON_DPAD_RIGHT)
	else:
		await walk.tap(KEY_RIGHT)


func _down(walk) -> void:
	if walk.pad:
		await walk.button(JOY_BUTTON_DPAD_DOWN)
	else:
		await walk.tap(KEY_DOWN)
