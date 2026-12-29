extends Node
## Replay the zone's fixed held directions through prediction and ACK replay.
## A mutation moves only our local copy of one pillar, leaving the golden fixed.

var _failed := false
var _ticks := 0


func _ready() -> void:
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/ruin_step_goldens.json"))
	var spec: Dictionary = fixture["spec"]
	for key: String in spec:
		if key != "collision_mode":
			spec[key] = int(spec[key])
	spec["radius_mm"] = int(fixture["radius_mm"])
	spec["ruins"] = RuinCollision.load_layout()
	_check(fixture.version == 1 and fixture.cases.size() == 7, "incomplete ruin corpus")
	for row: Dictionary in fixture.cases:
		var mismatch := _replay(row, spec)
		_check(mismatch.is_empty(), "%s differs from Go %s" % [row.name, mismatch])
	_check(_ticks == 81, "missing per-tick observations")
	_test_demo()
	_test_late_join()
	_test_display_correction()
	_test_refusals(spec)

	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RuinCollision.REGISTRY))
	for vertex: Array in layout.polygons[0]:
		vertex[0] += 200
	spec["ruins"] = RuinCollision.from_layout(layout)
	var changed := _replay(fixture.cases[0], spec)
	_check(changed == {"tick": 7, "got": [6759, 0], "want": [6738, 0]}, "control did not detect a one-sided shift: " + str(changed))
	if not _failed:
		print("TEST PASS: 81 Go/Godot ruin positions, replay and one-sided control ", changed)
	get_tree().quit(1 if _failed else 0)


func _replay(row: Dictionary, spec: Dictionary) -> Dictionary:
	var movement := PredictedMovement.new()
	var anchor := {"applied_sequence": 0, "tick": 0, "x": int(row.initial.x), "y": int(row.initial.y), "z": int(row.initial.z)}
	if not movement.configure(spec).ok or not movement.seed(anchor).ok:
		return {"error": "setup"}
	var sample := {"x": int(row.sample.x), "z": int(row.sample.z), "sprint": row.sample.sprint}
	for i: int in row.positions.size():
		if not movement.record_sent(i + 1, sample).ok:
			return {"error": "sample"}
		var step := movement.step_tick()
		if not step.ok or step.state.tick != i + 1 or step.state.y != int(row.positions[i].y):
			return {"error": "step"}
		var want := [int(row.positions[i].x), int(row.positions[i].z)]
		var got := [step.state.x, step.state.z]
		if got != want:
			return {"tick": i + 1, "got": got, "want": want}
		_ticks += 1
	# Rewind to tick one and reapply every subsequent velocity through stone.
	var prior := movement.state()
	var ack := {"applied_sequence": 1, "tick": 1, "x": int(row.positions[0].x), "y": int(row.positions[0].y), "z": int(row.positions[0].z)}
	var replay := movement.reconcile(ack)
	if not replay.ok or replay.state.x != prior.x or replay.state.z != prior.z:
		return {"error": "ACK replay"}
	return {}


## Socket open and the first snapshot can land on separate polls.
func _test_late_join() -> void:
	var game := preload("res://scripts/main.gd").new()
	game._player = Player.new()
	game._zone = ZoneConnection.new()
	game._zone._state = ZoneConnection.State.LIVE
	game._predicted = PredictedBody.new()
	game._advance_predicted(0.016)
	_check(game._predicted != null and game._player.predicted == null, "prediction refused before join")
	var snapshot := {"tick": 1, "observer": 1, "entities": []}
	game._zone.store().apply({"ok": true, "kind": WireCodec.KIND_SNAPSHOT, "snapshot": snapshot})
	game._advance_predicted(0.016)
	_check(game._player.predicted != null and game._player.predicted == game._predicted, "late join lost prediction")
	game._player.free()
	game.free()


func _test_demo() -> void:
	for observer in [1, 2, 3]:
		var body := PredictedBody.new()
		_check(body.configure_demo(observer), "demo actor refused")
		body.advance({"applied_sequence": 0, "tick": 0, "x": 7200, "y": 0, "z": 0}, [], 0.0)
		for i in 12:
			var sample := {"x": -1000, "z": 0, "sprint": true}
			body.advance({}, [{"sequence": i + 1, "sample": sample}], PredictedBody.STEP_SEC)
			if i == 0:
				var stride: int = {1: 133, 2: 200, 3: 83}[observer]
				_check(roundi(body.predicted_position().x * 1000) == 7200 - stride, "wrong actor speed")
		var expected := 6659 if observer == 3 else 6559
		_check(body.is_active() and roundi(body.display_position().x * 1000) == expected, "demo observer %d missed the face" % observer)
	_check(not PredictedBody.new().configure_demo(4), "unknown demo actor assumed a radius")


func _test_display_correction() -> void:
	var body := PredictedBody.new()
	_check(body.configure_demo(1), "demo actor refused")
	body.advance({"applied_sequence": 0, "tick": 0, "x": 6559, "y": 0, "z": 0}, [], 0.0)
	var ack := {"applied_sequence": 0, "tick": 1, "x": 6692, "y": 0, "z": 0}
	var sample := {"x": -1000, "z": 0, "sprint": true}
	body.advance(ack, [{"sequence": 1, "sample": sample}], PredictedBody.STEP_SEC)
	body.advance({}, [], PredictedBody.STEP_SEC)
	_check(body.correction_offset().x < -0.04 and body.snap_count() == 0, "missing inward correction")
	_check(roundi(body.display_position().x * 1000) == 6559, "decay drew body through stone")


func _test_refusals(spec: Dictionary) -> void:
	var invalid := spec.duplicate()
	invalid["radius_mm"] = 0
	_check(not GroundStep.validate_spec(invalid).ok, "zero radius bypassed static collision")
	invalid = spec.duplicate()
	invalid["ruins"] = null
	_check(not GroundStep.validate_spec(invalid).ok, "missing layout accepted")
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RuinCollision.REGISTRY))
	layout.version = 2
	_check(RuinCollision.from_layout(layout) == null, "future layout accepted")
	layout.version = 1
	layout.polygons[0][0][0] = 0.5
	_check(RuinCollision.from_layout(layout) == null, "fractional millimetre accepted")


func _check(condition: bool, detail: String) -> void:
	if not condition:
		_failed = true
		print("TEST FAIL: " + detail)
