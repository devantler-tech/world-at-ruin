class_name StreamFixtureSupport
extends RefCounted
## Observe the raw cross-tier fixture. Consumers retain their fold/pump laws
## and the two distinct diagnostics for an absent anchor or stream.


static func load_stream(path: String, empty_problem: String, missing_stream_problem: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return {"problem": empty_problem}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is not Dictionary:
		return {"problem": "fixture %s did not parse as a JSON object" % path}
	var root: Dictionary = parsed
	if root.get("stream") is not Dictionary:
		return {"problem": missing_stream_problem}
	var stream: Dictionary = root["stream"]
	if stream.get("frames") is not Array or (stream["frames"] as Array).is_empty():
		return {"problem": "fixture stream has no frames"}
	if stream.get("end_state") is not Dictionary:
		return {"problem": "fixture stream has no end_state"}
	return {"problem": "", "stream": stream}


## Construct decoded results for tests that exercise one stream law in isolation.
static func snapshot_result(tick: int, observer: int, entities: Array) -> Dictionary:
	return {"ok": true, "kind": WireCodec.KIND_SNAPSHOT, "snapshot": {"tick": tick, "observer": observer, "entities": entities}}


static func delta_result(tick: int, entered: Array, moved: Array, left: Array) -> Dictionary:
	return {"ok": true, "kind": WireCodec.KIND_SNAPSHOT_DELTA, "delta": {"tick": tick, "entered": entered, "moved": moved, "left": left}}


static func entity(id: int, x: int, y: int, z: int, radius: int) -> Dictionary:
	return {"id": id, "x": x, "y": y, "z": z, "radius": radius}
