extends DelayedBootScenario
## The wanderer cannot leave the world on foot (#1991). The ground is a square with
## nothing beyond it, so running outward used to end in a fall and a respawn.
##
## Eight real wanderers sprint and jump outward, one at each side and each corner, with
## the edge the booted game gave its own wanderer. Every one must come up to the edge,
## be told why the way is closed exactly once, and still stand on the ground.
##
## Run: godot --headless --path client res://tests/world_edge_test.tscn

const START_TICK := 40
const RUN_TICKS := 420
const JUMP_EVERY := 45
## Ticks without a jump at the end, so that everyone has to be standing.
const LANDING_TICKS := 90
## How far inside the edge each run begins, metres.
const RUN_UP := 20.0
## How close to the stop a wanderer has to come for its run to count, metres.
const ARRIVED := 2.5

var _runners: Array[Player] = []
var _goals: Array[Vector3] = []
var _told: Array[int] = []
var _fell := ""
var _crossed := ""


func _ready() -> void:
	_boot("user://world_edge_boot_probe.json")


func _physics_process(_delta: float) -> void:
	if not _advance():
		return
	if _ticks < START_TICK:
		return
	if _ticks == START_TICK:
		_line_up()
		return
	var run := _ticks - START_TICK
	_watch_the_edge()
	if run % JUMP_EVERY == 0 and run < RUN_TICKS - LANDING_TICKS:
		Input.action_press("jump")
	elif run % JUMP_EVERY == 2:
		Input.action_release("jump")
	if run < RUN_TICKS and _fell.is_empty() and _crossed.is_empty():
		return
	for action: String in ["move_forward", "sprint", "jump"]:
		Input.action_release(action)
	_judge()


func _line_up() -> void:
	var wanderer := _main.get_node_or_null("Wanderer") as Player
	var world := _main.get_node_or_null("World") as WorldGen
	if wanderer == null or world == null:
		_fail("the booted game has no wanderer or no world")
		return
	if not is_equal_approx(wanderer.world_half_extent, WorldGen.SIZE / 2.0):
		_fail("the wanderer thinks the world ends at %.1f m" % wanderer.world_half_extent)
		return
	wanderer.control_enabled = false
	var stop := wanderer.world_half_extent - Player.EDGE_STOP
	for x: int in [-1, 0, 1]:
		for z: int in [-1, 0, 1]:
			if x == 0 and z == 0:
				continue
			var outward := Vector3(x, 0, z)
			var at := outward * (stop - RUN_UP)
			at.y = world.walkable_height_at(at.x, at.z) + 0.5
			var runner := Player.new()
			runner.collision_layer = 0
			runner.spawn_point = at
			runner.position = at
			runner.ground_height_provider = wanderer.ground_height_provider
			runner.underground_provider = wanderer.underground_provider
			runner.world_half_extent = wanderer.world_half_extent
			_main.add_child(runner)
			runner.control_enabled = true
			runner.face_toward(at + outward * 100.0)
			var index := _runners.size()
			runner.edge_reached.connect(func() -> void: _told[index] += 1)
			runner.respawned.connect(func() -> void: _fell = "%s" % outward)
			_runners.append(runner)
			_goals.append(outward)
			_told.append(0)
	Input.action_press("move_forward")
	Input.action_press("sprint")


## Looks on every tick, so that crossing the edge and coming back counts too.
func _watch_the_edge() -> void:
	for i: int in _runners.size():
		var at := _runners[i].global_position
		var stop := _runners[i].world_half_extent - Player.EDGE_STOP
		if maxf(absf(at.x), absf(at.z)) > stop + 0.1 and _crossed.is_empty():
			_crossed = "%s got past the edge, to %s" % [_goals[i], at]


func _judge() -> void:
	if not _fell.is_empty():
		_fail("the wanderer running towards %s fell out of the world" % _fell)
		return
	if not _crossed.is_empty():
		_fail("the wanderer running towards %s" % _crossed)
		return
	var closest := INF
	for i: int in _runners.size():
		var at := _runners[i].global_position
		var stop := _runners[i].world_half_extent - Player.EDGE_STOP
		for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
			if _goals[i][axis] != 0.0 and stop - absf(at[axis]) > ARRIVED:
				_fail("the wanderer running towards %s never came near the edge: %s" % [_goals[i], at])
				return
		if not _runners[i].is_on_floor():
			_fail("the wanderer running towards %s is not standing on the ground, at %s" % [_goals[i], at])
			return
		if _told[i] != 1:
			_fail("the wanderer running towards %s was told %d times" % [_goals[i], _told[i]])
			return
		closest = minf(closest, _runners[i].world_half_extent - maxf(absf(at.x), absf(at.z)))
	_finish("8 runs held, nearest %.2f m from the edge" % closest)
