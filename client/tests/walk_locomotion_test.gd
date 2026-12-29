extends Node
## Regression test for the grounded locomotion slices (#402 walk, #481 run;
## both part of #224).
##
## Test the recipe skeleton the player sees. The offset around a bone's local
## X is not an anatomical angle: the kit mirrors some axes and its elbow is
## already bent at rest. Foot timing, limb travel and elbow flexion are measured
## independently of the animation tables. Sprint can share channels with the
## other gaits, but it must have a distinct shape and cover more ground.
##
## Run: godot --headless --path client res://tests/walk_locomotion_test.tscn

const RECIPE_PATH := "res://recipes/wanderer.json"
const DRIVEN_BONES := [
	"thigh_l", "thigh_r",
	"calf_l", "calf_r",
	"upperarm_l", "upperarm_r",
	"lowerarm_l", "lowerarm_r",
]
const POSE_EPSILON := 0.00001
## Separate imported skeleton instances can reconstruct an equivalent local
## pose with sub-degree quaternion dust. A quarter degree is invisible beside
## the 18-24 degree gait channels and still catches a meaningful phase drift.
const CROSS_BODY_EPSILON := 0.004363323
const GAIT_SAMPLES := 37
const MIN_ELBOW_CARRIAGE_DEG := 45.0
const MAX_SWITCH_STEP_DEG := 2.0
const SETTLE_STEPS := 20
const SETTLE_DELTA := 0.02


var _recipe: Dictionary = {}


func _ready() -> void:
	_recipe = LocomotionTestSupport.require_recipe(RECIPE_PATH, _fail)
	if _recipe.is_empty():
		return

	if not _check_invalid_rig_disarms_airborne():
		return
	if not await _check_real_player_hook():
		return
	if not _check_authored_walk():
		return
	if not _check_distance_drives_phase():
		return
	if not _check_stop_restores_and_air_selects_jump():
		return
	if not _check_sprint_runs():
		return
	if not _check_gait_switch_blends():
		return
	if not _check_airborne_edges_blend():
		return
	if not _check_run_is_authored_not_scaled():
		return
	if not _check_run_stride_is_longer():
		return
	if not _check_seamless_and_deterministic():
		return

	print("TEST PASS — independent gaits follow distance, blends converge, stop settles and air selects the jump arc")
	get_tree().quit(0)


## The permanent jump no longer has a feature gate that happened to suppress
## malformed rigs. Keeping the partial skeleton bound would send bone index -1
## into the pose API on the first airborne tick.
func _check_invalid_rig_disarms_airborne() -> bool:
	var body := Node3D.new()
	var skeleton := Skeleton3D.new()
	body.add_child(skeleton)
	for bone_name: String in DRIVEN_BONES:
		if bone_name != "lowerarm_r":
			skeleton.add_bone(bone_name)
	var animator := WalkLocomotion.new()
	animator.bind(body)
	if animator.get("_skeleton") != null:
		animator.free()
		body.free()
		return _fail("a rig missing lowerarm_r stayed bound for the permanent airborne path")
	animator.call("advance_motion", 0.0, false, false, 0.016, Player.JUMP_VELOCITY)
	animator.free()
	body.free()
	return true


## 2. Deleting the call from Player._physics_process makes this fail: the
## capsule travels under real input while the recipe skeleton stays at rest.
func _check_real_player_hook() -> bool:
	var floor := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20.0, 0.2, 20.0)
	floor_shape.shape = box
	floor_shape.position.y = -0.1
	floor.add_child(floor_shape)
	add_child(floor)

	var subject := _player_subject()
	if subject.is_empty():
		floor.free()
		return false
	var player: Player = subject["player"]
	var skeleton: Skeleton3D = subject["skeleton"]
	player.set_physics_process(true)
	player.global_position = Vector3(0.0, 0.02, 0.0)
	for _i in 4:
		await get_tree().physics_frame
	var before_position := player.global_position
	var before_pose := _snapshot(skeleton)

	Input.action_press("move_forward")
	for _i in 8:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	var travelled := Vector2(
		player.global_position.x - before_position.x,
		player.global_position.z - before_position.z).length()
	var after_pose := _snapshot(skeleton)
	_free_subject(subject)
	floor.free()
	if travelled < 0.05:
		return _fail("real Player input moved only %.4f m — the runtime gait path was not exercised" % travelled)
	if _same_pose(before_pose, after_pose, ""):
		return _fail("real Player movement translated %.3f m but never drove the walk pose" % travelled)
	return true


## Measure both sides. A leg or arm fixed on one side, a pair swinging
## together, or a straight-kneed pendulum each fail even if the body travels.
func _check_authored_walk() -> bool:
	var subject := _player_subject()
	if subject.is_empty():
		return false
	var skeleton: Skeleton3D = subject["skeleton"]
	var animator: WalkLocomotion = subject["animator"]
	for sprint: bool in [false, true]:
		var elbows := []
		var ankles := []
		var knees := []
		for i in GAIT_SAMPLES:
			animator.apply_phase(TAU * i / GAIT_SAMPLES, sprint)
			elbows.append(_sagittal(skeleton, "upperarm", "lowerarm"))
			ankles.append(_sagittal(skeleton, "thigh", "foot"))
			knees.append(_flexion(skeleton, "thigh", "calf", "foot"))
		if not _opposing(elbows, 0.08) or not _opposing(ankles, 0.35):
			_free_subject(subject)
			return _fail("arms or legs lack opposing fore-aft travel (sprint %s)" % sprint)
		for side in 2:
			var least := INF
			var most := -INF
			for knee: Vector2 in knees:
				least = minf(least, knee[side])
				most = maxf(most, knee[side])
			if most - least < 25.0:
				_free_subject(subject)
				return _fail("knee %d flexion varies by just %.2f degrees" % [side, most - least])
	_free_subject(subject)
	return true


func _at(skeleton: Skeleton3D, name: String) -> Vector3:
	return skeleton.get_bone_global_pose(skeleton.find_bone(name)).origin


func _sagittal(skeleton: Skeleton3D, base: String, tip: String) -> Vector2:
	return Vector2(
		_at(skeleton, tip + "_l").z - _at(skeleton, base + "_l").z,
		_at(skeleton, tip + "_r").z - _at(skeleton, base + "_r").z)


func _flexion(skeleton: Skeleton3D, start: String, joint: String, tip: String) -> Vector2:
	var flex := Vector2.ZERO
	for side in 2:
		var suffix := "_l" if side == 0 else "_r"
		var at := _at(skeleton, joint + suffix)
		flex[side] = rad_to_deg((at - _at(skeleton, start + suffix)).angle_to(_at(skeleton, tip + suffix) - at))
	return flex


## Opposite travel about each limb's mean, independent of stance or lead foot.
func _opposing(samples: Array, span: float) -> bool:
	var average := Vector2.ZERO
	var low := Vector2.INF
	var high := -Vector2.INF
	for v: Vector2 in samples:
		average += v
		low = low.min(v)
		high = high.max(v)
	average /= samples.size()
	var covariance := 0.0
	var variance := Vector2.ZERO
	for v: Vector2 in samples:
		var centered := v - average
		covariance += centered.x * centered.y
		variance += centered * centered
	return (high - low).x > span and (high - low).y > span \
		and covariance < -0.5 * sqrt(variance.x * variance.y)


## Distance is measured in strides. Equal metres at different speeds need
## not have the same pose once a runner covers more ground per cycle.
func _check_distance_drives_phase() -> bool:
	var a := _player_subject()
	var b := _player_subject()
	if a.is_empty() or b.is_empty():
		_free_subject(a)
		_free_subject(b)
		return false
	var first: WalkLocomotion = a["animator"]
	var second: WalkLocomotion = b["animator"]
	for sprint: bool in [false, true]:
		var speed := Player.SPRINT_SPEED if sprint else Player.WALK_SPEED
		var stride := WalkLocomotion.RUN_STRIDE_LENGTH_M if sprint else WalkLocomotion.STRIDE_LENGTH_M
		for i in SETTLE_STEPS:
			first.advance_motion(speed, true, sprint, SETTLE_DELTA)
			second.advance_motion(speed, true, sprint, SETTLE_DELTA)
		var start := float(first.get("_phase"))
		first.advance_motion(speed, true, sprint, 0.1)
		for i in 6:
			second.advance_motion(speed, true, sprint, 1.0 / 60.0)
		var advance := fposmod(float(first.get("_phase")) - start, TAU)
		if absf(advance - TAU * speed * 0.1 / stride) > 0.0001:
			_free_subject(a)
			_free_subject(b)
			return _fail("distance %.3f m at %.1f m/s advanced %.5f radians for stride %.3f" %
				[speed * 0.1, speed, advance, stride])
		if not _same_pose(_snapshot(a["skeleton"]), _snapshot(b["skeleton"]),
				"subdividing the same travel changed the pose", CROSS_BODY_EPSILON):
			_free_subject(a)
			_free_subject(b)
			return false
	_free_subject(a)
	_free_subject(b)
	return true


## 5. Failing to clear a gait when movement stops leaves at least one driven
## channel away from rest. Reusing that gait in air makes the jump equal the
## preceding walk pose instead of the permanent airborne arc.
##
## Sprint is deliberately not in this check (#481): it selects the run.
func _check_stop_restores_and_air_selects_jump() -> bool:
	var subject := _player_subject()
	if subject.is_empty():
		return false
	var skeleton: Skeleton3D = subject["skeleton"]
	var animator: WalkLocomotion = subject["animator"]
	var rest := _snapshot(skeleton)

	for _tick in SETTLE_STEPS:
		animator.call("advance_motion", Player.WALK_SPEED, true, false, SETTLE_DELTA)
	animator.call("advance_motion", Player.WALK_SPEED, true, false, 0.1)
	if _same_pose(rest, _snapshot(skeleton), ""):
		_free_subject(subject)
		return _fail("enabled grounded walk produced no pose change")
	var walk_pose := _snapshot(skeleton)
	animator.call("advance_motion", 0.0, true, false, 1.0 / 60.0)
	if _max_pose_delta_deg(walk_pose, _snapshot(skeleton)) > 16.0:
		_free_subject(subject)
		return _fail("stopping stepped straight from the walk pose toward rest")
	for _tick in SETTLE_STEPS:
		animator.call("advance_motion", 0.0, true, false, SETTLE_DELTA)
	if not _standing(skeleton):
		_free_subject(subject)
		return _fail("stopping left a gait pose on the body")

	animator.call(
		"advance_motion",
		Player.WALK_SPEED,
		false,
		false,
		0.2,
		Player.JUMP_VELOCITY)
	var jump_pose := _snapshot(skeleton)
	if _same_pose(rest, jump_pose, ""):
		_free_subject(subject)
		return _fail("airborne movement left the permanent jump pose at rest")
	if _same_pose(walk_pose, jump_pose, ""):
		_free_subject(subject)
		return _fail("airborne movement reused the grounded walk pose")

	_free_subject(subject)
	return true


## A resting body can now be shifting its weight. Test the actual support
## and arm carriage, not equality to the pose at some other idle time.
func _standing(skeleton: Skeleton3D) -> bool:
	for side in ["_l", "_r"]:
		var foot := _at(skeleton, "foot" + side)
		if absf(foot.y - skeleton.get_bone_global_rest(skeleton.find_bone("foot" + side)).origin.y) > 0.015:
			return false
		if _at(skeleton, "hand" + side).y > _at(skeleton, "upperarm" + side).y - 0.30:
			return false
	return true


func _check_sprint_runs() -> bool:
	var subject := _player_subject()
	if subject.is_empty():
		return false
	var skeleton: Skeleton3D = subject["skeleton"]
	var animator: WalkLocomotion = subject["animator"]
	var rest := _snapshot(skeleton)
	for _tick in SETTLE_STEPS:
		animator.advance_motion(Player.SPRINT_SPEED, true, true, SETTLE_DELTA)
	var moved := not _same_pose(rest, _snapshot(skeleton), "")
	var elbows := _flexion(skeleton, "upperarm", "lowerarm", "hand")
	_free_subject(subject)
	if not moved or minf(elbows.x, elbows.y) < MIN_ELBOW_CARRIAGE_DEG:
		return _fail("sprint failed to drive both folded elbows (%.2f°, %.2f°)" % [elbows.x, elbows.y])
	return true


## 7. Restoring the direct `sprinting ? run : walk` pose selection makes this
## fail on both input edges. The test drives the real bound skeleton: pure-angle
## arithmetic cannot prove that the runtime applied the blended pose.
func _check_gait_switch_blends() -> bool:
	var subject := _player_subject()
	if subject.is_empty():
		return false
	var skeleton: Skeleton3D = subject["skeleton"]
	var animator: WalkLocomotion = subject["animator"]

	# Establish a real moving walk before the input edge. Starting from rest is
	# deliberately not the contract: there is no prior gait to blend from.
	animator.call("advance_motion", Player.WALK_SPEED, true, false, 0.1)
	for _i in SETTLE_STEPS:
		animator.advance_motion(Player.WALK_SPEED, true, false, SETTLE_DELTA)
	var before_press := _snapshot(skeleton)
	animator.call("advance_motion", Player.SPRINT_SPEED, true, true, 0.001)
	var press_step := _max_pose_delta_deg(before_press, _snapshot(skeleton))
	if press_step > MAX_SWITCH_STEP_DEG:
		_free_subject(subject)
		return _fail(("sprint press stepped a driven bone by %.2f deg in one millisecond " +
			"(limit %.1f deg) — walk changed directly to the run pose") %
			[press_step, MAX_SWITCH_STEP_DEG])

	for _i in SETTLE_STEPS:
		animator.call(
			"advance_motion", Player.SPRINT_SPEED, true, true, SETTLE_DELTA)
	if not _at_target(animator, skeleton, true):
		_free_subject(subject)
		return false

	var before_release := _snapshot(skeleton)
	animator.call("advance_motion", Player.WALK_SPEED, true, false, 0.001)
	var release_step := _max_pose_delta_deg(before_release, _snapshot(skeleton))
	if release_step > MAX_SWITCH_STEP_DEG:
		_free_subject(subject)
		return _fail(("sprint release stepped a driven bone by %.2f deg in one millisecond " +
			"(limit %.1f deg) — run changed directly to the walk pose") %
			[release_step, MAX_SWITCH_STEP_DEG])

	for _i in SETTLE_STEPS:
		animator.call(
			"advance_motion", Player.WALK_SPEED, true, false, SETTLE_DELTA)
	var converged := _at_target(animator, skeleton, false)
	_free_subject(subject)
	return converged


func _at_target(animator: WalkLocomotion, skeleton: Skeleton3D, sprint: bool) -> bool:
	var settled := _snapshot(skeleton)
	animator.apply_phase(animator.get("_phase"), sprint)
	return _same_pose(settled, _snapshot(skeleton), "gait change did not converge (sprint %s)" % sprint,
		CROSS_BODY_EPSILON)


## The first tick on either side of the floor cannot jump straight from a
## moving gait into the jump arc or back. Try different approach phases on
## the real recipe skeleton, then verify the blend reaches the authored gait.
func _check_airborne_edges_blend() -> bool:
	var delta := 1.0 / 60.0
	var edge_limit_deg := 16.0
	for running: bool in [false, true]:
		var speed := Player.SPRINT_SPEED if running else Player.WALK_SPEED
		var peak_takeoff := 0.0
		var peak_landing := 0.0
		for approach_ticks: int in [12, 16, 20, 24, 28]:
			var subject := _player_subject()
			if subject.is_empty():
				return false
			var skeleton: Skeleton3D = subject["skeleton"]
			var animator: WalkLocomotion = subject["animator"]
			for _tick in approach_ticks:
				animator.advance_motion(speed, true, running, delta)
			var before_takeoff := _snapshot(skeleton)
			animator.advance_motion(speed, false, running, delta, Player.JUMP_VELOCITY)
			peak_takeoff = maxf(peak_takeoff, _max_pose_delta_deg(before_takeoff, _snapshot(skeleton)))
			for tick in range(1, 49):
				var vertical := lerpf(Player.JUMP_VELOCITY, -Player.JUMP_VELOCITY, float(tick) / 48.0)
				animator.advance_motion(speed, false, running, delta, vertical)
			var before_landing := _snapshot(skeleton)
			animator.advance_motion(speed, true, running, delta)
			peak_landing = maxf(peak_landing, _max_pose_delta_deg(before_landing, _snapshot(skeleton)))
			for _tick in SETTLE_STEPS:
				animator.advance_motion(speed, true, running, delta)
			var settled := _snapshot(skeleton)
			animator.apply_phase(animator.get("_phase"), running)
			var converged := _same_pose(settled, _snapshot(skeleton), "landing blend did not reach the authored gait", CROSS_BODY_EPSILON)
			_free_subject(subject)
			if not converged:
				return false
		var gait := "run" if running else "walk"
		print("AIR EDGE %s: takeoff %.2f deg, landing %.2f deg" % [gait, peak_takeoff, peak_landing])
		if maxf(peak_takeoff, peak_landing) > edge_limit_deg:
			return _fail("%s stepped a driven bone by more than %.1f deg at the air edge" % [gait, edge_limit_deg])
	return true


## Compare the actual joint trajectories. A single multiplier applied to
## every flexion must leave a large residual, even at its least-squares fit.
func _check_run_is_authored_not_scaled() -> bool:
	var subject := _player_subject()
	if subject.is_empty():
		return false
	var skeleton: Skeleton3D = subject["skeleton"]
	var animator: WalkLocomotion = subject["animator"]
	var xx := 0.0
	var xy := 0.0
	var yy := 0.0
	for i in GAIT_SAMPLES:
		var samples: Array[Vector4] = []
		for sprint: bool in [false, true]:
			animator.apply_phase(TAU * i / GAIT_SAMPLES, sprint)
			var knees := _flexion(skeleton, "thigh", "calf", "foot")
			var elbows := _flexion(skeleton, "upperarm", "lowerarm", "hand")
			if sprint and minf(elbows.x, elbows.y) < MIN_ELBOW_CARRIAGE_DEG:
				_free_subject(subject)
				return _fail("sprint straightened an elbow at sample %d" % i)
			samples.append(Vector4(knees.x, knees.y, elbows.x, elbows.y))
		xx += samples[0].length_squared()
		xy += samples[0].dot(samples[1])
		yy += samples[1].length_squared()
	_free_subject(subject)
	if xx <= 0.0 or yy <= 0.0 or yy - xy * xy / xx < 0.0025 * yy:
		return _fail("a single scale factor reproduces sprint knees and elbows to within 5% RMS")
	return true


## The actual distance-to-phase conversion is checked above. A faster
## full-speed gait must also cover more ground per cycle.
func _check_run_stride_is_longer() -> bool:
	return WalkLocomotion.RUN_STRIDE_LENGTH_M > 1.1 * WalkLocomotion.STRIDE_LENGTH_M \
		or _fail("sprint stride gained less than 10% over ordinary travel")


## 10. A phase seam or non-deterministic clock/counter makes these literal
## comparisons disagree.
func _check_seamless_and_deterministic() -> bool:
	var a := _player_subject()
	var b := _player_subject()
	if a.is_empty() or b.is_empty():
		_free_subject(a)
		_free_subject(b)
		return false

	(a["animator"] as Node).call("apply_phase", 0.0)
	var at_zero := _snapshot(a["skeleton"])
	(a["animator"] as Node).call("apply_phase", TAU)
	if not _same_pose(at_zero, _snapshot(a["skeleton"]),
			"phase TAU differs from phase 0 — the gait has a visible loop seam"):
		_free_subject(a)
		_free_subject(b)
		return false

	for step in [[2.0, 0.15], [Player.WALK_SPEED, 0.08], [4.5, 0.12]]:
		(a["animator"] as Node).call("advance_motion", step[0], true, false, step[1])
		(b["animator"] as Node).call("advance_motion", step[0], true, false, step[1])
	var deterministic := _same_pose(_snapshot(a["skeleton"]), _snapshot(b["skeleton"]),
		"identical travel produced different gait poses on separate bodies",
		CROSS_BODY_EPSILON)
	_free_subject(a)
	_free_subject(b)
	return deterministic


func _player_subject() -> Dictionary:
	var subject := LocomotionTestSupport.build_subject(self, _recipe, DRIVEN_BONES, "walk")
	if not String(subject["problem"]).is_empty():
		_fail(subject["problem"])
		return {}
	return subject


func _snapshot(skeleton: Skeleton3D) -> Dictionary:
	return LocomotionTestSupport.snapshot(skeleton, DRIVEN_BONES)


func _same_pose(
		a: Dictionary,
		b: Dictionary,
		message: String,
		epsilon: float = POSE_EPSILON) -> bool:
	return LocomotionTestSupport.same_pose(a, b, DRIVEN_BONES, epsilon, _angle_between, message, _fail)


## The angle between two rotations, exact near zero. `Quaternion.angle_to` works
## from a dot product through `acos`, which cannot resolve an angle below about
## 0.001 rad in single precision: a rotation whose length is one float step off
## unit reads 0.001 rad from ITSELF. That floor sits a hundred times above
## [constant POSE_EPSILON], so a comparison built on it can fail for a pose that
## is bit-for-bit identical.
func _angle_between(a: Quaternion, b: Quaternion) -> float:
	return LocomotionTestSupport.rotation_distance(a, b)


func _max_pose_delta_deg(a: Dictionary, b: Dictionary) -> float:
	var largest := 0.0
	for bone_name: String in DRIVEN_BONES:
		largest = maxf(
			largest,
			rad_to_deg((a[bone_name] as Quaternion).angle_to(b[bone_name] as Quaternion)))
	return largest


func _free_subject(subject: Dictionary) -> void:
	if not subject.is_empty() and is_instance_valid(subject.get("player")):
		(subject["player"] as Player).free()


func _fail(message: String) -> bool:
	Input.action_release("move_forward")
	Input.action_release("sprint")
	print("TEST FAIL — " + message)
	push_error("walk_locomotion_test: " + message)
	get_tree().quit(1)
	return false
