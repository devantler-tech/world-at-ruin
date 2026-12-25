extends DelayedBootScenario
## Regression test for the starter cave system in the open world (issue #24,
## WoW-style redirect): the wanderer wakes UNDERGROUND in a real system.
##  1. The spawn is inside the system's protected footprint (the anti-embed
##     net stands down there) with solid floor below and ceiling above.
##  2. The wanderer stays put for 40 physics ticks — the unstick net must
##     not eject him from below the heightfield (the v0.1.5 net exemption).
##  3. The spine is walkable: consecutive path waypoints see each other
##     (no collapsed tunnel), and the mouth opens to the sky at grade.
##  4. The wanderer wakes, and wakes again after a fall, looking along the way out
##     and can walk that way; attuning the shrine turns later waking to the shrine.
##  5. The real body then walks from the spawn along the spine to the mouth and out,
##     holding forward and never jumping. `cave_connectivity_test` only routes a
##     capsule over a grid, so it passed while a ledge stopped every player (#1992).
##
## Run: godot --headless --path client res://tests/starter_cave_test.tscn

const ASSERT_TICK := 40
## Open space a waking wanderer needs in front of them, metres.
const MIN_CLEAR_VIEW := 6.0
## Physics ticks the whole walk out may take: about 45 m at 6 m/s, twice over.
const WALK_TICKS := 900
## How close counts as having reached a point on the way out, metres.
const WALK_REACH := 1.5
## How far above the waking spot open air is at least, metres.
const MIN_CLIMB := 2.0

var _spawn := Vector3.ZERO
var _way_out: Array[Vector3] = []
var _summary := ""
var _fell := false


func _ready() -> void:
	_boot("user://starter_cave_boot_probe.json")


func _physics_process(_delta: float) -> void:
	if not _advance():
		return
	var world := _main.get_node_or_null("World") as WorldGen
	var player := _main.get_node_or_null("Wanderer") as Player
	if not _nodes_ready(world != null and player != null, "main scene did not build a World and Wanderer"):
		return
	if _ticks == 1:
		_spawn = player.global_position
	if _ticks > ASSERT_TICK:
		_walk_out(player)
		return
	if _ticks != ASSERT_TICK:
		return

	var spawn := world.cave_spawn_point()
	if not world.cave_protects(spawn.x, spawn.z):
		_fail("spawn is outside the cave's protected footprint: %s" % spawn)
		return

	var space := get_viewport().find_world_3d().direct_space_state
	var floor_hit := _ray(space, spawn, spawn + Vector3.DOWN * 4.0)
	if floor_hit.is_empty():
		_fail("no cave floor under the spawn")
		return
	if _ray(space, spawn, spawn + Vector3.UP * 15.0).is_empty():
		_fail("no ceiling above the spawn — the chamber is not enclosed")
		return

	if player.global_position.distance_to(_spawn) > 2.0:
		_fail("wanderer moved from spawn %s to %s — ejected from the cave?" % [_spawn, player.global_position])
		return

	# Spine walkability: each consecutive pair of waypoints sees the other.
	var lay := CaveSystemGen.layout(WorldGen.CAVE_SEED)
	var to_world := world.cave_to_world()
	var path: Array = lay["path"]
	var floors: PackedFloat32Array = lay["floors"]
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		var wa := to_world * Vector3(a.x, floors[i] + 1.3, a.z)
		var wb := to_world * Vector3(b.x, floors[i + 1] + 1.3, b.z)
		var hit := _ray(space, wa, wb)
		if not hit.is_empty():
			_fail("tunnel %d is blocked at %s" % [i, hit["position"]])
			return

	var problem := _waking_problem(space, world, player, to_world * path[2])
	if problem != "":
		_fail(problem)
		return

	# The mouth opens at grade. The hull may roof the walk-out as a rock
	# porch, so measure at WALKING height: the doorway must be clear straight
	# out, and the ground under the porch must sit near mouth level.
	var mouth_world: Vector3 = to_world * (lay["mouth"] as Vector3)
	var out_dir := (to_world.basis * Vector3.RIGHT).normalized()
	var head := mouth_world + Vector3(0, 1.2, 0)
	var out_hit := _ray(space, head, head + out_dir * 8.0)
	if not out_hit.is_empty():
		_fail("the doorway is blocked walking out at %s" % out_hit["position"])
		return
	var probe := mouth_world + out_dir * 4.0
	var ground_hit := _ray(space, probe + Vector3(0, 1.7, 0), probe + Vector3(0, -8, 0))
	if ground_hit.is_empty():
		_fail("no ground outside the mouth")
		return
	var step := absf((ground_hit["position"] as Vector3).y - mouth_world.y)
	if step > 2.5:
		_fail("mouth is a %.2f m cliff above the ground outside" % step)
		return

	_summary = "spawn %s, mouth %s, outside step %.2f" % [spawn, mouth_world, step]
	for i: int in [2, 1, 0]:
		_way_out.append(to_world * (path[i] as Vector3))
	_way_out.append(mouth_world + out_dir * 6.0)
	player.global_position = spawn
	player.velocity = Vector3.ZERO
	player.control_enabled = true
	player.respawned.connect(func() -> void: _fell = true)
	Input.action_press("move_forward")


func _walk_out(player: Player) -> void:
	if _fell:
		Input.action_release("move_forward")
		_fail("the wanderer fell out of the world on the way out, before %s" % _way_out[0])
		return
	var to_next := _way_out[0] - player.global_position
	to_next.y = 0.0
	# Arriving means standing there, above the chamber floor. A body falling under the
	# world also passes every point on the map.
	if to_next.length() < WALK_REACH and player.is_on_floor() \
			and player.global_position.y > _spawn.y - WALK_REACH:
		_way_out.pop_front()
		if _way_out.is_empty():
			Input.action_release("move_forward")
			if player.global_position.y < _spawn.y + MIN_CLIMB:
				_fail("the walk out ended underground, at %s" % player.global_position)
				return
			_finish("%s, walked out in %d ticks" % [_summary, _ticks - ASSERT_TICK])
		return
	if _ticks - ASSERT_TICK > WALK_TICKS:
		Input.action_release("move_forward")
		_fail("the wanderer cannot walk out without jumping: stuck at %s, %.1f m from %s"
			% [player.global_position, to_next.length(), _way_out[0]])
		return
	player.face_toward(_way_out[0])


func _waking_problem(space: PhysicsDirectSpaceState3D, world: WorldGen, player: Player,
		bend: Vector3) -> String:
	var eye := world.cave_spawn_point() + Vector3.UP * 0.6
	var way_out := bend - eye
	way_out.y = 0.0
	for waking: String in ["first waking", "waking after a fall"]:
		if player.aim_forward().dot(way_out.normalized()) < 0.999:
			return "%s does not look along the way out" % waking
		if not _ray(space, eye, eye + player.aim_forward() * MIN_CLEAR_VIEW).is_empty():
			return "%s looks at a wall less than %.0f m away" % [waking, MIN_CLEAR_VIEW]
		player.face_toward(player.global_position - way_out)
		player.respawn()
	player.set_respawn_point(world.shrine_respawn_point())
	player.respawn()
	var to_shrine := -player.global_position
	to_shrine.y = 0.0
	if player.aim_forward().dot(to_shrine.normalized()) < 0.999:
		return "waking at the attuned shrine does not look at the shrine"
	return ""


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
