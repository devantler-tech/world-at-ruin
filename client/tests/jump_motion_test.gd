extends Node
## Regression test for #562, the permanent jump slice of #224.
##
## The controller moves the capsule through a real jump while the shipping
## treatment gives the recipe skeleton an airborne pose. These laws exercise
## the production Player input path so a preview-only pose or a pure helper
## cannot satisfy them:
##
##  1. ORDINARY PLAY — a normal jump moves the shipped recipe skeleton.
##  2. LANDING — returning to the floor restores the standing pose.
##
## Run: godot --headless --path client res://tests/jump_motion_test.tscn

const RECIPE_PATH := "res://recipes/wanderer.json"
const DRIVEN_BONES := [
	"thigh_l", "thigh_r",
	"calf_l", "calf_r",
	"upperarm_l", "upperarm_r",
	"lowerarm_l", "lowerarm_r",
]
const POSE_EPSILON := 0.00001
const CROSS_BODY_EPSILON := 0.004363323
const MIN_PHASE_DISTANCE_RAD := 0.052359878
const MIN_TRAVEL_Y := 0.05

var _recipe := {}
var _floor: StaticBody3D


func _ready() -> void:
	var loaded = CharacterFactory.load_recipe(RECIPE_PATH)
	if not (loaded is Dictionary):
		_fail("could not load %s" % RECIPE_PATH)
		return
	_recipe = loaded
	_floor = _build_floor()

	if not await _check_real_player_jump_moves_the_shipping_pose():
		return
	if not await _check_landing_restores_standing_pose():
		return
	if not _check_phases_are_distinct_and_deterministic():
		return
	if not _check_airborne_silhouettes_stay_bilateral():
		return

	_finish()
	print("TEST PASS — ordinary Player jumps move and land cleanly; takeoff, apex, and descent are bilateral, distinct, and deterministic")
	get_tree().quit(0)


## Production break this catches: Player can still translate upward while the
## locomotion driver receives no airborne state, or receives it but never poses
## the bound recipe skeleton.
func _check_real_player_jump_moves_the_shipping_pose() -> bool:
	var subject := await _jump_subject()
	if subject.is_empty():
		return false
	var player: Player = subject["player"]
	var rise := player.global_position.y - float(subject["standing_y"])
	if rise < MIN_TRAVEL_Y:
		_free_subject(subject)
		return _fail("real jump input raised Player only %.4f m" % rise)
	if _same_pose(subject["standing"], _snapshot(subject["skeleton"]), ""):
		_free_subject(subject)
		return _fail(
			"real Player jump translated %.3f m but left every jump bone at standing pose" % rise)
	_free_subject(subject)
	return true


## Production break this catches: the airborne pose is applied, but the
## grounded rest pose never settles, leaving the wanderer
## crouched forever after the first jump.
func _check_landing_restores_standing_pose() -> bool:
	var subject := await _jump_subject()
	if subject.is_empty():
		return false
	var player: Player = subject["player"]
	for _i in 180:
		await get_tree().physics_frame
		if player.is_on_floor():
			for _settle in 30:
				await get_tree().physics_frame
			# Idle can now migrate between legs. Require both feet back on
			# the floor, relaxed knees and arms back down beside the body.
			var restored := _check_standing(subject["skeleton"])
			_free_subject(subject)
			return restored
	_free_subject(subject)
	return _fail("Player did not land within 180 physics frames")


func _at(skeleton: Skeleton3D, bone: String) -> Vector3:
	return skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin


func _knee(skeleton: Skeleton3D, side: String) -> float:
	var upper := _at(skeleton, "calf" + side) - _at(skeleton, "thigh" + side)
	var lower := _at(skeleton, "foot" + side) - _at(skeleton, "calf" + side)
	return rad_to_deg(upper.angle_to(lower))


func _check_standing(skeleton: Skeleton3D) -> bool:
	for side in ["_l", "_r"]:
		var foot := skeleton.find_bone("foot" + side)
		var rise := skeleton.get_bone_global_pose(foot).origin.y - skeleton.get_bone_global_rest(foot).origin.y
		var hang := _at(skeleton, "upperarm" + side).y - _at(skeleton, "hand" + side).y
		if absf(rise) > 0.015 or _knee(skeleton, side) > 40.0 or hang < 0.30:
			return _fail("landing left %s foot %.3f m off the floor, knee %.1f°, arm drop %.3f m" % [
				side, rise, _knee(skeleton, side), hang])
	return true


## Production breaks this catches: returning one crouch for every airborne
## velocity, keying the pose to wall-clock time, or applying the same input
## differently to two recipe bodies.
func _check_phases_are_distinct_and_deterministic() -> bool:
	if not is_equal_approx(WalkLocomotion.JUMP_REFERENCE_SPEED, Player.JUMP_VELOCITY):
		return _fail(
			"jump pose envelope %.2f m/s drifted from Player launch speed %.2f m/s" %
				[WalkLocomotion.JUMP_REFERENCE_SPEED, Player.JUMP_VELOCITY])
	var first := _bound_subject()
	var second := _bound_subject()
	if first.is_empty() or second.is_empty():
		_free_subject(first)
		_free_subject(second)
		return false
	var animator: Node = first["animator"]
	if not animator.has_method("apply_jump"):
		_free_subject(first)
		_free_subject(second)
		return _fail(
			"the shipping locomotion driver exposes no exact jump phase for deterministic evidence")

	var speeds := [Player.JUMP_VELOCITY, 0.0, -Player.JUMP_VELOCITY]
	var poses: Array[Dictionary] = []
	for speed: float in speeds:
		animator.call("apply_jump", speed)
		poses.append(_snapshot(first["skeleton"]))
	for pair in [[0, 1], [1, 2], [0, 2]]:
		var distance := _pose_distance(poses[pair[0]], poses[pair[1]])
		if distance < MIN_PHASE_DISTANCE_RAD:
			_free_subject(first)
			_free_subject(second)
			return _fail(
				"jump phases %d and %d differ by only %.3f deg across the full body" %
				[pair[0], pair[1], rad_to_deg(distance)])

	var other_animator: Node = second["animator"]
	for i in speeds.size():
		other_animator.call("apply_jump", speeds[i])
		if not _same_pose(
				poses[i],
				_snapshot(second["skeleton"]),
				"identical vertical speed produced a different jump pose on a second body",
				CROSS_BODY_EPSILON):
			_free_subject(first)
			_free_subject(second)
			return false
	_free_subject(first)
	_free_subject(second)
	return true


## Bilateral support is a silhouette, not a local-axis sign convention.
## Check both arms and both knees on the actual rig. Permit different lead
## and trail angles, but no crossed limbs or one-legged crouch.
func _check_airborne_silhouettes_stay_bilateral() -> bool:
	var subject := _bound_subject()
	if subject.is_empty():
		return false
	var skeleton: Skeleton3D = subject["skeleton"]
	var animator: WalkLocomotion = subject["animator"]
	for speed: float in [Player.JUMP_VELOCITY, 0.0, -Player.JUMP_VELOCITY]:
		animator.apply_jump(speed)
		for bone in ["foot", "calf", "lowerarm", "hand"]:
			if _at(skeleton, bone + "_l").x <= _at(skeleton, bone + "_r").x:
				_free_subject(subject)
				return _fail("jump crossed the %s pair at %.1f m/s" % [bone, speed])
		var left := _knee(skeleton, "_l")
		var right := _knee(skeleton, "_r")
		if absf(left - right) > 35.0 or (is_zero_approx(speed) and minf(left, right) < 30.0):
			_free_subject(subject)
			return _fail("jump knee flexion %.1f° / %.1f° at %.1f m/s" % [left, right, speed])
	_free_subject(subject)
	return true


func _jump_subject() -> Dictionary:
	var subject := _bound_subject()
	if subject.is_empty():
		return {}
	var player: Player = subject["player"]
	var skeleton: Skeleton3D = subject["skeleton"]
	player.set_physics_process(true)
	player.global_position = Vector3(0.0, 0.02, 0.0)
	# Compare a settled standing pose on both sides of the actual jump.
	for _i in 20:
		await get_tree().physics_frame
	if not player.is_on_floor():
		player.free()
		_fail("Player did not settle on the real collision floor before jumping")
		return {}
	var standing := _snapshot(skeleton)
	var standing_y := player.global_position.y

	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	await get_tree().physics_frame
	if player.is_on_floor():
		player.free()
		_fail("real jump input never left the floor")
		return {}
	subject["standing"] = standing
	subject["standing_y"] = standing_y
	return subject


func _bound_subject() -> Dictionary:
	var subject := LocomotionTestSupport.build_subject(self, _recipe, DRIVEN_BONES, "jump")
	if not String(subject["problem"]).is_empty():
		_fail(subject["problem"])
		return {}
	return subject


func _build_floor() -> StaticBody3D:
	var floor := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20.0, 0.2, 20.0)
	shape.shape = box
	shape.position.y = -0.1
	floor.add_child(shape)
	add_child(floor)
	return floor


func _snapshot(skeleton: Skeleton3D) -> Dictionary:
	return LocomotionTestSupport.snapshot(skeleton, DRIVEN_BONES)


func _angle_between(a: Quaternion, b: Quaternion) -> float:
	return a.angle_to(b)


func _same_pose(
		a: Dictionary,
		b: Dictionary,
		message: String,
		epsilon: float = POSE_EPSILON) -> bool:
	return LocomotionTestSupport.same_pose(a, b, DRIVEN_BONES, epsilon, _angle_between, message, _fail)


func _pose_distance(a: Dictionary, b: Dictionary) -> float:
	var distance := 0.0
	for bone_name: String in DRIVEN_BONES:
		distance = maxf(
			distance,
			(a[bone_name] as Quaternion).angle_to(b[bone_name] as Quaternion))
	return distance

func _free_subject(subject: Dictionary) -> void:
	if not subject.is_empty() and is_instance_valid(subject.get("player")):
		(subject["player"] as Player).free()


func _finish() -> void:
	Input.action_release("jump")
	if is_instance_valid(_floor):
		_floor.free()


func _fail(message: String) -> bool:
	_finish()
	print("TEST FAIL — " + message)
	push_error("jump_motion_test: " + message)
	get_tree().quit(1)
	return false
