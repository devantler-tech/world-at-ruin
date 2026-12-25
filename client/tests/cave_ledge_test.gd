extends DelayedBootScenario
## Nobody gets stuck at the ledge in the starter cave (#1996). `starter_cave_test`
## walks one line down the middle, and that line passed while a few degrees to the
## side the same ledge still stopped players.
##
## Several real bodies leave the waking spot together, each a little to the side or
## in a slightly different direction, holding forward and never jumping. A body has
## passed when it stands on the floor beyond the ledge: one that falls under the world
## moves forward too. Not covered: from the middle, 15 degrees and more towards the
## negative side can still stop at steep rock.
##
## One more body walks towards the outside of the same rock. The slope limit holds
## there too, and at 65 degrees that body climbs 11 m onto the roof of the cave.
##
## Run: godot --headless --path client res://tests/cave_ledge_test.tscn

const START_TICK := 40
const LEDGE_TICKS := 240
const OUTSIDE_TICKS := 480
## How far the tunnel has to be walked to be past the ledge, metres. It lies about 7 m in.
const PAST := 9.0
## How far below the waking point the cave floor lies at most, metres.
const FLOOR_BELOW := 1.5
const TURNS: Array[float] = [-12.5, -10.0, -5.0, 0.0, 5.0, 10.0, 15.0]
const SIDES: Array[float] = [-0.5, 0.0, 0.5]
## Where the outside walk starts, seen from the middle between the waking spot and the mouth.
const OUTSIDE_FROM := Vector2(38.0, 6.0)
const OUTSIDE_DIRECTION := 80.0
## A step up onto the low rocks around the cave is fine, metres above the ground.
const OUTSIDE_CLIMB := 4.0
## The outside walk gets this high at least, or it never reached the rock.
const OUTSIDE_REACHED := 2.0

var _walkers: Dictionary[String, Player] = {}
var _from := Vector3.ZERO
var _ahead := Vector3.ZERO
var _climber: Player
var _climbed := 0.0
var _world: WorldGen
var _fell: PackedStringArray = []


func _ready() -> void:
	_boot("user://cave_ledge_boot_probe.json")


func _physics_process(_delta: float) -> void:
	if not _advance() or _ticks < START_TICK:
		return
	if _ticks == START_TICK:
		_set_out()
		return
	for walk: String in _walkers.keys():
		var walker := _walkers[walk]
		if walker.is_on_floor() and walker.global_position.y > _from.y - FLOOR_BELOW \
				and (walker.global_position - _from).dot(_ahead) > PAST:
			walker.queue_free()
			_walkers.erase(walk)
	var at := _climber.global_position
	_climbed = maxf(_climbed, at.y - _world.walkable_height_at(at.x, at.z))
	if _climbed > OUTSIDE_CLIMB:
		_fail("a player can climb onto the cave from outside, at %s" % at.snapped(Vector3.ONE * 0.1))
		return
	var patience := OUTSIDE_TICKS if _walkers.is_empty() else LEDGE_TICKS
	if _fell.is_empty() and _ticks < START_TICK + patience:
		return
	Input.action_release("move_forward")
	if not _fell.is_empty():
		_fail("fell out of the world: " + "; ".join(_fell))
		return
	if _walkers.is_empty():
		if _climbed < OUTSIDE_REACHED:
			_fail("the outside walk only got %.1f m high, so it never reached the cave's rock" % _climbed)
			return
		_finish("%d walks passed the ledge, and the outside walk got %.1f m high" % [TURNS.size() * SIDES.size(), _climbed])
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
	# He stands where the walkers start, and would push them off their line.
	wanderer.collision_layer = 0
	_world = world
	_from = world.cave_spawn_point()
	var bend: Vector3 = world.cave_to_world() * (CaveSystemGen.layout(WorldGen.CAVE_SEED)["path"][2] as Vector3)
	_ahead = ((bend - _from) * Vector3(1, 0, 1)).normalized()
	for side in SIDES:
		for turn in TURNS:
			var walk := "%.1f m aside, %.1f degrees" % [side, turn]
			_walkers[walk] = _walker(wanderer, walk, _from + _ahead.cross(Vector3.UP) * side,
				_ahead.rotated(Vector3.UP, deg_to_rad(turn)))
	var out := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(OUTSIDE_DIRECTION))
	var mouth: Vector3 = world.cave_to_world() * (CaveSystemGen.layout(WorldGen.CAVE_SEED)["mouth"] as Vector3)
	var start := (_from + mouth) * 0.5 + out * OUTSIDE_FROM.x + out.cross(Vector3.UP) * OUTSIDE_FROM.y
	start.y = world.walkable_height_at(start.x, start.z) + 0.3
	_climber = _walker(wanderer, "outside", start, -out)
	Input.action_press("move_forward")


func _walker(wanderer: Player, walk: String, at: Vector3, way: Vector3) -> Player:
	var walker := Player.new()
	walker.underground_provider = wanderer.underground_provider
	walker.ground_height_provider = wanderer.ground_height_provider
	walker.position = at
	walker.spawn_point = at
	walker.collision_layer = 0
	_main.add_child(walker)
	walker.face_toward(at + way * 20.0)
	walker.control_enabled = true
	walker.respawned.connect(func() -> void: _fell.append(walk))
	return walker
