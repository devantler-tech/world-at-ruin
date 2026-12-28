extends "res://tools/plate_crossing_sweep.gd"
## Regressions from the shipped sweep: actual uphill crossings, not arrival
## tolerance beside an edge.

## Every lip of the shipped seed, 10 cm or taller, that used to stop a player, with
## the approach: one stride left the body on the lip's edge, whose rounded contact
## read as too steep to stand on (#548).
const STEEP := [
	[Vector2(89.28792, -92.3275), 45.0], [Vector2(63.31719, -84.08609), 90.0],
	[Vector2(-92.59369, -62.25723), 90.0], [Vector2(17.23977, -52.70345), 90.0],
	[Vector2(75.2477, -37.03333), 90.0], [Vector2(-79.3781, 55.18402), 90.0],
	[Vector2(57.95663, 58.22574), 90.0], [Vector2(44.4736, 88.7513), 90.0],
	[Vector2(-84.76933, 92.62291), 90.0],
]


func _ready() -> void:
	await _prepare_crossing_world()
	var cases := _cases()
	var crossed := 0
	for target in [Vector2(-82.45296, -60.06143), Vector2(78.21063, -84.57283), Vector2(56.73273, -35.09241)]:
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
	var every_lip := _cases(1, 100000)
	for steep: Array in STEEP:
		var at := every_lip.filter(func(c: Dictionary) -> bool:
			return (c[&"mid"] as Vector2).distance_to(steep[0]) < 0.001)
		var path := _path(at[0], steep[1]) if at.size() == 1 else []
		if path.is_empty():
			print("TEST FAIL: steep lip disappeared from the shipped census: ", steep[0])
			get_tree().quit(1)
			return
		if not await _cross_lip(at[0], path, steep[1], false):
			get_tree().quit(1)
			return
		crossed += 1
	if not await _refuses_a_steep_top():
		get_tree().quit(1)
		return
	print("TEST PASS: %d shipped uphill lip paths crossed head-on and glancing at walk and sprint, with real raised-side support" % crossed)
	get_tree().quit(0)


## The look past a lip's edge must accept level stone and refuse a top too steep to
## stand on; both are asked at the same edge, far above the world.
func _refuses_a_steep_top() -> bool:
	var player := Player.new()
	add_child(player)
	player.enable_step(_world.ground_plates_step_height())
	var edge := Vector3(0.0, 500.0, 0.0)
	var limit := rad_to_deg(player.floor_max_angle)
	for tilt: float in [0.0, limit - 5.0, limit + 5.0]:
		var body := StaticBody3D.new()
		var collider := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(2.0, 0.2, 2.0)
		collider.shape = box
		body.add_child(collider)
		body.rotation.z = deg_to_rad(tilt)
		body.position = edge - body.basis.y * 0.1
		add_child(body)
		for _i in 2:
			await get_tree().physics_frame
		var accepted := player._walkable_past_edge(edge, Vector2.RIGHT)
		body.free()
		if accepted != (tilt < limit):
			print("TEST FAIL: a lip's top tilted %.0f degrees was %s" % [tilt, "accepted" if accepted else "refused"])
			return false
	player.free()
	return true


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
