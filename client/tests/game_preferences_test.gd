extends Node
## A disposable settings document only. No scene boot or player saves.

var _path := "user://settings_probe_%d.json" % OS.get_process_id()
var _errors := PackedStringArray()


func _ready() -> void:
	var bus := AudioServer.get_bus_count()
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus, "Probe")
	var prefs := GamePreferences.new(_path)
	_cleanup()
	var defaults := prefs.values.duplicate(true)
	_check(prefs.read() != "" and prefs.values == defaults and not FileAccess.file_exists(_path), "missing file")
	_check(defaults.volumes.get("Master") == 100 and defaults.volumes.get("Probe") == 100, "volume defaults")
	prefs.values.merge({"quality": 0, "fullscreen": true, "fps": 120, "fov": 90, "speed": 25,
		"invert": true, "text": 130, "contrast": true, "reduced_motion": true,
		"bindings": {"move_forward:1": KEY_G, "jump:pad": JOY_BUTTON_DPAD_RIGHT}}, true)
	prefs.values.volumes.Probe = 0
	prefs.values.volumes.Master = 40
	_check(prefs.save() == "", "first save")
	var reload := GamePreferences.new(_path)
	_check(reload.read() == "" and reload.values == prefs.values, "incomplete round trip")
	var good := FileAccess.get_file_as_string(_path)
	var raw: Dictionary = JSON.parse_string(good)
	_check(raw.version == 1, "version not written")
	_invalid_fields(raw, defaults)
	_protected_files(prefs, good, defaults)
	_repair(good, defaults)
	_boundaries(defaults)
	_cleanup()
	AudioServer.remove_bus(bus)
	if _errors.is_empty():
		print("TEST PASS — independent settings, all choices, reset and recovery")
	else:
		push_error("TEST FAIL — " + ", ".join(_errors))
	get_tree().quit(0 if _errors.is_empty() else 1)


func _invalid_fields(raw: Dictionary, defaults: Dictionary) -> void:
	var prefs := GamePreferences.new(_path)
	var cases := {"version": true, "quality": -1, "fps": 75, "speed": 201, "fov": 65.5, "text": 99,
		"fullscreen": 1, "invert": "false", "volumes": {"Master": 101, "Probe": 20},
		"contrast": [], "reduced_motion": null, "bindings": {"jump:0": KEY_W}, "unknown": 1}
	for field: String in cases:
		var invalid := raw.duplicate(true)
		invalid[field] = cases[field]
		var payload := JSON.stringify(invalid)
		_seed(payload)
		_check(prefs.read() != "" and prefs.values == defaults, "partial load of " + field)
		_check(FileAccess.get_file_as_string(_path) == payload, "changed invalid " + field)
	_seed("[]")
	_check(prefs.read() != "" and prefs.values == defaults, "wrong JSON root")


func _protected_files(prefs: GamePreferences, good: String, defaults: Dictionary) -> void:
	var newer := '{"version": 2, "future": true}'
	_seed(newer)
	_check(prefs.save() != "", "overwrote a concurrent edit")
	_check(prefs.read() != "" and prefs.values == defaults, "loaded newer settings")
	prefs.reset()
	_check(prefs.save() != "" and FileAccess.get_file_as_string(_path) == newer, "replaced a future version")
	_seed(good)
	_check(prefs.read() == "", "valid settings stayed blocked")
	_access(false)
	_check(prefs.save() != "", "replaced a file that became read-only")
	_check(prefs.read() != "" and prefs.values == defaults and prefs.save() != "", "read-only recovery")
	_access(true)
	_check(FileAccess.get_file_as_string(_path) == good, "read-only bytes changed")
	var invalid := GamePreferences.new("user://settings_probe/../other.json")
	_check(invalid.read() != "" and invalid.save() != "", "accepted path traversal")
	var before := GamePreferences.new(_path)
	_check(before.read() == "", "could not read before stale save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_path))
	_check(before.save() != "" and not FileAccess.file_exists(_path), "resurrected a removed file")


func _repair(good: String, defaults: Dictionary) -> void:
	var prefs := GamePreferences.new(_path)
	var broken := good.left(18)
	_seed(broken)
	_check(prefs.read() != "" and prefs.values == defaults, "truncated settings")
	_check(FileAccess.get_file_as_string(_path) == broken, "damaged input changed before save")
	prefs.values.fov = 60
	_check(prefs.save() == "" and prefs.read() == "" and prefs.values.fov == 60, "repair did not survive reload")
	var kept := false
	for name in DirAccess.get_files_at("user://"):
		if name.begins_with(_path.get_file() + ".damaged-"):
			kept = FileAccess.get_file_as_string("user://" + name) == broken
	_check(kept, "missing or altered damaged backup")
	var stale := GamePreferences.new(_path)
	_check(stale.read() == "", "no readable repair")
	prefs.reset()
	_check(prefs.save() == "" and prefs.read() == "" and prefs.values == defaults, "reset did not persist")
	_check(stale.save() != "" and prefs.read() == "" and prefs.values == defaults, "stale settings won")


func _boundaries(defaults: Dictionary) -> void:
	var prefs := GamePreferences.new(_path)
	_seed("")
	_check(prefs.read() != "" and prefs.values == defaults and prefs.save() == "", "empty file recovery")
	var over := " ".repeat(GamePreferences.MAX_BYTES + 1)
	_seed(over)
	_check(prefs.read() != "" and prefs.values == defaults and prefs.save() != "", "oversized settings")
	_check(FileAccess.get_file_as_string(_path) == over, "overwrote a partial read")


func _seed(text: String) -> void:
	var file := FileAccess.open(_path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _access(writable: bool) -> void:
	var error: Error
	if OS.get_name() == "Windows":
		error = FileAccess.set_read_only_attribute(_path, not writable)
	else:
		var read := FileAccess.UNIX_READ_OWNER
		error = FileAccess.set_unix_permissions(_path, read | FileAccess.UNIX_WRITE_OWNER if writable else read)
	_check(error == OK, "could not set file permissions")


func _cleanup() -> void:
	for name in DirAccess.get_files_at("user://"):
		if name == _path.get_file() or name.begins_with(_path.get_file() + ".damaged-"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://" + name))


func _check(condition: bool, why: String) -> void:
	if not condition:
		_errors.append(why)
