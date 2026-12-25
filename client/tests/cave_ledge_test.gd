extends DelayedBootScenario
## Nobody gets stuck at the ledge in the starter cave (#1996). `starter_cave_test`
## walks one line down the middle, and that line passed while a few degrees to the
## side the same ledge still stopped players.
##
## Several real bodies leave the waking spot together, each a little to the side or
## in a slightly different direction, holding forward and never jumping. Further to
## the side the tunnel's rock wall stands in the way, and stopping there is right.
##
## Run: godot --headless --path client res://tests/cave_ledge_test.tscn

const START_TICK := 40
const TICKS := 240
## How far the tunnel has to be walked to be past the ledge, metres. It lies about 7 m in.
const PAST := 9.0
const TURNS: Array[float] = [-12.5, -10.0, -5.0, 0.0, 5.0, 10.0, 15.0]
const SIDES: Array[float] = [0.0, 0.5]

var _walkers: Dictionary[String, Player] = {}
var _from := Vector3.ZERO
var _ahead := Vector3.ZERO


func _ready() -> void:
	_boot("user://cave_ledge_boot_probe.json")


func _physics_process(_delta: float) -> void:
	if not _advance() or _ticks < START_TICK:
		return
	if _ticks == START_TICK:
		_set_out()
		return
	for walk: String in _walkers.keys():
		if (_walkers[walk].global_position - _from).dot(_ahead) > PAST:
			_walkers[walk].queue_free()
			_walkers.erase(walk)
	if not _walkers.is_empty() and _ticks < START_TICK + TICKS:
		return
	Input.action_release("move_forward")
	if _walkers.is_empty():
		_finish("%d walks passed the ledge" % (TURNS.size() * SIDES.size()))
		return
	var stuck: PackedStringArray = []
	for walk: String in _walkers:
		stuck.append("%s at %s" % [walk, _walkers[walk].global_position.snapped(Vector3.ONE * 0.1)])
	_fail("stopped at the ledge: " + "; ".join(stuck))


func _set_out() -> void:
	var world := _main.get_node_or_null("World") as WorldGen
	var wanderer := _main.get_node_or_null("Wanderer") as Player
	if world == null or wanderer == null:
		_fail("the game has no world or no wanderer to walk past the ledge")
		return
	wanderer.control_enabled = false
	_from = world.cave_spawn_point()
	var bend: Vector3 = world.cave_to_world() * (CaveSystemGen.layout(WorldGen.CAVE_SEED)["path"][2] as Vector3)
	_ahead = ((bend - _from) * Vector3(1, 0, 1)).normalized()
	for side in SIDES:
		for turn in TURNS:
			var walker := Player.new()
			walker.underground_provider = wanderer.underground_provider
			walker.ground_height_provider = wanderer.ground_height_provider
			walker.position = _from + _ahead.cross(Vector3.UP) * side
			walker.spawn_point = walker.position
			walker.collision_layer = 0
			_main.add_child(walker)
			walker.face_toward(walker.position + _ahead.rotated(Vector3.UP, deg_to_rad(turn)) * 20.0)
			walker.control_enabled = true
			_walkers["%.1f m aside, %.1f degrees" % [side, turn]] = walker
	Input.action_press("move_forward")
