extends Node
## Track the actual world-space ankle and the bend of both elbows through
## a reversal, in each direction, under real player input.

const BONES := ["upperarm_l", "lowerarm_l", "hand_l", "foot_l", "upperarm_r", "foot_r", "lowerarm_r", "hand_r"]

var _rig: Skeleton3D


func _ready() -> void:
	var problem := await LocomotionTestSupport.on_every_player(
		self, BONES, "braking step", ["move_left", "move_right"], _exercise)
	if not problem.is_empty():
		print("TEST FAIL — " + problem)
		get_tree().quit(1)
		return
	print("TEST PASS — a running reversal loads one foot with both elbows bent on all four players")
	get_tree().quit(0)


func _at(bone: String) -> Vector3:
	return _rig.global_transform * _rig.get_bone_global_pose(_rig.find_bone(bone)).origin


func _elbow(side: String) -> float:
	var joint := _at("lowerarm" + side)
	return rad_to_deg((joint - _at("upperarm" + side)).angle_to(_at("hand" + side) - joint))


func _exercise(player: Player, rig: Skeleton3D) -> String:
	_rig = rig
	for _i in 12:
		await get_tree().physics_frame
	var heights := Vector2(_at("foot_l").y, _at("foot_r").y)
	Input.action_press("move_right")
	for _i in 42:
		await get_tree().physics_frame
	var outgoing := "move_right"
	for incoming: String in ["move_left", "move_right"]:
		Input.action_release(outgoing)
		Input.action_press(incoming)
		var problem := await _reverse(player, heights)
		if not problem.is_empty():
			return incoming + " " + problem
		outgoing = incoming
	return ""


# Sample the entire low-speed interval of a 6 m/s reversal. Select
# the supporting foot once. Switching to the other foot cannot hide slip.
func _reverse(player: Player, heights: Vector2) -> String:
	var anchor := Vector3.ZERO
	var support := ""
	var count := 0
	var drift := 0.0
	var toe := Vector3.ZERO
	var swivel := 0.0
	var bend := INF
	var free_lift := INF
	for _tick in 50:
		await get_tree().physics_frame
		if player.velocity.length() > 1.101:
			continue
		var left := _at("foot_l")
		var right := _at("foot_r")
		if count == 0:
			support = "foot_l" if left.y < right.y else "foot_r"
			anchor = _at(support)
			anchor.y = heights.x if support == "foot_l" else heights.y
			toe = _at(support.replace("foot", "ball"))
		count += 1
		drift = maxf(drift, anchor.distance_to(_at(support)))
		swivel = maxf(swivel, toe.distance_to(_at(support.replace("foot", "ball"))))
		bend = minf(bend, minf(_elbow("_l"), _elbow("_r")))
		free_lift = minf(free_lift, right.y - heights.y if support == "foot_l" else left.y - heights.x)
	var detail := "%s, %d ticks, %.2f mm drift, %.1f deg elbows, %.1f mm clearance" % [
		support, count, 1000 * drift, bend, 1000 * free_lift]
	print(detail)
	print("Loaded forefoot travel %.3f mm" % (swivel * 1000.0))
	if swivel > 0.002:
		return "the forefoot turned with the body during support"
	if count != 4 or drift > 0.002 or bend < 45.0 or free_lift < 0.060:
		return detail
	return ""
