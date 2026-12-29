extends "res://tests/stone_paths.gd"
## Exercise the same capsule and input path as the real player at 60 Hz.

const DT := 1.0 / 60.0
const LIMIT := 0.015
var actor := Player.new()
var worst := {}
var counts := {}
var failures := {}


func _ready() -> void:
	OS.unset_environment("WAR_REGION_STONE")
	await _prepare_crossing_world()
	if not _pick_routes() or routes.size() != 576 or cracks.size() != 33:
		print("TEST FAIL: insufficient walks, seed ", SEED)
		get_tree().quit(1)
		return
	add_child(actor)
	actor.enable_step(_world.ground_plates_step_height())
	actor.ground_height_provider = _world.walkable_height_at
	actor.set_physics_process(false)
	for path in routes:
		if (int(path.seed) - SEED) % 128 == 0:
			print("Stone route ", path.seed)
		await _run(path)
	var gap: Vector2 = cracks.back()
	_check(_world.ground_plate_at(gap.x, gap.y) < 0 and
		_world.ground_plate_at(gap.x - 0.06, gap.y) >= 0 and
		_world.ground_plate_at(gap.x + 0.06, gap.y) >= 0, "bounded gap", SEED, 0)
	for i in cracks.size():
		_stand(cracks[i], SEED + routes.size() + i)
	for kind: String in KINDS:
		for grade in ["-up", "-down"]:
			for pace in [" walk", " run"]:
				_check(counts.get(kind + grade + pace, 0) == PER_KIND, "coverage", SEED, 0)
	for pace in [" walk", " run"]:
		_check(counts.get("lip" + pace, 0) > 0, "no lip landing" + pace, SEED, 0)
	_check(counts.get("landing", 0) == 64, "landings", SEED, 0)
	print("Crossings ", counts)
	print("Worst [metres, seed, tick] ", worst)
	if not failures.is_empty():
		print("TEST FAIL: ", failures)
		get_tree().quit(1)
		return
	print("TEST PASS: 576 crossings and 32 lip holds plus a crack hold")
	get_tree().quit(0)


func _place(p: Vector2, dest: Vector2) -> void:
	actor.spawn_point = Vector3(p.x, _height(p) + 0.16, p.y)
	actor.respawn()
	actor.face_toward(Vector3(dest.x, 0, dest.y))
	for tick in 24:
		actor._physics_process(DT)


func _stand(point: Vector2, key: int) -> void:
	_place(point, point + Vector2.UP)
	var still := actor.position
	if point == cracks.back():
		_check(_world.ground_plate_at(still.x, still.z) < 0, "left the gap", key, 0)
	for tick in 20:
		actor._physics_process(DT)
		_check(actor.is_on_floor(), "crack floor", key, tick)
		_check(still.distance_to(actor.position) < 0.002, "crack drift", key, tick)
	_inc("holds")


func _run(route: Dictionary) -> void:
	var start := Vector2(route.start[0], route.start[1])
	var end := Vector2(route.end[0], route.end[1])
	var dir := start.direction_to(end)
	var pace := " run" if route.sprint else " walk"
	_place(start, end)
	_check(actor.is_on_floor(), "start", route.seed, 0)
	if route.jump:
		# just_pressed is scoped to the real physics frame. Consume it once.
		Input.action_press("jump")
		await get_tree().physics_frame
	Input.action_press("move_forward")
	if route.sprint:
		Input.action_press("sprint")
	var launched := false
	var landed := false
	var crossed := false
	var previous := actor.position
	var closest := INF
	var target := end - dir * 1.15 if route.jump else start.lerp(end, 0.5)
	for tick in 90:
		actor._physics_process(DT)
		if tick == 0 and route.jump:
			Input.action_release("jump")
			await get_tree().physics_frame
		var pos := actor.global_position
		var point := Vector2(pos.x, pos.z)
		closest = minf(closest, point.distance_to(target))
		if route.jump and tick == 0:
			_check(actor.velocity.y > 0, "takeoff", route.seed, tick)
		if not actor.is_grounded():
			_check(route.jump, "lost contact", route.seed, tick)
			launched = true
		elif launched and not landed:
			landed = true
			if route.jump:
				_inc("landing")
				# The point at the lip is 1.15 m before this route's end.
				if point.distance_to(end - dir * 1.15) <= 0.15:
					_inc("lip" + pace)
		_check(pos.y + LIMIT >= _height(point), "tunnel", route.seed, tick)
		var travel := Vector2(pos.x - previous.x, pos.z - previous.z)
		_check(travel.length() < 0.23, "skipped step", route.seed, tick)
		previous = pos
		if (end - point).dot(dir) <= 0.04 and (not route.jump or landed):
			crossed = true
			break
	Input.action_release("move_forward")
	Input.action_release("sprint")
	_note("jump miss" if route.jump else "miss", closest, route.seed, 0)
	# The swept capsule must actually pass over the chosen edge.
	_check(closest < CaveSystemGen.BODY_RADIUS, "missed edge", route.seed, 0)
	_check(crossed, "stall", route.seed, 90)
	_check(not route.jump or launched and landed, "jump", route.seed, 90)
	for tick in 36:
		actor._physics_process(DT)
	_check(actor.is_on_floor(), "hover", route.seed, 35)
	_inc(route.name + pace)


func _check(ok: bool, label: String, key: int, tick: int) -> void:
	if ok:
		return
	if not failures.has(label):
		print("TEST FAIL: ", label, " seed ", key, " tick ", tick, " at ", actor.position)
	failures[label] = failures.get(label, 0) + 1


func _inc(label: String) -> void:
	counts[label] = counts.get(label, 0) + 1


func _note(label: String, delta: float, key: int, tick: int) -> void:
	if not worst.has(label) or worst[label][0] < delta:
		worst[label] = [delta, key, tick]
