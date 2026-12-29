extends Node
## Measure the posed kit through the real player's acceleration, facing and
## jump input. All displacements are local to the skeleton so rotating or
## moving the whole capsule cannot satisfy a lean or compression check.

const BONES := ["head", "pelvis", "neck_01", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r", "lowerarm_r", "hand_r"]

var _rig: Skeleton3D


func _ready() -> void:
	var problem := await LocomotionTestSupport.on_every_player(
		self, BONES, "motion edges", ["move_forward", "move_left", "move_right", "jump"], _exercise)
	if not problem.is_empty():
		print("TEST FAIL — " + problem)
		get_tree().quit(1)
		return
	print("TEST PASS — starts, stops, turns and jumps move the posed kit on all four players")
	get_tree().quit(0)


func _at(bone: String) -> Vector3:
	return _rig.get_bone_global_pose(_rig.find_bone(bone)).origin


func _knee(side: String) -> float:
	var shin := _at("calf" + side)
	return rad_to_deg((shin - _at("thigh" + side)).angle_to(_at("foot" + side) - shin))


func _torso() -> Vector3:
	return _at("neck_01") - _at("pelvis")


func _exercise(player: Player, rig: Skeleton3D) -> String:
	_rig = rig
	for _i in 12:
		await get_tree().physics_frame
	if not player.is_on_floor():
		return "the test player never settled on the floor"
	var rest := _torso().z
	var start := -INF
	var cruise := -INF
	Input.action_press("move_forward")
	for tick in 35:
		await get_tree().physics_frame
		if tick < 12:
			start = maxf(start, _torso().z)
		if tick >= 20:
			cruise = maxf(cruise, _torso().z)
	Input.action_release("move_forward")
	var brake := INF
	for _i in 24:
		await get_tree().physics_frame
		brake = minf(brake, _torso().z)
	if start < cruise + 0.02 or brake > rest - 0.02 or absf(_torso().z - rest) > 0.02:
		return "forward lean in metres at rest, start, cruise and brake was %.3f, %.3f, %.3f, %.3f" % [
			rest, start, cruise, brake]
	Input.action_press("move_forward")
	for _i in 28:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	for action in ["move_left", "move_right"]:
		var problem := await _turn(player, action)
		if not problem.is_empty():
			return problem
	for _i in 24:
		await get_tree().physics_frame
	return await _jump(player)


## A quarter turn and a reversal. Measure the sign of the actual yaw
## because the reversal can legally go around either way.
func _turn(player: Player, action: String) -> String:
	var visual := player.get_node("Visual") as Node3D
	var previous := visual.rotation.y
	var angle := 0.0
	var inward := -INF
	var gaze := -INF
	Input.action_press(action)
	for _i in 40:
		await get_tree().physics_frame
		angle += angle_difference(previous, visual.rotation.y)
		previous = visual.rotation.y
		var forward := _rig.get_bone_global_pose(_rig.find_bone("head")).basis.z
		inward = maxf(inward, signf(angle) * _torso().x)
		gaze = maxf(gaze, signf(angle) * forward.x)
	Input.action_release(action)
	var expected := PI * 0.5 if action == "move_left" else PI
	if absf(absf(angle) - expected) > 0.12 or inward < 0.05 or gaze < 0.2 or absf(_torso().x) > 0.05:
		return "%s turned %.1f degrees with %.3f m inward lean, %.3f gaze and %.3f m residual lean" % [
			action, rad_to_deg(angle), inward, gaze, _torso().x]
	return ""


func _jump(player: Player) -> String:
	var standing := _at("pelvis").y
	var origin := player.position.y
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	await get_tree().physics_frame
	if player.is_on_floor() or player.position.y - origin < 0.09:
		return "jump anticipation delayed capsule motion"
	var push := _at("pelvis").y
	for _i in 3:
		await get_tree().physics_frame
		push = minf(push, _at("pelvis").y)
	if standing - push < 0.025:
		return "takeoff compressed the pose by only %.3f m" % (standing - push)
	var apex_reach := INF
	var last := 0.0
	for _i in 90:
		await get_tree().physics_frame
		if player.is_on_floor():
			break
		if absf(player.velocity.y) < 0.5:
			apex_reach = _at("hand_r").z - _at("lowerarm_r").z
		last = _at("hand_r").z - _at("pelvis").z
	if not player.is_on_floor():
		return "jump did not land"
	if not is_finite(apex_reach) or apex_reach < 0.055 or last < 0.05:
		return "trailing wrist reached %.3f m past elbow at apex, %.3f m past hips on descent" % [apex_reach, last]
	var first := _at("pelvis").y
	var deepest := first
	var flex := 0.0
	for tick in 26:
		await get_tree().physics_frame
		if tick < 12 and _at("pelvis").y < deepest:
			deepest = _at("pelvis").y
			flex = minf(_knee("_l"), _knee("_r"))
	if first - deepest < 0.04 or flex < 50.0 or absf(_at("pelvis").y - standing) > 0.02:
		return "after contact the pelvis sank %.3f m, knees bent %.1f degrees and recovery missed by %.3f m" % [
			first - deepest, flex, _at("pelvis").y - standing]
	return ""
