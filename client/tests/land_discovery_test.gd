extends DelayedBootScenario
## Every region of the Reach is named the first time a player walks into it, with
## how many there are (#2008), and what was found is saved.
##
## The game starts three times: with nothing found, with one region found, and with
## all of them. Each time the test visits every region twice, with the home region in
## between, and reads the message. Not covered: how the message looks.
##
## Run: godot --headless --path client res://tests/land_discovery_test.tscn

const LEDGER := "res://tests/data/shipped_lands.txt"
const HOME := &"ashflats"
const START_TICK := 40
## Ticks between two steps, enough for the game to notice and save.
const STEP := 6
const IMPORTANT := "Something the player must read"

var _world: WorldGen
var _player: Player
var _hud: Hud
var _places := {}
var _stops: Array[Dictionary] = []
var _known: Array = []
var _starts := 0
var _placed_at := -1


func _ready() -> void:
	var ledger := LedgerTestSupport.mappings(LEDGER)
	if ledger.is_empty() or ledger.size() != SaveVault.KNOWN_LANDS.size():
		_fail("shipped_lands.txt and SaveVault.KNOWN_LANDS list different regions")
		return
	for id: String in ledger:
		if String(SaveVault.KNOWN_LANDS.get(id, "")) != ledger[id]:
			_fail("the saved id '%s' no longer means the region '%s'" % [id, ledger[id]])
			return
	for region in GroundRegions.REGIONS:
		var land: StringName = region[&"name"]
		if land != HOME and SaveVault.KNOWN_LANDS.find_key(land) == null:
			_fail("nobody can find the region '%s'" % land)
			return
	_boot("user://land_discovery_boot_probe.json")


func _physics_process(_delta: float) -> void:
	# The game observes arrivals in _process. During a slow boot all six
	# physics ticks can run in the same frame as the move. Count the wait
	# once the game has had a chance to observe the new position.
	if _placed_at == Engine.get_process_frames():
		return
	if not _advance() or _ticks < START_TICK or (_ticks - START_TICK) % STEP != 0:
		return
	var step := (_ticks - START_TICK) / STEP
	if step == 0:
		_plan()
	elif step <= _stops.size() * 2:
		var stop := _stops[(step - 1) / 2]
		if step % 2 == 1:
			_go_to(stop)
		elif _message() != stop["says"]:
			_fail("start %d, %s said '%s', want '%s'" % [_starts, stop["at"], _message(), stop["says"]])
	elif not _stops.is_empty():
		_next_start()


## The stops of this start and what the game has to say at each.
func _plan() -> void:
	_starts += 1
	_world = _main.get_node_or_null("World") as WorldGen
	_player = _main.get_node_or_null("Wanderer") as Player
	_hud = _main.get_node_or_null("Hud") as Hud
	if _world == null or _player == null or _hud == null:
		_fail("the game has no world, no wanderer or no message line")
		return
	_player.control_enabled = false
	if _hud.land_title.off_centre() > 1.0:
		_fail("the name of a land is %.0f pixels away from the middle of the screen" % _hud.land_title.off_centre())
		return
	if "lands found" in _message():
		_fail("a region was named in the cave: '%s'" % _message())
		return
	_find_places()
	var total := GroundRegions.REGIONS.size()
	if _places.size() != total:
		_fail("only %d of %d regions can be reached: %s" % [_places.size(), total, _places])
		return
	var found := 1 + _known.size()
	_stops.append({"at": _places[HOME], "says": "" if found == total else _named(HOME, found)})
	for land: StringName in _places:
		if land == HOME:
			continue
		var says := ""
		if SaveVault.KNOWN_LANDS.find_key(land) not in _known:
			found += 1
			says = _named(land, found)
			# A region never hides a message that is still showing.
			_stops.append({"at": _places[land], "says": IMPORTANT, "first": IMPORTANT})
		_stops.append({"at": _places[land], "says": says})
		_stops.append({"at": _places[HOME], "says": ""})
		_stops.append({"at": _places[land], "says": ""})


func _named(land: StringName, found: int) -> String:
	return "%s. %d of %d lands found." % [String(land).to_upper(), found, GroundRegions.REGIONS.size()]


func _find_places() -> void:
	_places.clear()
	for x in range(-100, 101, 4):
		for z in range(-100, 101, 4):
			var land := _world.region_name_at(x, z)
			if not _places.has(land) and _well_inside(land, x, z):
				_places[land] = Vector2(x, z)


## Away from the border, so a body that slides a little stays in the region.
func _well_inside(land: StringName, x: float, z: float) -> bool:
	for side: Vector2 in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
		if _world.region_name_at(x + side.x, z + side.y) != land or _world.cave_protects(x + side.x, z + side.y):
			return false
	return true


func _go_to(stop: Dictionary) -> void:
	_placed_at = Engine.get_process_frames()
	# What was said before has faded, unless this stop is about hiding a message.
	_hud.land_title.queue_free()
	_hud.land_title = LandTitle.new()
	_hud.add_child(_hud.land_title)
	_hud.toast(stop.get("first", ""))
	if not stop.has("first"):
		(_hud.get("_toast_tween") as Tween).kill()
	var at: Vector2 = stop["at"]
	_player.global_position = Vector3(at.x, _world.walkable_height_at(at.x, at.y) + 0.3, at.y)
	_player.velocity = Vector3.ZERO


func _message() -> String:
	var message := (_hud.get("_toast") as Label).text
	return _hud.land_title.said() if message.is_empty() else message


## Starts the game again with one region saved, then with all that was saved.
func _next_start() -> void:
	var vault: Variant = SaveVault.load_saved()
	var saved: Array = vault.get("discoveries", []) if vault is Dictionary else []
	for id: String in SaveVault.KNOWN_LANDS:
		if id not in saved:
			_fail("start %d: '%s' was found but not saved: %s" % [_starts, id, saved])
			return
	if _starts == 3:
		_finish("all %d regions are named once, saved, and stay found after a restart" % GroundRegions.REGIONS.size())
		return
	_known = SaveVault.KNOWN_LANDS.keys()
	if _starts == 1:
		_known = ["land_rustmoor"]
		vault["discoveries"] = saved.filter(func(id: String) -> bool: return id in _known or id not in SaveVault.KNOWN_LANDS)
	_restart(JSON.stringify(vault))


func _restart(vault: String) -> void:
	_stops.clear()
	_ticks = 0
	_main.free()
	if not _save.real_save_untouched():
		_fail("the session before touched the player's real save")
		return
	_main = _save.boot()
	if _main == null:
		_fail("save isolation did not take — refusing to boot into the real save")
		return
	var file := FileAccess.open(SaveVault.vault_path(), FileAccess.WRITE)
	file.store_string(vault)
	file.close()
	add_child(_main)
