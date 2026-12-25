extends DelayedBootScenario
## Every region of the Reach is named the first time a player walks into it, with
## how many there are (#2008), and what was found is saved.
##
## Covers: silence in the cave, the home region on the way out, each other region
## once, the save on disk, a second start that names nothing again, and the ledger
## of saved ids. Not covered: how the message looks.
##
## Run: godot --headless --path client res://tests/land_discovery_test.tscn

const LEDGER := "res://tests/data/shipped_lands.txt"
const START_TICK := 40
## Ticks between two steps, enough for the game to notice and save.
const STEP := 6

var _world: WorldGen
var _player: Player
var _stops: Array[Dictionary] = []
var _restarted := false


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
		if land != &"ashflats" and SaveVault.KNOWN_LANDS.find_key(land) == null:
			_fail("nobody can find the region '%s'" % land)
			return
	_boot("user://land_discovery_boot_probe.json")


func _physics_process(_delta: float) -> void:
	if not _advance() or _ticks < START_TICK or (_ticks - START_TICK) % STEP != 0:
		return
	var step := (_ticks - START_TICK) / STEP
	if step == 0:
		_plan()
		return
	if _stops.is_empty():
		return
	if step <= _stops.size() * 2:
		var stop := _stops[(step - 1) / 2]
		if step % 2 == 1:
			_label().text = ""
			var at: Vector2 = stop["at"]
			_player.global_position = Vector3(at.x, _world.walkable_height_at(at.x, at.y) + 0.3, at.y)
			_player.velocity = Vector3.ZERO
		elif _label().text != stop["says"]:
			_fail("%s said '%s', want '%s'" % [stop["at"], _label().text, stop["says"]])
		return
	_check_save()


## The stops to visit: the home region, then each other region twice.
func _plan() -> void:
	_world = _main.get_node_or_null("World") as WorldGen
	_player = _main.get_node_or_null("Wanderer") as Player
	if _world == null or _player == null or _label() == null:
		_fail("the game has no world, no wanderer or no message line")
		return
	_player.control_enabled = false
	if "lands found" in _label().text:
		_fail("a region was named in the cave: '%s'" % _label().text)
		return
	var places := {}
	for x in range(-100, 101, 4):
		for z in range(-100, 101, 4):
			var land := _world.region_name_at(x, z)
			if not places.has(land) and _well_inside(land, x, z):
				places[land] = Vector2(x, z)
	var total := GroundRegions.REGIONS.size()
	if places.size() != total:
		_fail("only %d of %d regions can be reached: %s" % [places.size(), total, places])
		return
	# After a restart all are known, so nothing is left to announce.
	_stops.append({"at": places[&"ashflats"], "says": "" if _restarted else "Ashflats. 1 of %d lands found." % total})
	var found := 1
	for land: StringName in places:
		if land == &"ashflats":
			continue
		found += 1
		var says := "" if _restarted else "%s. %d of %d lands found." % [String(land).capitalize(), found, total]
		_stops.append({"at": places[land], "says": says})
		_stops.append({"at": places[&"ashflats"], "says": ""})
		_stops.append({"at": places[land], "says": ""})


## Away from the border, so a body that slides a little stays in the region.
func _well_inside(land: StringName, x: float, z: float) -> bool:
	for side: Vector2 in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
		if _world.region_name_at(x + side.x, z + side.y) != land or _world.cave_protects(x + side.x, z + side.y):
			return false
	return true


func _check_save() -> void:
	var vault: Variant = SaveVault.load_saved()
	var saved: Array = vault.get("discoveries", []) if vault is Dictionary else []
	for id: String in SaveVault.KNOWN_LANDS:
		if id not in saved:
			_fail("'%s' was found but not saved: %s" % [id, saved])
			return
	if _restarted:
		_finish("all %d regions are named once, saved, and stay found after a restart" % GroundRegions.REGIONS.size())
		return
	_restart()


## Starts the game again with only what the first session saved.
func _restart() -> void:
	_restarted = true
	_stops.clear()
	_ticks = 0
	var vault := FileAccess.get_file_as_bytes(SaveVault.vault_path())
	_main.free()
	if not _save.real_save_untouched():
		_fail("the first session touched the player's real save")
		return
	_main = _save.boot()
	if _main == null:
		_fail("save isolation did not take — refusing to boot into the real save")
		return
	var file := FileAccess.open(SaveVault.vault_path(), FileAccess.WRITE)
	file.store_buffer(vault)
	file.close()
	add_child(_main)


func _label() -> Label:
	var hud := _main.get_node_or_null("Hud")
	return hud.get("_toast") as Label if hud != null else null
