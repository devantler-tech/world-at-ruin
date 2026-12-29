extends Node
## Offline contract for #224. The generator needs the pinned archive only at bake time.

const CURVES := "res://scripts/gait_curves.gd"
const PROVENANCE := "res://scripts/PROVENANCE-motion.md"


func _ready() -> void:
	var failure := _check()
	if not failure.is_empty():
		push_error(failure)
		get_tree().quit(1)
		return
	print("TEST PASS — verified motion provenance, contact phase, opposing limbs and jump sequence")
	get_tree().quit(0)


func _check() -> String:
	for cycle: Array in [GaitCurves.WALK, GaitCurves.RUN, GaitCurves.SPRINT]:
		if cycle.size() != 24:
			return "Each gait needs 24 distinct phases"
		for row: Array in cycle:
			if row.size() != 8 or row[1] < 0.0 or row[4] < 0.0:
				return "Expected eight angles with nonnegative knee and elbow flexion"
		if cycle[0][0] <= cycle[12][0] or cycle[0][3] <= cycle[12][3]:
			return "Left thigh and right arm must lead at left contact"
		if cycle[0][6] >= 0.0 or cycle[12][6] <= 0.0:
			return "Right shoulder must lead at left contact, then reverse"
	if GaitCurves.WALK[0][2] <= 0.0 or GaitCurves.WALK[14][2] >= 0.0:
		return "Heel strike must precede toe-off"
	if GaitCurves.JUMP[2][1] >= GaitCurves.JUMP[3][1]:
		return "Push must precede tuck"
	for knee in [1, 9]:
		if GaitCurves.LAND[1][knee] <= maxf(GaitCurves.LAND[0][knee], GaitCurves.LAND[-1][knee]):
			return "Both knees must compress on landing and recover"
	var source := FileAccess.get_file_as_string(CURVES).replace("\r\n", "\n")
	if source.sha256_text() + "  gait_curves.gd" not in FileAccess.get_file_as_string(PROVENANCE):
		return "Motion curve bytes differ from the documented bake"
	return ""
