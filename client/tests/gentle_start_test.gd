extends Node
## The world must appear bit by bit and the expensive effects one after the other,
## never all in one picture (#2015), and everything must end up as it was.

var _boot := IsolatedBoot.new("user://gentle_start_boot_probe.json")
var _failed := false


func _ready() -> void:
	var main := _boot.boot()
	if main == null:
		_check(false, "save isolation did not take")
		_finish()
		return
	add_child(main)
	var env: Environment = main.get_node("WorldEnvironment").environment
	var sun: DirectionalLight3D = main.get_node("Sun")
	# Headless has no graphics card, so the fog and bounced light are off here. Turn all
	# four on, as on a player's machine.
	env.ssao_enabled = true
	env.volumetric_fog_enabled = true
	env.sdfgi_enabled = true
	sun.shadow_enabled = true
	var parts: Array[Node3D] = []
	for parent_name: String in ["World", "Npcs", "Creatures"]:
		for child in main.get_node(parent_name).get_children():
			if child is Node3D:
				parts.append(child)
	_check(parts.size() > 60, "the world has %d parts to show" % parts.size())
	# Something the game itself keeps hidden must stay hidden.
	parts[7].visible = false
	var before := parts.map(func(part: Node3D) -> bool: return part.visible)
	var drawable := _drawable(parts)

	main.call("_start_gently")
	_check(_shown(parts) == 0, "nothing of the world is in the first picture")
	_check(_effects(env, sun) == 0, "no expensive effect is in the first picture")
	var gentle: GentleStart = main.get_node("GentleStart")
	# A covered window draws nothing. The world must wait for the player to come back.
	var counter := gentle.pictures_drawn
	gentle.pictures_drawn = func() -> int: return 5
	for i in 60:
		await get_tree().process_frame
	_check(_shown(parts) == 0 and _effects(env, sun) == 0, "nothing appears while the window is covered")
	gentle.pictures_drawn = counter
	var ended := [false]
	gentle.finished.connect(func() -> void: ended[0] = true)

	var shown := 0
	var effects := 0
	var pictures := 0
	var most_drawn := 0
	var drawn := 0
	while not ended[0] and not _failed and pictures < 300:
		await get_tree().process_frame
		pictures += 1
		var shown_now := _shown(parts)
		var effects_now := _effects(env, sun)
		var drawn_now := _drawable(parts)
		most_drawn = maxi(most_drawn, drawn_now - drawn)
		_check(effects_now - effects <= 1, "at most one effect per picture")
		_check(effects_now == effects or shown_now == shown, "no effect together with a part")
		_check(effects_now == 0 or shown_now == before.count(true), "effects wait for the world")
		shown = shown_now
		effects = effects_now
		drawn = drawn_now
	_check(ended[0], "it ends")
	_check(pictures >= 20 and pictures <= 90, "it takes %d pictures" % pictures)
	_check(most_drawn * 3 <= drawable, "one picture adds %d of %d objects" % [most_drawn, drawable])
	_check(parts.map(func(part: Node3D) -> bool: return part.visible) == before,
		"every part is as it was")
	_check(effects == 4, "every effect is back")
	await get_tree().process_frame
	_check(not main.has_node("GentleStart"), "the dark cover is gone")
	print("GENTLE pictures=%d parts=%d objects=%d most=%d" % [pictures, parts.size(), drawable, most_drawn])
	_finish()


func _shown(parts: Array[Node3D]) -> int:
	return parts.filter(func(part: Node3D) -> bool: return part.visible).size()


func _effects(env: Environment, sun: DirectionalLight3D) -> int:
	return [env.ssao_enabled, env.volumetric_fog_enabled, env.sdfgi_enabled, sun.shadow_enabled].count(true)


func _drawable(parts: Array[Node3D]) -> int:
	var count := 0
	for part in parts:
		if part.visible:
			count += part.find_children("*", "GeometryInstance3D", true, false).size() + int(part is GeometryInstance3D)
	return count


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail(what)


func _fail(what: String) -> void:
	if _failed:
		return
	_failed = true
	push_error("TEST FAIL — " + what)
	if not _boot.real_save_untouched():
		push_error("TEST FAIL — the test touched the player's real save or vault")
	get_tree().quit(1)


func _finish() -> void:
	if _failed:
		return
	if not _boot.real_save_untouched():
		_fail("the test touched the player's real save or vault")
		return
	print("TEST PASS — gentle start")
	get_tree().quit(0)
