extends Node

var _codec: Object = WireCodec.new()
var _failed := false


func _ready() -> void:
	if not _check(_codec.has_method("encode_intent"), "movement intent encoder is unavailable"):
		return
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/movement_goldens.json"))
	for row: Dictionary in fixture["intents"]:
		var encoded: Dictionary = _codec.call("encode_intent", int(row.sequence), int(row.x), int(row.z), bool(row.sprint))
		_check(encoded.get("ok") == true and encoded.get("bytes") == str(row.hex).hex_decode(), "cross-tier intent bytes differ")
	for fields: Array in [[0, 0, 0], [-1, 0, 0], [1, 1001, 0], [1, 800, 800], [1, -32768, 0]]:
		var refused: Dictionary = _codec.call("encode_intent", fields[0], fields[1], fields[2], false)
		_check(refused.get("ok") == false, "invalid intent encoded")
	_check(_codec.call("encode_intent", 1, 0, 0, false, 1).get("ok") == false, "reserved swimming mode enabled")
	for row: Dictionary in fixture["acks"]:
		var bytes := str(row.hex).hex_decode()
		var decoded: Dictionary = _codec.call("decode_movement_frame", bytes)
		var expected: Dictionary = {}
		for key: String in row["value"]:
			expected[key] = int(row["value"][key])
		_check(decoded.get("ok") == true and decoded.get("ack") == expected, "cross-tier ACK differs")
		for length: int in bytes.size():
			var short: Dictionary = _codec.call("decode_movement_frame", bytes.slice(0, length))
			_check(short.get("ok") == false and short.get("error") == WireCodec.ERR_TRUNCATED, "ACK prefix accepted")
		bytes.append(0)
		_check(_codec.call("decode_movement_frame", bytes).get("error") == WireCodec.ERR_TRAILING, "ACK trailing byte accepted")
	_test_domains()
	_test_entity_kinds()
	if not _failed:
		print("TEST PASS: movement wire goldens and refusal domains")
		get_tree().quit()


func _test_domains() -> void:
	var bytes := ("030004" + "0000000000000000" + "0900000000000000" + "0000000000000000".repeat(3)).hex_decode()
	_check(WireCodec.decode(bytes).get("error") == WireCodec.ERR_VERSION, "default decoder expanded")
	for version: int in [1, 2, 4]:
		var wrong := bytes.duplicate()
		wrong.encode_u16(0, version)
		_check(_codec.call("decode_movement_frame", wrong).get("error") == WireCodec.ERR_VERSION, "movement accepted another version")
	for offset: int in [3, 11]:
		var overflow := bytes.duplicate()
		overflow[offset + 7] = 128
		_check(_codec.call("decode_movement_frame", overflow).get("error") == WireCodec.ERR_RANGE, "unsigned overflow accepted")
	for offset: int in [19, 27, 35]:
		for value: int in [-1000001, 1000001]:
			var outside := bytes.duplicate()
			outside.encode_s64(offset, value)
			_check(_codec.call("decode_movement_frame", outside).get("ok") == false, "out-of-world ACK accepted")
	bytes[2] = 3
	_check(_codec.call("decode_movement_frame", bytes).get("error") == WireCodec.ERR_KIND, "inbound intent accepted")


func _test_entity_kinds() -> void:
	const VERSION := WireCodec.ENTITY_KIND_VERSION
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/entity_kind_goldens.json"))
	var sent := WireCodec.encode_intent(7, -600, 800, true, 0, VERSION)
	_check(sent.get("bytes") == str(fixture.intent).hex_decode(), "v4 intent bytes differ")
	_check(WireCodec.encode_intent(7, 0, 0, false, 0, 5).get("error") == WireCodec.ERR_VERSION,
		"an unknown movement protocol encoded an intent")
	_check(WireCodec.decode_movement_frame("050001".hex_decode(), 5).get("error") == WireCodec.ERR_VERSION,
		"an unknown movement protocol passed the version gate")
	var frames := {}
	for name: String in ["snapshot", "delta", "ack"]:
		var bytes := str(fixture[name]).hex_decode()
		var decoded := WireCodec.decode_movement_frame(bytes, VERSION)
		if not _check(decoded.get("ok") == true and decoded.get("version") == VERSION, "v4 %s refused" % name):
			return
		frames[name] = decoded
		for length in bytes.size():
			var short := WireCodec.decode_movement_frame(bytes.slice(0, length), VERSION)
			_check(short.get("error") == WireCodec.ERR_TRUNCATED, "v4 %s accepted %d bytes" % [name, length])
		bytes.append(0)
		_check(WireCodec.decode_movement_frame(bytes, VERSION).get("error") == WireCodec.ERR_TRAILING,
			"v4 %s accepted trailing data" % name)
	_check(frames.ack.ack == {"applied_sequence": 7, "tick": 601, "x": 9, "y": 0, "z": -1}, "v4 ACK differs")
	var store := ReplicaStore.new()
	_check(store.apply(frames.snapshot).ok and store.tick() == 600 and store.observer() == 1, "v4 snapshot refused")
	_check(store.ids() == [2, 3] and store.entity(2) == {"x": -5000, "y": 0, "z": 12345, "radius": 300, "kind": WireCodec.ENTITY_CREATURE}
		and store.entity(3) == {"x": 0, "y": 4000, "z": -20000, "radius": 400, "kind": WireCodec.ENTITY_PLAYER},
		"v4 snapshot lost the creature or player")
	_check(store.apply(frames.delta).ok and store.tick() == 601, "v4 delta refused")
	_check(store.ids() == [2, 4] and store.entity(2) == {"x": -5100, "y": 0, "z": 12400, "radius": 300, "kind": WireCodec.ENTITY_CREATURE}
		and store.entity(4) == {"x": 1, "y": -2, "z": 3, "radius": 500, "kind": WireCodec.ENTITY_PLAYER},
		"entered, moved or left changed on v4")
	var future := str(fixture.snapshot).hex_decode()
	future[63] = 255  # 23-byte header and count, then id, position and radius.
	var other := ReplicaStore.new()
	_check(other.apply(WireCodec.decode_movement_frame(future, VERSION)).ok
		and other.entity(2).get("kind") == 255 and other.entity(3).get("kind") == WireCodec.ENTITY_PLAYER,
		"unknown entity kind rejected, guessed or shifted the next player")
	_check(other.apply(frames.delta).ok and other.entity(2) == store.entity(2), "move retained obsolete kind")
	future.encode_u64(3, 602)
	future.encode_u64(23, 1)
	var self_result := other.apply(WireCodec.decode_movement_frame(future, VERSION))
	_check(self_result.get("error") == ReplicaStore.ERR_SELF and other.ids() == [2, 4],
		"an unknown body bypassed observer exclusion")


func _check(condition: bool, detail: String) -> bool:
	if not condition:
		_failed = true
		print("TEST FAIL: " + detail)
		get_tree().quit(1)
	return condition
