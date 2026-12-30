extends RefCounted
## The walking route follows the shipped seed. Landmarks are read-only targets.
## Steering is only via the same keys, sticks and mouse events a player uses.

const KEYS := {KEY_W: Vector2.UP, KEY_A: Vector2.LEFT, KEY_S: Vector2.DOWN, KEY_D: Vector2.RIGHT}

var _walk
var _body: Node3D
var _yaw: Node3D
var _held := Vector2.ZERO


func play(walk) -> void:
	_walk = walk
	_body = walk.game.get_node("Wanderer")
	_yaw = _body.get_node("CamYaw")
	await _look()
	var cave: Node3D = walk.game.get_node("World/StarterCave")
	var path: Array = cave.get("last_layout").path
	for index in [2, 1, 0]:
		var point: Vector3 = cave.global_transform * (path[index] as Vector3)
		if not await _reach(Vector2(point.x, point.z)):
			return
		if index != 1:
			await walk.mark("cave-bend" if index == 2 else "cave-mouth")
	# Go beyond the mouth's protected apron so the land title can appear.
	if not await _reach(Vector2(-32, -13)) or not await _reach(Vector2(-33, -24)):
		return
	var title: Control = walk.game.get_node("Hud/LandTitle")
	for tick in 240:
		if title.modulate.a > 0.9:
			break
		await walk.frames(1)
	await walk.mark("first-land", title.get_child(0).text)
	if title.get_child(0).text.is_empty():
		walk.fail("No land was named on leaving the cave")
		return
	if not await _visit_hound():
		return
	for point in [Vector2(-19, -19), Vector2(-14, -5), Vector2(-11, 0)]:
		if not await _reach(point):
			return
	var hud: Node = walk.game.get_node("Hud")
	await walk.draws(2)
	await walk.mark("shrine-found", hud.get("_toast").text)
	if not await _reach(Vector2(-3, 0)):
		return
	await walk.draws(2)
	var prompt: Label = hud.get("_prompt")
	await walk.mark("shrine-prompt", prompt.text)
	await walk.shortcut(KEY_H, JOY_BUTTON_RIGHT_SHOULDER)
	await walk.mark("hints-on", hud.get("_hints").text)
	if not prompt.visible or "Attune" not in prompt.text:
		walk.fail("No interaction at the Wardens' Shrine")
		return
	await _interact()
	await walk.mark("attuned", hud.get("_toast").text)
	if "flame" not in hud.get("_toast").text:
		walk.fail("The shrine did not respond")


func _look() -> void:
	var start := _yaw.rotation.y
	if _walk.mode == "keyboard":
		await _walk.tap(KEY_RIGHT)
	elif _walk.pad:
		_axis(JOY_AXIS_RIGHT_X, 0.6)
		await _walk.frames(12)
		_axis(JOY_AXIS_RIGHT_X, 0.0)
	else:
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(100, 0)
		Input.parse_input_event(motion)
	await _walk.draws(2)
	await _walk.mark("look", "Camera turned %.2f degrees" % rad_to_deg(_yaw.rotation.y - start))
	# Face the exit again. The same row of broken columns lies on our return route.
	if _walk.mode == "mouse":
		var back := InputEventMouseMotion.new()
		back.relative = Vector2(-100, 0)
		Input.parse_input_event(back)
		await _walk.draws(2)


func _visit_hound() -> bool:
	var hound := _walk.game.get_node("Creatures/Hound_Drerend") as Node3D
	var near := Vector2(hound.position.x - 3.0, hound.position.z + 1.8)
	if not await _reach(near):
		return false
	await _walk.mark("hound", "Within %.2f m of the hound" % hound.global_position.distance_to(_body.global_position))
	await _interact()
	await _walk.mark("fight-unavailable", "Tried Interact. No attack binding.")
	await _walk.frames(120)
	await _walk.mark("death-unavailable", "The hound has no attack.")
	await _walk.mark("return-unavailable", "No death to return from.")
	return true


func _interact() -> void:
	if _walk.settings:
		await _walk.shortcut(KEY_K, JOY_BUTTON_LEFT_SHOULDER)
	else:
		await _walk.shortcut(KEY_E, JOY_BUTTON_X)


func _reach(point: Vector2) -> bool:
	var last: Vector3 = _body.global_position
	var sidestep := 0
	for tick in 720:
		var at := _body.global_position
		var distance := point - Vector2(at.x, at.z)
		if distance.length() < 0.65:
			_move(Vector2.ZERO)
			await _walk.frames(10)
			return true
		# A diagonal can catch the corner of a ruined column. Walk around
		# it as a player would, while keeping the overall timeout.
		if tick > 0 and tick % 60 == 0:
			if last.distance_to(at) < 0.4:
				sidestep = 28
			last = at
		if sidestep > 0:
			distance = distance.orthogonal()
			sidestep -= 1
		var local := _yaw.global_basis.inverse() * Vector3(distance.x, 0, distance.y)
		_move(Vector2(local.x, local.z).normalized())
		await _walk.frames(1)
	_move(Vector2.ZERO)
	await _walk.mark("blocked", "Could not reach %s from %s" % [point, _body.global_position])
	_walk.fail("Walk stalled")
	return false


func _move(direction: Vector2) -> void:
	if _walk.pad:
		_axis(JOY_AXIS_LEFT_X, direction.x)
		_axis(JOY_AXIS_LEFT_Y, direction.y)
		return
	# Of the eight possible WASD directions pick the closest to the target.
	for key: Key in KEYS:
		var axis: Vector2 = KEYS[key]
		var down := direction.dot(axis) > sin(PI / 8.0)
		if down != (_held.dot(axis) > sin(PI / 8.0)):
			var event := InputEventKey.new()
			event.keycode = key
			event.physical_keycode = key
			event.pressed = down
			Input.parse_input_event(event)
	_held = direction
	Input.flush_buffered_events()


func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## Keep playing until ten wall-clock minutes, including the first boot.
## Reverse each leg to stay near the shrine. Use the same input path as the route.
func walk_until(end_ms: int) -> void:
	var previous := -1
	var legs := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() < end_ms:
		var next := ((Time.get_ticks_msec() - start) / 1000) % legs.size()
		if next != previous:
			_move(legs[next])
			previous = next
		await _walk.frames(1)
	_move(Vector2.ZERO)
