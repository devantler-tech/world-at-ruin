extends "res://tests/stone_paths.gd"
## Walk with the shipped controller, collision, step and clothed body. A
## planted shoe may clear or enter the surface by at most a quarter of the
## smallest 6 cm lip. Test the swing and airborne shoe for penetration too.

const DT := 1.0 / 60.0
const LIMIT := 0.015
const SoleProbe := preload("res://tests/stone_sole_probe.gd")
var exhaustive := OS.get_cmdline_user_args().has("every-stone-tick")
var actor := Player.new()
var shoe: SoleProbe
var worst := {}
var counts := {}
var failures := {}


func _ready() -> void:
	var regional := OS.get_cmdline_user_args().has("regional-stone")
	if regional:
		OS.set_environment("WAR_REGION_STONE", "1")
	else:
		OS.unset_environment("WAR_REGION_STONE")
	await _prepare_crossing_world()
	if not _pick_routes() or routes.size() != 576 or cracks.size() != 33:
		print("TEST FAIL: insufficient walks, seed ", SEED)
		actor.free()
		get_tree().quit(1)
		return
	add_child(actor)
	actor.enable_step(_world.ground_plates_step_height(), _world.sole_support)
	actor.ground_height_provider = _world.walkable_height_at
	actor.set_character(CharacterFactory.load_recipe("res://recipes/wanderer.json"))
	actor.set_physics_process(false)
	shoe = SoleProbe.new(actor, _world)
	for path in routes:
		if (int(path.seed) - SEED) % 128 == 0:
			print("Stone route ", path.seed)
		await _run(path)
	var gap: Vector2 = cracks.back()
	var width := 0.15 if regional else 0.06
	_check(_world.ground_plate_at(gap.x, gap.y) < 0 and
		_world.ground_plate_at(gap.x - width, gap.y) >= 0 and
		_world.ground_plate_at(gap.x + width, gap.y) >= 0, "bounded gap", SEED, 0)
	for i in cracks.size():
		_stand(cracks[i], SEED + routes.size() + i)
	await _block(gap)
	for kind: String in KINDS:
		for grade in ["-up", "-down"]:
			for pace in [" walk", " run"]:
				_check(counts.get(kind + grade + pace, 0) == PER_KIND, "coverage", SEED, 0)
	for pace in [" walk", " run"]:
		_check(counts.get("lip" + pace, 0) > 0, "no lip landing" + pace, SEED, 0)
	_check(counts.get("landing", 0) == 64, "landings", SEED, 0)
	_check(counts.get("support", 0) > (10000 if exhaustive else 2000), "missing stance", SEED, 0)
	print("Crossings ", counts)
	print("Worst [metres, seed, tick] ", worst)
	if not failures.is_empty():
		print("TEST FAIL: ", failures)
		get_tree().quit(1)
		return
	print("TEST PASS: 576 crossings and 32 lip holds plus a crack hold in the worn clothes")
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
		if exhaustive or tick in [0, 10, 19]:
			_gaps(key, "crack", tick)
	_inc("holds")


## A low block can be within a step plus the slope allowance. A shoe must
## not reach through it to a slab or bare ground below (#1639).
func _block(point: Vector2) -> void:
	var box := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var mesh := BoxShape3D.new()
	mesh.size = Vector3(1.6, 0.1, 1.6)
	shape.shape = mesh
	box.add_child(shape)
	box.position = Vector3(point.x, _height(point) + 0.15, point.y)
	add_child(box)
	await get_tree().physics_frame
	actor.spawn_point = box.position + Vector3.UP * 0.24
	actor.respawn()
	for i in 48:
		actor._physics_process(DT)
	var gaps := _clearances()
	var key := SEED + routes.size() + cracks.size()
	print("Standing on a low block, gaps ", gaps)
	_check(actor.is_on_floor() and absf(actor.position.y - box.position.y - 0.05) < 0.005, "block", key, 48)
	_check(maxf(absf(gaps.x), absf(gaps.y)) <= LIMIT, "block contact", key, 48)
	box.free()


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
	var first_landing := -10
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
		var stage := "stride"
		closest = minf(closest, point.distance_to(target))
		if route.jump and tick == 0:
			_check(actor.velocity.y > 0, "takeoff", route.seed, tick)
		if not actor.is_grounded():
			_check(route.jump, "lost contact", route.seed, tick)
			launched = true
			stage = "air"
		elif launched and not landed:
			first_landing = tick
			landed = true
			stage = "land"
			if route.jump:
				_inc("landing")
				# The point at the lip is 1.15 m before this route's end.
				if point.distance_to(end - dir * 1.15) <= 0.15:
					_inc("lip" + pace)
		# Full shoe readback approaching and leaving the target, through
		# landing, and at regular intervals. The long run checks every tick.
		if exhaustive or tick % 5 == 0 or point.distance_to(target) < 0.15 or tick - first_landing in [0, 1]:
			_gaps(route.seed, stage, tick)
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
		if exhaustive or tick in [0, 35]:
			_gaps(route.seed, "rest" if tick == 35 else "brake", tick)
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


## Braking can carry the runner beyond the checked path onto low rubble.
## Include the supporting solid in the independent vertical readback. The
## rest of the sole can still stand on the ash or slab beside it.
func _clearances() -> Vector2:
	var hit := KinematicCollision3D.new()
	if not actor.is_on_floor() or not actor.test_move(actor.global_transform, Vector3.DOWN * 0.02, hit):
		return shoe.clearances()
	var floor_body := hit.get_collider() as CollisionObject3D
	var mask := floor_body.collision_layer
	if mask & shoe.ray.collision_mask:
		return shoe.clearances()
	floor_body.collision_layer |= shoe.ray.collision_mask
	var gaps := shoe.clearances()
	floor_body.collision_layer = mask
	return gaps


func _gaps(key: int, label: String, tick: int) -> void:
	var gaps := _clearances()
	var gait := actor._walk_locomotion
	var walk := WalkLocomotion.stance_fraction(gait._walk_reach, WalkLocomotion.STRIDE_LENGTH_M)
	var run := WalkLocomotion.stance_fraction(gait._run_reach, WalkLocomotion.RUN_STRIDE_LENGTH_M)
	for side in 2:
		var gap := gaps[side]
		_note("sink", -gap, key, tick)
		_check(is_finite(gap) and gap >= -LIMIT, "sink " + label, key, tick)
		_inc("shoes")
		# During a crossfade either gait may still be lifting this foot.
		var walking := gait._run_blend == 1 or WalkLocomotion.cycle_position(gait._phase, walk, side == 1) < walk
		var running := gait._run_blend == 0 or WalkLocomotion.cycle_position(gait._phase, run, side == 1) < run
		if actor.is_grounded() and (gait._travel_blend == 0 or walking and running):
			_inc("support")
			_note("float", gap, key, tick)
			_check(gap <= LIMIT, "float " + label, key, tick)
