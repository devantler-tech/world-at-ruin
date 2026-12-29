extends SceneTree
## Offline Quaternius Standard retargeting. The archive hash also binds License.txt.
## Run tools/bake-gait.sh as documented in scripts/PROVENANCE-motion.md.

const ARCHIVE_SHA := "18ff1a7215f4852b320203e8aaf02a1578b5c8eef9027fbaedfcedc7b85a3ac2"
const MODEL := "Animation Library[Standard]/Godot/AnimationLibrary_Godot_Standard.glb"
const OUTPUT := "res://scripts/gait_curves.gd"
const HEADER := """class_name GaitCurves
extends RefCounted
## Quaternius Standard (CC0), resampled by tools/bake-gait.sh. See PROVENANCE-motion.md.
## Degrees. Left thigh forward, knee flexion, toe up, right arm forward, elbow flexion,
## chest forward, shoulder yaw and hip yaw (positive for left side forward).
## 24 samples per cycle, left contact first. Advance half a cycle for the other limbs.
"""

var _skel: Skeleton3D
var _player: AnimationPlayer
var _sole: float
var _upright: float


func _initialize() -> void:
	# seek() needs the animation player to have entered the tree.
	_bake.call_deferred()


func _bake() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or FileAccess.get_sha256(args[0]) != ARCHIVE_SHA:
		push_error("Expected the pinned Quaternius Standard archive. See PROVENANCE-motion.md.")
		quit(1)
		return
	var zip := ZIPReader.new()
	if zip.open(args[0]) != OK:
		quit(1)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_buffer(zip.read_file(MODEL), "", state)
	zip.close()
	if err != OK:
		quit(1)
		return
	var scene := doc.generate_scene(state)
	root.add_child(scene)
	_player = scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skel = scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_player.play("A_TPose")
	_player.seek(0.0, true)
	_sole = _pitch(_joint("toe.L") - _joint("foot.L"))
	_upright = _lean()
	var result := HEADER
	result += _cycle("WALK", "Walk_Loop", 0)
	result += _cycle("RUN", "Jog_Fwd_Loop", 1)
	result += _cycle("SPRINT", "Sprint_Loop", 1)
	result += "\n# Jump keys append right leg and left arm (five columns)."
	result += "\n# Load, push, leave the ground, tuck, flight and descent."
	result += _keys("JUMP", "Jump_Start", [0, 1, 2, 9, 20, 40])
	result += "\n# Touch, compress, rebound, recover and settle."
	result += _keys("LAND", "Jump_Land", [0, 6, 16, 24, 38])
	result += _breath()
	scene.free()
	var output := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if not output or not output.store_string(result):
		push_error("Cannot write " + OUTPUT)
		quit(1)
		return
	output.close()
	print("Generated ", OUTPUT, "  ", FileAccess.get_sha256(OUTPUT))
	quit()


func _cycle(label: String, clip: String, contact: int) -> String:
	_player.play(clip)
	var period := _player.current_animation_length
	var code := "\nconst %s := [\n" % label
	for i in 24:
		var t := fmod(period * i / 24.0 + contact / 30.0, period)
		code += _row(t, false)
	return code + "]\n"


func _keys(label: String, clip: String, frames: Array) -> String:
	_player.play(clip)
	var code := "\nconst %s := [\n" % label
	for frame in frames:
		code += _row(frame / 30.0, true)
	return code + "]\n"


func _breath() -> String:
	_player.play("Idle_Loop")
	var low := INF
	var high := -INF
	for frame in 76:
		_player.seek(frame / 30.0, true)
		var height := _joint("neck").y * 1000.0
		low = minf(low, height)
		high = maxf(high, height)
	return "\nconst IDLE_HEIGHT_MM := [%d, %d]\n" % [roundi(low), roundi(high)]


func _row(seconds: float, bilateral: bool) -> String:
	_player.seek(seconds, true)
	var angles := _limbs("L", "R")
	angles.append(_lean() - _upright)
	angles.append(_yaw(_joint("upper_arm.L") - _joint("upper_arm.R")))
	angles.append(_yaw(_joint("thigh.L") - _joint("thigh.R")))
	if bilateral:
		angles.append_array(_limbs("R", "L"))
	var row := PackedStringArray()
	for angle in angles:
		row.append("%.1f" % (roundi(rad_to_deg(angle) * 10.0) / 10.0))
	return "\t[" + ", ".join(row) + "],\n"


func _joint(bone: String) -> Vector3:
	return _skel.get_bone_global_pose(_skel.find_bone("DEF-" + bone)).origin


func _pitch(foot: Vector3) -> float:
	return atan2(foot.y, foot.z)


func _lean() -> float:
	var spine := _joint("neck") - (_joint("thigh.L") + _joint("thigh.R")) / 2.0
	return atan2(spine.z, spine.y)


func _yaw(across: Vector3) -> float:
	return atan2(across.z, across.x)


# Source faces +Z. End-to-end vectors discard bone roll and bind-axis conventions.
func _limbs(leg: String, arm: String) -> Array[float]:
	var thigh := _joint("shin." + leg) - _joint("thigh." + leg)
	var shin := _joint("foot." + leg) - _joint("shin." + leg)
	var foot := _joint("toe." + leg) - _joint("foot." + leg)
	var upper := _joint("forearm." + arm) - _joint("upper_arm." + arm)
	var lower := _joint("hand." + arm) - _joint("forearm." + arm)
	return [
		atan2(thigh.z, -thigh.y), thigh.angle_to(shin), _pitch(foot) - _sole,
		atan2(upper.z, -upper.y), upper.angle_to(lower)
	]
