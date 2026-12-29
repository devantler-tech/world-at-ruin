class_name GamePreferences
extends RefCounted
## Local controls, picture, audio and accessibility. Reading never creates
## or repairs a file. Only a deliberate change can replace damaged settings.

const PATH := "user://settings.json"
const VERSION := 1
const MAX_BYTES := 65536
const CHOICES := {"quality": [0, 1, 2], "fps": [0, 30, 60, 120], "text": [100, 115, 130]}
const RANGES := {"fov": [60, 90], "speed": [25, 200]}
const DAMAGED := "Settings are damaged. Using standard settings."
const UNAVAILABLE := "Settings are unavailable. Using standard settings for this session."
const READ_ONLY := "Settings are read-only. Using standard settings for this session."
const WRITE_FAILED := "Could not save settings. Changes apply for this session."
const CHANGED := "The settings file changed. Reopen the game to save changes."

var values: Dictionary
var bindings := GameBindings.new()
var _path: String
var _previous: Variant
var _damaged := false
var _blocked := false


func _init(path: String = PATH) -> void:
	_path = path
	reset()


func reset() -> void:
	values = _defaults()


func read() -> String:
	reset()
	_previous = null
	_damaged = false
	_blocked = true
	var problem := _access_problem()
	if not problem.is_empty():
		return problem
	if not FileAccess.file_exists(_path):
		_blocked = false
		return "No settings file yet. Using standard settings."
	_previous = _bytes(_path)
	if _previous == null:
		return UNAVAILABLE
	var parser := JSON.new()
	if parser.parse(_previous.get_string_from_utf8()) == OK and parser.data is Dictionary:
		var document: Dictionary = parser.data
		var version: Variant = document.get("version")
		if typeof(version) in [TYPE_INT, TYPE_FLOAT] and version > VERSION:
			return "Settings need a newer game. Using standard settings for this session."
		document.erase("version")
		if typeof(version) in [TYPE_INT, TYPE_FLOAT] and version == VERSION and _valid(document):
			values = document
			_blocked = false
			return ""
	_damaged = true
	_blocked = false
	return DAMAGED


func save() -> String:
	if _blocked or not _access_problem().is_empty():
		return WRITE_FAILED
	var document := values.duplicate(true)
	if not _valid(document):
		return "Those settings are not valid. Choose another value."
	document.version = VERSION
	var bytes := JSON.stringify(document, "  ").to_utf8_buffer()
	if bytes.size() > MAX_BYTES or not FileLock.acquire(_path):
		return WRITE_FAILED
	var result := _replace(bytes)
	FileLock.release(_path)
	return result


static func _defaults() -> Dictionary:
	var levels := {}
	for index in AudioServer.get_bus_count():
		levels[String(AudioServer.get_bus_name(index))] = 100
	return {"quality": 2, "fullscreen": false, "fps": 0, "fov": 70, "speed": 100,
		"invert": false, "text": 100, "contrast": false, "reduced_motion": false,
		"volumes": levels, "bindings": {}}


## JSON returns numbers as floats. Refuse fractional and out-of-range values
## before converting. A rejected document cannot leave half its choices live.
func _valid(document: Dictionary) -> bool:
	var standard := _defaults()
	if document.size() != standard.size() or not document.has_all(standard.keys()):
		return false
	for field: String in standard:
		if standard[field] is bool and document[field] is not bool:
			return false
	for field: String in CHOICES:
		var choices: Array = CHOICES[field]
		if not _whole(document[field], choices.front(), choices.back()) or int(document[field]) not in choices:
			return false
		document[field] = int(document[field])
	for field: String in RANGES:
		if not _whole(document[field], RANGES[field][0], RANGES[field][1]):
			return false
		document[field] = int(document[field])
	var levels: Variant = document.volumes
	if levels is not Dictionary or levels.size() != standard.volumes.size():
		return false
	for bus: String in standard.volumes:
		if not _whole(levels.get(bus), 0, 100):
			return false
		levels[bus] = int(levels[bus])
	if document.bindings is not Dictionary or not bindings.validate(document.bindings).is_empty():
		return false
	for id: String in document.bindings:
		document.bindings[id] = int(document.bindings[id])
	return true


static func _whole(value: Variant, low: int, high: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= low and value <= high and int(value) == value


func _access_problem() -> String:
	# Confine even test probes to settings files directly under user://.
	var name := _path.get_file()
	if _path != "user://" + name or not name.is_valid_filename() or "settings" not in name or not name.ends_with(".json"):
		return UNAVAILABLE
	var directory := DirAccess.open("user://")
	if directory == null or directory.dir_exists(name) or directory.is_link(name):
		return UNAVAILABLE
	# A rename can replace a read-only file in a writable directory.
	if directory.file_exists(name):
		if OS.has_feature("linux") or OS.has_feature("macos"):
			var write_bits := FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_WRITE_GROUP | FileAccess.UNIX_WRITE_OTHER
			if (FileAccess.get_unix_permissions(_path) & write_bits) == 0:
				return READ_ONLY
		var access := FileAccess.open(_path, FileAccess.READ_WRITE)
		if access == null:
			return READ_ONLY
		access.close()
	return ""


static func _bytes(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var bytes := file.get_buffer(MAX_BYTES + 1)
	var error := file.get_error()
	file.close()
	return bytes if bytes.size() <= MAX_BYTES and error in [OK, ERR_FILE_EOF] else null


func _unchanged() -> bool:
	if not _access_problem().is_empty():
		return false
	if _previous == null:
		return not FileAccess.file_exists(_path)
	return _bytes(_path) == _previous


func _replace(bytes: PackedByteArray) -> String:
	if not _unchanged():
		return CHANGED
	if _damaged:
		# Preserve exactly what the player had, including non-JSON bytes.
		var backup := _path + ".damaged-" + Crypto.new().generate_random_bytes(8).hex_encode()
		if not _write_new(backup, _previous):
			return WRITE_FAILED
	var stage := PrivateStaging.write_path(_path)
	if not _write_new(stage, bytes):
		return WRITE_FAILED
	var absolute := ProjectSettings.globalize_path(stage)
	if not FileLock.owns(_path) or not _unchanged():
		DirAccess.remove_absolute(absolute)
		return CHANGED
	if DirAccess.rename_absolute(absolute, ProjectSettings.globalize_path(_path)) != OK:
		DirAccess.remove_absolute(absolute)
		return WRITE_FAILED
	if _bytes(_path) != bytes:
		return WRITE_FAILED
	_previous = bytes
	_damaged = false
	return ""


static func _write_new(path: String, bytes: PackedByteArray) -> bool:
	if FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	if ok and _bytes(path) == bytes:
		return true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return false
