class_name LedgerTestSupport
extends RefCounted
## Independent readers for test-owned historical names; production parsers stay
## separate. The ledger's order and duplicates remain visible to assertions.


## Read nonblank, noncomment names without sorting or deduplicating them.
static func names(path: String) -> PackedStringArray:
	var out := PackedStringArray()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return out
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line != "" and not line.begins_with("#"):
			out.append(line)
	return out


## Positive decimal versions in the same canonical form as the append-only CI check.
static func canonical_versions(path: String) -> PackedInt32Array:
	var versions := PackedInt32Array(_read_versions(path, true))
	versions.sort()
	return versions


## Historical recovery and vault ledgers accept any integer spelling.
static func integer_versions(path: String) -> Array[int]:
	var versions := _read_versions(path, false)
	versions.sort()
	return versions


static func _read_versions(path: String, require_canonical: bool) -> Array[int]:
	var versions: Array[int] = []
	for line in names(path):
		if not line.is_valid_int():
			return []
		var version := int(line)
		if require_canonical and (version < 1 or line != str(version)):
			return []
		versions.append(version)
	return versions


## Strict first-separator mappings; caller-owned semantic assertions stay separate.
static func mappings(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var mappings := {}
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var parts := line.split("=", false, 1)
		if parts.size() != 2:
			return {}
		var name := String(parts[0]).strip_edges()
		var landmark := String(parts[1]).strip_edges()
		if name.is_empty() or landmark.is_empty() or mappings.has(name):
			return {}
		mappings[name] = landmark
	file.close()
	return mappings
