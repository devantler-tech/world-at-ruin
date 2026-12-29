extends "res://tests/stone_paths.gd"
## #548: replay the same starts, directions, sprints and jumps in predicted mode.
## The zone owns XZ in whole millimetres. Height belongs to the displayed player,
## one interpolated tick behind the fixed position, plus a render-only hop.
## Set WAR_STONE_ROUTES to an absolute file for TestCrossTierRuinPositions.

const Movement = preload("res://tests/zone_movement_test.gd")
const SoleProbe := preload("res://tests/stone_sole_probe.gd")
## A quarter of the smallest lip, as in stone_walk_test.
const SOLE_LIMIT := 0.015
const STEP := PredictedBody.STEP_SEC
## The same 2 mm ray tolerance as ground_plates_physics_test.
const RAY_LIMIT := 0.002
## Head-on walks through real monoliths would pass these stops without collision.
const STOPS := [
	{"name": "walk-face", "start": [7.2, 0], "end": [6.0, 0], "stop": 6559, "sprint": false},
	{"name": "sprint-face", "start": [7.2, 0], "end": [6.0, 0], "stop": 6559, "sprint": true},
	{"name": "negative-cell", "start": [-4, -2.2], "end": [-6, -2.2], "stop": -4941, "sprint": true},
]

var _player := Player.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _peak := 0.0
var _raised := 0


func _ready() -> void:
	if OS.get_cmdline_user_args().has("regional-stone"):
		OS.set_environment("WAR_REGION_STONE", "1")
	else:
		OS.unset_environment("WAR_REGION_STONE")
	await _prepare_crossing_world()
	var ok := _check()
	_player.free()
	get_tree().quit(0 if ok else 1)


func _check() -> bool:
	if not _pick_routes() or routes.size() != 576 or cracks.size() != 33:
		return _fail("incomplete route set, seed %d" % SEED)
	for point in cracks:
		var at := [point.x, point.y]
		routes.append({"name": "crack", "seed": SEED + routes.size(),
			"start": at, "end": at, "sprint": false, "jump": false})
	# Demo actor 1 with test bounds enlarged to cover the actual walks.
	var spec := PredictedBody.DEMO_ZONE_SPEC.merged({
		"min_x": -100000, "min_z": -100000, "max_x": 100000, "max_z": 100000,
		"radius_mm": 300, "collision_mode": "ruins_v1", "ruins": RuinCollision.load_layout(),
	}, true)
	_player.predicted = PredictedBody.new()
	if not _player.predicted.configure(spec):
		return _fail(_player.predicted.fault())
	_player.ground_height_provider = _world.walkable_height_at
	_player.underground_provider = _world.cave_protects
	_player.control_enabled = false
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	_world.add_child(_player)
	# Only the raised triangles. The surface test pins their collision to
	# the mesh's raw draw vertices. Other bodies could hide them from a ray.
	var ignored: Array[RID] = []
	for body: CollisionObject3D in _world.find_children("*", "CollisionObject3D", true, false):
		if body.name != WorldGen.GROUND_PLATES_BODY:
			ignored.append(body.get_rid())
	_ray.exclude = ignored

	var paths := routes + STOPS
	var rows: Array[Dictionary] = []
	var ticks := 0
	for on in [true, false]:
		if not on:
			_world.set_ground_plates_enabled(false)
		for index in paths.size():
			var row := _predict(paths[index], on)
			if row.is_empty():
				return false
			if on:
				rows.append(row)
				ticks += row.positions.size()
			elif row != rows[index]:
				return _fail("%s: overlay changed the prediction" % row.name)
			else:
				# The zone compares fixed ticks. Display interpolation is local.
				rows[index].erase("display")
	if _raised == 0:
		return _fail("no predicted steps touched the raised ground")
	_world.set_ground_plates_enabled(true)
	if not _dressed_lip():
		return false
	var path := OS.get_environment("WAR_STONE_ROUTES")
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		if not file:
			return _fail("cannot write " + path)
		if not file.store_string(JSON.stringify(rows, "", true, true)):
			return _fail("incomplete write to " + path)
		file.close()
	print("TEST PASS: %d routes + %d ruin stops, %d ticks each setting, XZ delta 0 mm, %d on stone, max Y error %.4f mm" %
		[routes.size(), STOPS.size(), ticks, _raised, _peak * 1000.0])
	return true


## Bind a single clothed character for a walk and a hop over the first lip.
## The height of the predicted root alone cannot catch a stale shoe solve.
func _dressed_lip() -> bool:
	_player.enable_step(_world.ground_plates_step_height(), _world.sole_support)
	_player.set_character(CharacterFactory.load_recipe("res://recipes/wanderer.json"))
	var shoes := SoleProbe.new(_player, _world)
	var walked := false
	for route in routes:
		if route.sprint or route.name != ("jump" if walked else "lip-up"):
			continue
		if _predict(route, true, shoes).is_empty():
			return false
		if walked:
			return true
		walked = true
	return _fail("missing lip walk or hop")


func _predict(route: Dictionary, on: bool, shoes: SoleProbe = null) -> Dictionary:
	var start := Vector2(route.start[0], route.start[1])
	var travel := Vector2(route.end[0], route.end[1]) - start
	var stride := STEP * (4.0 if route.sprint else 2.0)
	var moving := ceili(travel.length() / stride)
	var here := {"x": roundi(start.x * 1000), "y": 0, "z": roundi(start.y * 1000)}
	var label := "%s seed=%d" % [route.name, route.get("seed", WorldGen.WORLD_SEED)]
	var row := {"name": label, "route": route, "initial": here, "moving": moving, "positions": [], "display": []}
	var sender := ZoneMovement.new()
	var transport := Movement.Transport.new()
	var body := _player.predicted
	body.reset()
	var contacts := 0
	var worst := 0.0
	if shoes != null:
		_player.global_position = Vector3(start.x, _height(start), start.y)
		_player.face_toward(Vector3(route.end[0], 0, route.end[1]))
	var hop: bool = route.get("jump", false)
	var landed := false
	# All fixed traces hop from rest. In the extra clothed pass, take off
	# later so the foot lands on the lip (1.15 m before the end). A hop lasts
	# 22 zone ticks and the display trails by one tick.
	var launch := roundi((travel.length() - 1.15) / stride) - 21 if hop and shoes != null else 0
	for tick in moving + (30 if hop else 14):
		if hop and tick == launch:
			_player.start_hop()
		# Return the previous prediction as an immediate ACK. Go independently
		# checks every such position against World.Step, without resetting it.
		var ack := here.merged({"tick": tick, "applied_sequence": tick})
		sender.acknowledge(ack)
		sender.queue(travel.normalized() if tick < moving else Vector2.ZERO, tick < moving and route.sprint)
		sender.pump(transport, tick * ZoneMovement.INTERVAL_USEC)
		var sent := sender.take_sent()
		if sent.size() != 1:
			return _bad_walk(label, tick, "no sent input")
		if tick == 0:
			row.sample = sent[0].sample
		body.advance(ack, sent, STEP)
		if not body.is_active():
			return _bad_walk(label, tick, "%s from %s" % [body.fault(), here])
		var at := body.predicted_position()
		var airborne := _player._hop_height > 0.0
		_player._physics_process(STEP / 2)
		_player._physics_process(STEP / 2)
		_player.apply_predicted()
		if hop and tick == launch and _player._hop_height <= 0.0:
			return _bad_walk(label, tick, "hop never left the ground")
		var displayed := _player.global_position
		var landing := airborne and _player._hop_height == 0.0
		landed = landed or landing
		# The displayed tick is interpolated and clipped at ruin corners.
		var drawn := body.display_position()
		if displayed.x != drawn.x or displayed.z != drawn.z or at.y != 0.0:
			return _bad_walk(label, tick, "ground or hop moved the planar prediction")
		row.display.append(Vector2(displayed.x, displayed.z))
		if shoes != null:
			var gaps := shoes.clearances()
			for side in 2:
				# A swinging shoe can clear the top, but must never enter it.
				var planted := _player._hop_height == 0.0 and _player._walk_locomotion._lift[side] == 0.0
				var error := absf(gaps[side]) if planted else -gaps[side]
				if not is_finite(error) or error > SOLE_LIMIT:
					return _bad_walk(label, tick, "shoe %d gap %.3f mm" % [side, gaps[side] * 1000.0])
				worst = maxf(worst, error)
				if planted:
					contacts += 1
			if landing:
				var lip := start + travel - travel.normalized() * 1.15
				var miss := Vector2(displayed.x, displayed.z).distance_to(lip)
				if miss > stride or minf(gaps.x, gaps.y) > SOLE_LIMIT:
					return _bad_walk(label, tick, "no shoe contact at lip (miss %.3f m)" % miss)
				print("Landing %s, %.3f mm from lip, shoe gaps %s m" % [label, miss * 1000.0, gaps])
		elif not _on_ground(displayed, on):
			return _bad_walk(label, tick, "height at %s (max error %.3f mm)" % [displayed, _peak * 1000.0])
		here = {"x": roundi(at.x * 1000), "y": 0, "z": roundi(at.z * 1000)}
		row.positions.append(here)
	if hop != landed or _player._hop_height != 0.0 or (route.has("stop") and here.x != route.stop):
		return _bad_walk(label, moving, "missed landing or ruin stop at %s" % here)
	if shoes != null:
		if not contacts:
			return _bad_walk(label, moving, "no planted foot")
		print("Predicted %s, %d planted shoes, max error %.4f mm" % [label, contacts, worst * 1000.0])
	return row


func _on_ground(at: Vector3, on: bool) -> bool:
	var expected := _world.surface_height_at(at.x, at.z)
	if on:
		_ray.from = Vector3(at.x, expected + 1.0, at.z)
		_ray.to = Vector3(at.x, expected - 300.0, at.z)
		var hit := _world.get_world_3d().direct_space_state.intersect_ray(_ray)
		if not hit.is_empty():
			expected = hit.position.y
			_raised += 1
	_peak = maxf(_peak, absf(at.y - _player._hop_height - expected))
	return _peak <= RAY_LIMIT


static func _bad_walk(label: String, tick: int, why: String) -> Dictionary:
	_fail("%s tick %d: %s" % [label, tick + 1, why])
	return {}


static func _fail(why: String) -> bool:
	print("TEST FAIL: prediction ", why)
	return false
