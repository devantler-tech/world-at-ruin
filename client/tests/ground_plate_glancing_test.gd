extends "res://tools/plate_crossing_sweep.gd"
## Regressions from the shipped sweep: actual uphill crossings, not arrival
## tolerance beside an edge. The literal midpoints name previously stalled lips.


func _ready() -> void:
	await _prepare_crossing_world()
	var cases := _cases()
	var crossed := 0
	# Joining slabs into blocks (#548) moves the lips, so each layout has its own.
	var targets := [Vector2(51.09569, -73.95025), Vector2(48.04568, -67.80566), Vector2(2.851202, -76.22473)]
	var layout := SlabLayout.recognise()
	if layout.is_empty():
		print("TEST FAIL: ", SlabLayout.UNKNOWN)
		get_tree().quit(1)
		return
	if layout == SlabLayout.JOINED:
		targets = [Vector2(-82.45296, -60.06143), Vector2(78.21063, -84.57283), Vector2(56.73273, -35.09241)]
	for target: Vector2 in targets:
		var found := false
		for c in cases:
			if (c[&"mid"] as Vector2).distance_to(target) > 0.001:
				continue
			found = true
			for angle in ANGLES:
				var path := _path(c, angle)
				if path.is_empty():
					continue
				for sprint in [false, true]:
					if not await _cross_lip(c, path, angle, sprint):
						get_tree().quit(1)
						return
					crossed += 1
		if not found:
			print("TEST FAIL: regression lip disappeared from the shipped census: ", target)
			get_tree().quit(1)
			return
	if crossed < 12:
		print("TEST FAIL: fewer than twelve regression paths were exercised: ", crossed)
		get_tree().quit(1)
		return
	print("TEST PASS: %d shipped uphill lip paths crossed head-on and glancing at walk and sprint, with real raised-side support" % crossed)
	get_tree().quit(0)


func _cross_lip(c: Dictionary, path: Array[Vector2], angle: float, sprint: bool) -> bool:
	var player := await _crossing_player(path[0], path[1], _world.ground_plates_step_height())
	Input.action_press("move_forward")
	if sprint:
		Input.action_press("sprint")
	var speed := Player.SPRINT_SPEED if sprint else Player.WALK_SPEED
	var budget := int(ceil(path[0].distance_to(path[1]) / speed * TIME_FACTOR * Engine.physics_ticks_per_second)) + 12
	var arrived := false
	for _tick in budget:
		await get_tree().physics_frame
		var pos := Vector2(player.global_position.x, player.global_position.z)
		# The capsule centre must actually cross onto stone, not just approach
		# within the sweep's 30 cm endpoint tolerance from the ash side.
		if pos.distance_to(path[1]) < ARRIVED_M and _world.ground_plate_at(pos.x, pos.y) >= 0 \
				and (pos - (c[&"mid"] as Vector2)).dot(-(c[&"outward"] as Vector2)) > 0.02:
			arrived = true
			break
	Input.action_release("move_forward")
	Input.action_release("sprint")
	for _i in 20:
		await get_tree().physics_frame
	var settled := player.is_on_floor()
	player.queue_free()
	await get_tree().physics_frame
	if not arrived or not settled:
		print("TEST FAIL: uphill lip %s, %.0f degrees, %s: crossed=%s settled=%s" % [c[&"mid"], angle, "sprint" if sprint else "walk", arrived, settled])
		return false
	return true
