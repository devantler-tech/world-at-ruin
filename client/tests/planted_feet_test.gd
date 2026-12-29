extends Node
## Regression test for planted feet (#904, part of #890).
##
## Check the whole bound rig. Concentrate the millimetre lock on the flat
## portion of support. At touchdown and toe-off a rolling sole necessarily
## turns and the ankle moves relative to its stationary heel or forefoot.
## Inspect support duration and trajectory continuity over the entire cycle,
## including turned/scaled slopes and transitions between ground providers.
##
## Run: godot --headless --path client res://tests/planted_feet_test.tscn

const RECIPE_PATH := "res://recipes/wanderer.json"
## A millimetre: the solver is exact, so anything above this is a real error.
const POSITION_EPSILON_M := 0.001
## Leave room for near-extension immediately before touchdown.
const MIN_RUN_KNEE_FLEX_DEG := 4.0
const MID_SUPPORT := 0.125
const SUPPORT_HALF_WIDTH := 0.025
const PHASE_SAMPLES := 48
## The contact-share check samples finer, and counts a foot as down within the
## same 1 cm the drive's contact line uses.
const CONTACT_SAMPLES := 400
const CONTACT_LIFT_M := 0.01
## The pelvis roll of the breathing idle still moves the hip joint itself by a few
## millimetres; a leg that followed the roll moved the ankle by centimetres.
const IDLE_TOLERANCE_M := 0.005
## The gait-change check walks at a fixed speed in fine ticks and watches the
## blend and a little past it.
const BLEND_SPEED := 8.0
const BLEND_DT := 1.0 / 120.0
const BLEND_WINDOW_S := 0.36
## The same 15% of body speed the gait is held to on the drive.
const MAX_BLEND_SLIP := 0.15
## The test slope rises this much per metre walked forward: about 15 degrees,
## steeper than most of the Reach, so a foot at the end of its stance stands
## more than ten centimetres off the body's own ground plane.
const SLOPE_RISE := 0.27
## Standing on a slope, an ankle rests within this of its standing height above
## the ground under it (#1638).
const STANDING_TOLERANCE_M := 0.01
## The raised-stone lip the step check walks over (#1639).
const LIP_HEIGHT_M := 0.08

var _recipe: Dictionary = {}


func _ready() -> void:
	_recipe = LocomotionTestSupport.require_recipe(RECIPE_PATH, _fail)
	if _recipe.is_empty():
		return

	# ReplicaBody's hound still uses the shared analytic path and solver.
	if not _check_foot_path():
		return
	if not _check_lift_off_phase():
		return
	if not _check_solver():
		return
	var subject := _bound_subject()
	if subject.is_empty():
		return
	var checks_passed: bool = (_check_contact(subject, false)
		and _check_contact(subject, true)
		and _check_idle_roll(subject)
		and _check_blend_holds(subject)
		and _check_running_knee_bends(subject)
		and _check_pelvis_drop(subject)
		and _check_slope_plant(subject, false)
		and _check_slope_plant(subject, true)
		and _check_slope_plant(subject, false, true)
		and _check_slope_plant(subject, true, true)
		and _check_slope_plant(subject, true, false, true)
		and _check_unsampled_ground_keeps_plane(subject)
		and _check_ground_fades(subject)
		and _check_ground_fades_feet(subject)
		and _check_lip_eases(subject)
		and _check_grade_ends()
		and _check_tolerance_follows_floor()
		and _check_standing_plant(subject, true)
		and _check_standing_plant(subject, false, true)
		and _check_standing_plant(subject, true, true)
		and _check_standing_keeps_rest(subject)
		and _check_standing_hands_over(subject)
		and _check_long_legs_keep_plane())
	(subject["body"] as Node).free()
	(subject["animator"] as Node).free()
	if not checks_passed:
		return
	if not _check_incomplete_rig_keeps_jump():
		return

	print("TEST PASS — midstance holds the ground, both legs recover, slopes and steps ease and incomplete rigs retain their jump")
	get_tree().quit(0)


## 1. A straight-line swing that ignores the stance's speed skids the foot as it
## lifts and lands; a path with a jump in it teleports the foot.
func _check_foot_path() -> bool:
	for gait: Array in [[0.25, 0.3, 0.09], [0.19, 0.34, 0.2]]:
		var stance: float = gait[0]
		var reach: float = gait[1]
		var clearance: float = gait[2]
		var stance_speed := -2.0 * reach / stance
		var start := WalkLocomotion.foot_path(0.0, stance, reach, clearance)
		var lift := WalkLocomotion.foot_path(stance, stance, reach, clearance)
		var land := WalkLocomotion.foot_path(1.0, stance, reach, clearance)
		if not start.is_equal_approx(Vector2(reach, 0.0)) \
				or not lift.is_equal_approx(Vector2(-reach, 0.0)) \
				or not land.is_equal_approx(Vector2(reach, 0.0)):
			return _fail("the foot path is not closed: lands at %s, lifts at %s, returns to %s" %
				[start, lift, land])
		var step := 0.0001
		var leaving := (WalkLocomotion.foot_path(stance + step, stance, reach, clearance).x - lift.x) / step
		var arriving := (land.x - WalkLocomotion.foot_path(1.0 - step, stance, reach, clearance).x) / step
		# The stance carries the foot back under the hip at the body's speed, so a
		# foot standing still over the ground moves at exactly that rate here.
		if absf(leaving - stance_speed) > 0.02 * absf(stance_speed) \
				or absf(arriving - stance_speed) > 0.02 * absf(stance_speed):
			return _fail(("a foot skids at the ends of its swing: it moves at %.3f leaving and %.3f " +
				"arriving, not the stance's %.3f") % [leaving, arriving, stance_speed])
		var top := WalkLocomotion.foot_path(stance + 0.5 * (1.0 - stance), stance, reach, clearance)
		if not is_equal_approx(top.y, clearance):
			return _fail("the swing tops out at %.3f m, not its %.3f m clearance" % [top.y, clearance])
		for i in 200:
			var u := float(i) / 200.0
			var here := WalkLocomotion.foot_path(u, stance, reach, clearance)
			var next := WalkLocomotion.foot_path(u + 0.005, stance, reach, clearance)
			if here.y < 0.0 or here.distance_to(next) > 0.05:
				return _fail("the foot path dips below the ground or jumps near u=%.3f (%s -> %s)" %
					[u, here, next])
	return true


## 2. The swung gait had the left leg furthest back at a quarter phase, and a
## fixed-phase capture names moments by phase; the solved gait keeps that meaning.
func _check_lift_off_phase() -> bool:
	for stance: float in [0.25, 0.19]:
		var left := WalkLocomotion.cycle_position(TAU * 0.25, stance, false)
		var right := WalkLocomotion.cycle_position(TAU * 0.75, stance, true)
		if not is_equal_approx(left, stance) or not is_equal_approx(right, stance):
			return _fail("feet do not lift at a quarter and three quarters of the cycle: left at u=%.3f, right at u=%.3f of stance %.2f" %
				[left, right, stance])
	return true


## 3. The law of cosines, read back through forward kinematics.
func _check_solver() -> bool:
	var upper := 0.39
	var lower := 0.40
	for target: Vector2 in [Vector2(0.0, -0.74), Vector2(0.3, -0.7), Vector2(-0.3, -0.7), Vector2(0.1, -0.5)]:
		var solved := WalkLocomotion.solve_leg(upper, lower, target)
		var knee := Vector2(upper * sin(solved.x), -upper * cos(solved.x))
		var ankle := knee + Vector2(lower * sin(solved.y), -lower * cos(solved.y))
		if ankle.distance_to(target) > POSITION_EPSILON_M:
			return _fail("the leg solve misses %s by %.4f m" % [target, ankle.distance_to(target)])
		if solved.x <= solved.y:
			return _fail("the knee bends backwards reaching %s (thigh %.1f deg, shin %.1f deg)" %
				[target, rad_to_deg(solved.x), rad_to_deg(solved.y)])
	return true


## One track, with the right foot half a turn later. The contact cue is
## shared by the old swing and the new rolling step, independent of stride.
func _support_cycle(side: int, sample: int) -> float:
	return MID_SUPPORT + 0.5 * side + SUPPORT_HALF_WIDTH * (float(sample) / 4.0 - 1.0)


func _in_support(phase: float, side: int) -> bool:
	var centre := MID_SUPPORT + 0.5 * side
	return absf(fposmod(phase / TAU - centre + 0.5, 1.0) - 0.5) <= SUPPORT_HALF_WIDTH


func _check_contact(subject: Dictionary, sprint: bool) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var stride := WalkLocomotion.RUN_STRIDE_LENGTH_M if sprint else WalkLocomotion.STRIDE_LENGTH_M
	var forward: Vector3 = animator.get("_forward")
	for k in 2:
		var suffix := "_l" if k == 0 else "_r"
		var foot := skeleton.find_bone("foot" + suffix)
		var toe := skeleton.find_bone("ball" + suffix)
		var standing := skeleton.get_bone_global_rest(foot).origin.y
		var ankle_lock := Vector3.ZERO
		var toe_lock := Vector3.ZERO
		# Measure BOTH markers in 3D. A skidding, rotating or sinking foot
		# cannot pass by keeping its ankle height constant.
		for i in 9:
			var cycle := _support_cycle(k, i)
			animator.apply_phase(TAU * cycle, sprint)
			var travel := forward * cycle * stride
			var ankle := skeleton.get_bone_global_pose(foot).origin + travel
			var ball := skeleton.get_bone_global_pose(toe).origin + travel
			if absf(ankle.y - standing) > POSITION_EPSILON_M:
				return _fail("foot%s support height error %.4f m at %.3f" % [suffix, ankle.y - standing, cycle])
			if i == 0:
				ankle_lock = ankle
				toe_lock = ball
			var slip := maxf(ankle.distance_to(ankle_lock), ball.distance_to(toe_lock))
			if slip > POSITION_EPSILON_M:
				return _fail("foot%s ankle/ball drift %.4f m over the ground at %.3f" % [suffix, slip, cycle])
		# Include the seam. A jump of 5 cm in 1/400 of a stride is faster
		# than the free leg should ever move, even at full extension.
		var high := 0.0
		var down := 0
		var previous := Vector3.ZERO
		for i in CONTACT_SAMPLES + 1:
			animator.apply_phase(TAU * i / CONTACT_SAMPLES, sprint)
			var ankle := skeleton.get_bone_global_pose(foot).origin
			if not ankle.is_finite() or (i > 0 and ankle.distance_to(previous) > 0.05):
				return _fail("foot%s teleported at %d/%d" % [suffix, i, CONTACT_SAMPLES])
			previous = ankle
			var rise := ankle.y - standing
			if rise < -CONTACT_LIFT_M:
				return _fail("foot%s sank %.3f m at %d" % [suffix, -rise, i])
			if rise <= CONTACT_LIFT_M and i < CONTACT_SAMPLES:
				down += 1
			high = maxf(high, rise)
		if down < CONTACT_SAMPLES * 0.10 or high < (0.15 if sprint else 0.07):
			return _fail("foot%s has %d/%d support samples and %.3f m clearance" %
				[suffix, down, CONTACT_SAMPLES, high])
	return true


## 4d. The breathing idle rolls the pelvis to shift the body's weight. A planted
## leg must not follow the roll: it would swing the foot sideways across the
## ground. What remains is the hip joint moving a few millimetres with the pelvis.
func _check_idle_roll(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var pelvis := skeleton.find_bone("pelvis")
	var pelvis_rest := skeleton.get_bone_rest(pelvis).basis.get_rotation_quaternion()
	var foot := skeleton.find_bone("foot_l")
	var worst := 0.0
	# The weight shift peaks a quarter and three quarters of the way round its loop.
	for t: float in [BreathingIdle.SHIFT_PERIOD * 0.25, BreathingIdle.SHIFT_PERIOD * 0.75]:
		for i in 5:
			var phase := TAU * _support_cycle(0, i * 2)
			skeleton.set_bone_pose_rotation(pelvis, pelvis_rest)
			animator.apply_phase(phase)
			var still := skeleton.get_bone_global_pose(foot).origin
			BreathingIdle.apply_at(skeleton, t)
			animator.apply_phase(phase)
			var rolled := skeleton.get_bone_global_pose(foot).origin
			worst = maxf(worst, (rolled - still).length())
	skeleton.set_bone_pose_rotation(pelvis, pelvis_rest)
	if worst > IDLE_TOLERANCE_M:
		return _fail("the breathing idle's pelvis roll moves a planted ankle %.4f m, more than the %.3f m the hip itself moves" %
			[worst, IDLE_TOLERANCE_M])
	print("idle: the weight shift moves a planted ankle at most %.4f m" % worst)
	return true


## 4e. Pressing or releasing sprint mid-stride must not skid a planted foot. Each
## gait's foot path holds the ground only while the phase advances at its own
## stride's rate, so through the blend it must advance at the blended stride.
## Measured the way the drive measures contact slip: over ticks where the same
## foot is down at both ends, how far it moves over the ground against how far
## the body moves.
func _check_blend_holds(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var forward: Vector3 = animator.get("_forward")
	var feet: Array[int] = [skeleton.find_bone("foot_l"), skeleton.find_bone("foot_r")]
	var rests: Array[float] = []
	for foot in feet:
		rests.append(skeleton.get_bone_global_rest(foot).origin.y)
	var travelled := 0.0
	var worst := 0.0
	var was_down := [false, false]
	var was_at := [0.0, 0.0]
	# A settled walk, then the sprint press and the release, each measured
	# across the blend and a little past it.
	for segment: Array in [[false, 1.0, false], [true, BLEND_WINDOW_S, true], [false, BLEND_WINDOW_S, true]]:
		var sprinting: bool = segment[0]
		var slip := 0.0
		var path := 0.0
		for _tick in int(float(segment[1]) / BLEND_DT):
			animator.advance_motion(BLEND_SPEED, true, sprinting, BLEND_DT)
			travelled += BLEND_SPEED * BLEND_DT
			for k in feet.size():
				var ankle := skeleton.get_bone_global_pose(feet[k]).origin
				var down: bool = ankle.y - rests[k] <= CONTACT_LIFT_M
				var at := ankle.dot(forward) + travelled
				if segment[2] and down and was_down[k]:
					slip += absf(at - float(was_at[k]))
					path += BLEND_SPEED * BLEND_DT
				was_down[k] = down
				was_at[k] = at
		if segment[2]:
			if path <= 0.0:
				return _fail("no foot stayed down through a gait change, so its slip was never measured")
			worst = maxf(worst, slip / path)
	animator.advance_motion(0.0, true, false, BLEND_DT)
	if worst > MAX_BLEND_SLIP:
		return _fail("a planted foot moves at %.0f%% of body speed through a gait change, above %.0f%%" %
			[worst * 100.0, MAX_BLEND_SLIP * 100.0])
	print("blend: a planted foot moves at most %.1f%% of body speed through a gait change" % (worst * 100.0))
	return true


## 6. The run's spring: its stance leg stops short of straight.
func _check_running_knee_bends(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	for side: String in ["l", "r"]:
		var hip := skeleton.find_bone("thigh_" + side)
		var knee := skeleton.find_bone("calf_" + side)
		var ankle := skeleton.find_bone("foot_" + side)
		for i in PHASE_SAMPLES:
			animator.apply_phase(TAU * float(i) / PHASE_SAMPLES, true)
			var upper := skeleton.get_bone_global_pose(knee).origin - skeleton.get_bone_global_pose(hip).origin
			var lower := skeleton.get_bone_global_pose(ankle).origin - skeleton.get_bone_global_pose(knee).origin
			var flexion := rad_to_deg(upper.angle_to(lower))
			if flexion < MIN_RUN_KNEE_FLEX_DEG:
				return _fail("the run straightens its %s knee to %.1f deg of flexion at sample %d" %
					[side, flexion, i])
	return true


## Support lowers the pelvis. Check the lowest point on the moving body
## rather than requiring it to hold one constant height through flight.
func _check_pelvis_drop(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var pelvis := skeleton.find_bone("pelvis")
	var rest_height := skeleton.get_bone_global_rest(pelvis).origin.y
	for sprint: bool in [false, true]:
		var deepest := 0.0
		for i in PHASE_SAMPLES:
			animator.apply_phase(TAU * i / PHASE_SAMPLES, sprint)
			deepest = maxf(deepest, rest_height - skeleton.get_bone_global_pose(pelvis).origin.y)
		if deepest < 0.02 or deepest > 0.2:
			return _fail("pelvis drop %.4f m out of range (sprint %s)" % [deepest, sprint])
	for _settle in 30:
		animator.advance_motion(0.0, true, false, 1.0 / 60.0)
	var standing_height := skeleton.get_bone_global_pose(pelvis).origin.y
	if absf(standing_height - rest_height) > 0.05:
		return _fail("standing still leaves the pelvis crouched")
	animator.apply_jump(Player.JUMP_VELOCITY)
	var jump := skeleton.get_bone_global_pose(pelvis).origin.y
	animator.apply_phase(0.3, true)
	animator.apply_jump(Player.JUMP_VELOCITY)
	if absf(skeleton.get_bone_global_pose(pelvis).origin.y - jump) > POSITION_EPSILON_M:
		return _fail("jump height depends on the preceding gait")
	return true


## 9a. On a slope the ground under a planted foot is not the body's own ground
## plane: ahead it is higher and behind it is lower. A foot planted on that plane
## sank into the uphill and hung over the downhill (#909). `across` tilts the
## slope sideways instead, so the two feet stand at different heights; `moved`
## turns, scales and lifts the body first, so a mix-up between skeleton and
## world space cannot pass.
func _check_slope_plant(subject: Dictionary, running: bool, across: bool = false, moved: bool = false) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var body: Node3D = subject["body"]
	var kept := _place_body(body, moved)
	var to_world := skeleton.global_transform
	var forward: Vector3 = animator.get("_forward")
	var uphill: Vector3 = animator.get("_lateral") if across else forward
	var slope := _slope(skeleton, uphill)
	var stride := WalkLocomotion.RUN_STRIDE_LENGTH_M if running else WalkLocomotion.STRIDE_LENGTH_M
	var gait := "%s%s%s" % ["run" if running else "walk", " across the slope" if across else "",
		" (turned, scaled and lifted)" if moved else ""]
	var feet := [skeleton.find_bone("foot_l"), skeleton.find_bone("foot_r")]
	var pelvis := skeleton.find_bone("pelvis")
	var standing: Array[float] = []
	for foot: int in feet:
		standing.append((to_world * skeleton.get_bone_global_rest(foot).origin).y - to_world.origin.y)
	animator.ground_height = slope
	var problem := ""
	var deepest := 0.0
	for k in feet.size():
		var ground_position := NAN
		for i in 9:
			var cycle := _support_cycle(k, i)
			animator.apply_phase(TAU * cycle, running)
			var local := skeleton.get_bone_global_pose(feet[k]).origin
			var ankle := to_world * local
			var off_plane := ankle.y - to_world.origin.y - standing[k]
			deepest = maxf(deepest, absf(off_plane))
			var clearance := ankle.y - float(slope.call(ankle.x, ankle.z))
			if absf(clearance - standing[k]) > POSITION_EPSILON_M:
				problem = "on a slope the %s's planted ankle sits %.4f m off its standing height above the ground at %.3f of the cycle" % [
					gait, clearance - standing[k], cycle]
				break
			var over_ground := local.dot(forward) + cycle * stride
			if is_nan(ground_position):
				ground_position = over_ground
			elif absf(over_ground - ground_position) > POSITION_EPSILON_M:
				problem = "on a slope the %s's planted foot slides %.4f m over the ground at %.3f of the cycle" % [
					gait, over_ground - ground_position, cycle]
				break
		if not problem.is_empty():
			break
	if problem.is_empty() and deepest < (0.008 if across else 0.015):
		problem = "the slope moved the %s's planted feet only %.4f m off the body's plane, so it tested nothing" % [gait, deepest]
	if problem.is_empty():
		var down := 0
		var pelvis_low := INF
		var pelvis_high := -INF
		for i in CONTACT_SAMPLES:
			animator.apply_phase(TAU * float(i) / CONTACT_SAMPLES, running)
			var hips := (to_world * skeleton.get_bone_global_pose(pelvis).origin).y
			pelvis_low = minf(pelvis_low, hips)
			pelvis_high = maxf(pelvis_high, hips)
			for k in feet.size():
				var ankle := to_world * skeleton.get_bone_global_pose(feet[k]).origin
				if ankle.y - float(slope.call(ankle.x, ankle.z)) - standing[k] <= CONTACT_LIFT_M:
					down += 1
					break
		var share := float(down) / CONTACT_SAMPLES
		# A rigid sole can hold while the whole body rises and falls.
		# Ground contact must survive on the slope, even as the heel rolls.
		if pelvis_high - pelvis_low > 0.18:
			problem = "on a slope the %s bobs the pelvis %.4f m over a cycle" % [gait, pelvis_high - pelvis_low]
		elif share < 0.20:
			problem = "on a slope the %s keeps a foot down for only %.1f%% of the cycle" % [gait, share * 100.0]
		else:
			print("slope: the %s keeps a foot down for %.1f%% of the cycle (max height adjustment %.3f m)" % [
				gait, share * 100.0, deepest])
	animator.ground_height = Callable()
	body.transform = kept
	return problem.is_empty() or _fail(problem)


## 9b. A sample with no ground — a cave, the terrain's edge — and ground the body
## is not standing on — a rock, a ruin — must leave the flat-plane gait exactly
## as it was, never half-planted against a height that is not the floor.
func _check_unsampled_ground_keeps_plane(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var origin := skeleton.global_transform.origin
	var bones := [skeleton.find_bone("pelvis"), skeleton.find_bone("foot_l"), skeleton.find_bone("foot_r")]
	var phases := [0.0, 0.7, 1.9, 3.3, 4.6, 5.8]
	var flat: Array[Vector3] = []
	animator.ground_height = Callable()
	for running: bool in [false, true]:
		for phase: float in phases:
			animator.apply_phase(phase, running)
			for bone: int in bones:
				flat.append(skeleton.get_bone_global_pose(bone).origin)
	var providers := _off_ground_providers(origin.y)
	var problem := ""
	for label: String in providers:
		animator.ground_height = providers[label]
		var n := 0
		for running: bool in [false, true]:
			for phase: float in phases:
				animator.apply_phase(phase, running)
				for bone: int in bones:
					if not skeleton.get_bone_global_pose(bone).origin.is_equal_approx(flat[n]) and problem.is_empty():
						problem = "with %s, the %s at phase %.1f moved off the flat-plane pose" % [
							label, "run" if running else "walk", phase]
					n += 1
	animator.ground_height = Callable()
	return problem.is_empty() or _fail(problem)


## Ground the feet must not plant on: none anywhere, ground well below the body
## (a ledge), and a sample that is not a height. Keyed by what each one is.
func _off_ground_providers(body_y: float) -> Dictionary:
	return {
		"no ground anywhere": func(_x: float, _z: float) -> float: return NAN,
		"ground well below the body": func(_x: float, _z: float) -> float: return body_y - 0.5,
		"not a number": func(_x: float, _z: float) -> Variant: return "high",
	}


## For a `moved` check, turn, scale and lift the body so a mix-up between
## skeleton and world space cannot pass. Returns the transform to put back.
func _place_body(body: Node3D, moved: bool) -> Transform3D:
	var kept := body.transform
	if moved:
		body.transform = Transform3D(Basis(Vector3.UP, 2.3).scaled(Vector3.ONE * 1.1), Vector3(3.0, 0.5, -2.0))
	return kept


## A plane through the body's own ground point that rises `SLOPE_RISE` per metre
## along the body's forward direction.
func _slope(skeleton: Skeleton3D, forward: Vector3) -> Callable:
	var to_world := skeleton.global_transform
	var uphill := to_world.basis * forward
	uphill.y = 0.0
	uphill = uphill.normalized()
	var origin := to_world.origin
	return func(x: float, z: float) -> float:
		return origin.y + SLOPE_RISE * ((x - origin.x) * uphill.x + (z - origin.z) * uphill.z)


## 9c. Ground that appears or disappears mid-stride — a cave mouth, the terrain's
## edge — eases the feet and pelvis between the terrain and the flat plane. A
## hard switch moved the pelvis by the whole downhill drop in one tick.
func _check_ground_fades(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var to_world := skeleton.global_transform
	var pelvis := skeleton.find_bone("pelvis")
	var slope := _slope(skeleton, animator.get("_forward") as Vector3)
	var none := func(_x: float, _z: float) -> float: return NAN
	# Subtract the same motion on a plane. This isolates terrain easing
	# while the pelvis rises and falls naturally through the stride.
	var limit := WalkLocomotion.MAX_GROUND_OFFSET_M * BLEND_DT / WalkLocomotion.GROUND_BLEND_SECONDS + POSITION_EPSILON_M
	var worst := 0.0
	var sloped_drop := 0.0
	var problem := ""
	var plain: Array[float] = []
	for on_terrain: bool in [false, true]:
		animator.ground_height = Callable()
		for _tick in int(0.4 / BLEND_DT):
			animator.advance_motion(0.0, true, false, BLEND_DT)
		var previous := NAN
		var frame := 0
		for provider: Callable in [slope, none, slope]:
			animator.ground_height = provider if on_terrain else none
			for tick in int(0.4 / BLEND_DT):
				animator.advance_motion(BLEND_SPEED, true, false, BLEND_DT)
				var hips := (to_world * skeleton.get_bone_global_pose(pelvis).origin).y
				if not on_terrain:
					plain.append(hips)
					continue
				var change := hips - plain[frame]
				frame += 1
				if not is_nan(previous):
					worst = maxf(worst, absf(change - previous))
				previous = change
			if on_terrain and provider == slope:
				sloped_drop = maxf(sloped_drop, -previous)
			elif on_terrain and absf(previous) > POSITION_EPSILON_M:
				problem = "after the ground disappeared the pelvis kept %.4f m of terrain drop" % -previous
	animator.advance_motion(0.0, true, false, BLEND_DT)
	animator.ground_height = Callable()
	if problem.is_empty() and sloped_drop < 0.02:
		problem = "the slope lowered the walking pelvis only %.4f m, so the fade tested nothing" % sloped_drop
	if problem.is_empty() and worst > limit:
		problem = "the pelvis moved %.4f m in one tick as the ground came and went, above %.4f m" % [worst, limit]
	return problem.is_empty() or _fail(problem)


## 10a. Standing still on a slope, each foot rests its standing height above the
## ground under it (#1638), across the slope (the two feet at different heights)
## and along it, with the body turned, scaled and lifted as in 9a.
func _check_standing_plant(subject: Dictionary, across: bool, moved: bool = false) -> bool:
	var kept := _place_body(subject["body"], moved)
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var slope := _slope(skeleton, animator.get("_lateral" if across else "_forward") as Vector3)
	var to_world := skeleton.global_transform
	var label := "standing %s the slope%s" % ["across" if across else "along", " (turned, scaled and lifted)" if moved else ""]
	var feet := [skeleton.find_bone("foot_l"), skeleton.find_bone("foot_r")]
	var standing: Array[float] = []
	for foot: int in feet:
		standing.append((to_world * skeleton.get_bone_global_rest(foot).origin).y - to_world.origin.y)
	animator.ground_height = slope
	for _tick in int(0.4 / BLEND_DT):
		animator.advance_motion(0.0, true, false, BLEND_DT)
	var problem := ""
	var apart := 0.0
	var error := 0.0
	var grounds: Array[float] = []
	for k in feet.size():
		var ankle := to_world * skeleton.get_bone_global_pose(feet[k]).origin
		var under := float(slope.call(ankle.x, ankle.z))
		grounds.append(under)
		var clearance := ankle.y - under
		error = maxf(error, absf(clearance - standing[k]))
		apart = maxf(apart, absf(ankle.y - to_world.origin.y - standing[k]))
		if absf(clearance - standing[k]) > STANDING_TOLERANCE_M and problem.is_empty():
			problem = "%s, the %s ankle sits %.4f m off its standing height above the ground under it" % [
				label, "right" if k == 1 else "left", clearance - standing[k]]
	if problem.is_empty() and across and absf(grounds[0] - grounds[1]) < 0.02:
		problem = "%s, the ground under the two feet differs only %.4f m, so it tested nothing" % [label, absf(grounds[0] - grounds[1])]
	if problem.is_empty() and across and apart < 0.01:
		problem = "%s, the feet moved only %.4f m off the body's plane, so it tested nothing" % [label, apart]
	if problem.is_empty():
		print("standing: %s, each ankle rests within %.2f mm of its standing height above the ground (feet up to %.3f m off the body's plane)" % [
			label, error * 1000.0, apart])
	animator.ground_height = Callable()
	animator.advance_motion(0.0, true, false, BLEND_DT)
	(subject["body"] as Node3D).transform = kept
	return problem.is_empty() or _fail(problem)


## 10b. On flat ground at the body's plane, with no ground, with ground the body
## is not standing on, and with no gait opted in, the standing pose is the rest
## pose bit for bit: the standing pose ships today.
func _check_standing_keeps_rest(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var origin := skeleton.global_transform.origin
	animator.ground_height = Callable()
	# Let any terrain plant left by an earlier check ease out first.
	for _tick in int(0.4 / BLEND_DT):
		animator.advance_motion(0.0, true, false, BLEND_DT)
	var rest: Array[Transform3D] = []
	for bone in skeleton.get_bone_count():
		rest.append(skeleton.get_bone_pose(bone))
	var providers := _off_ground_providers(origin.y)
	providers["flat ground"] = func(_x: float, _z: float) -> float: return origin.y
	var problem := ""
	for label: String in providers:
		animator.ground_height = providers[label]
		for _tick in 3:
			animator.advance_motion(0.0, true, false, BLEND_DT)
		for bone in skeleton.get_bone_count():
			if skeleton.get_bone_pose(bone) != rest[bone] and problem.is_empty():
				problem = "standing on %s moved the %s off the rest pose" % [label, skeleton.get_bone_name(bone)]
	animator.ground_height = Callable()
	animator.advance_motion(0.0, true, false, BLEND_DT)
	return problem.is_empty() or _fail(problem)


## 10c. Walking off from a planted stand and stopping on the slope again must not
## pop the feet or the pelvis. What is
## bounded is the slope's share of each tick's move: the same sequence with no
## ground sampled is subtracted, leaving only the terrain plant, which may move
## no faster than its ease plus the ground passing under a moving foot.
func _check_standing_hands_over(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var to_world := skeleton.global_transform
	var slope := _slope(skeleton, animator.get("_lateral") as Vector3)
	var none := func(_x: float, _z: float) -> float: return NAN
	var bones := [skeleton.find_bone("pelvis"), skeleton.find_bone("foot_l"), skeleton.find_bone("foot_r")]
	var traces := {}
	for label: String in ["slope", "none"]:
		# Both runs start from the same settled rest pose.
		animator.ground_height = Callable()
		for _tick in int(0.4 / BLEND_DT):
			animator.advance_motion(0.0, true, false, BLEND_DT)
		animator.ground_height = slope if label == "slope" else none
		var trace: Array[Array] = []
		for speed: float in [0.0, BLEND_SPEED, 0.0]:
			for _tick in int(0.3 / BLEND_DT):
				animator.advance_motion(speed, true, false, BLEND_DT)
				var heights: Array[float] = []
				for bone: int in bones:
					heights.append((to_world * skeleton.get_bone_global_pose(bone).origin).y)
				trace.append(heights)
		traces[label] = trace
		animator.ground_height = Callable()
		animator.advance_motion(0.0, true, false, BLEND_DT)
	var ease := WalkLocomotion.MAX_GROUND_OFFSET_M * BLEND_DT / WalkLocomotion.GROUND_BLEND_SECONDS
	# The slope here runs across the body, so a foot moving forward stays at one
	# ground height; the bound is the ease alone, plus a millimetre.
	var limit := ease + POSITION_EPSILON_M
	var worst := 0.0
	var worst_at := ""
	var sloped: Array = traces["slope"]
	var plain: Array = traces["none"]
	for tick in range(1, sloped.size()):
		for n in bones.size():
			var share := absf((sloped[tick][n] - sloped[tick - 1][n]) - (plain[tick][n] - plain[tick - 1][n]))
			if share > worst:
				worst = share
				worst_at = "%s at tick %d" % [skeleton.get_bone_name(bones[n]), tick]
	if worst > limit:
		return _fail("starting or stopping on a slope moved the %s %.4f m in one tick beyond the flat-ground move, above %.4f m" % [
			worst_at, worst, limit])
	print("standing: walking off and stopping on a slope moves the feet and pelvis at most %.4f m a tick beyond flat ground (bound %.4f m)" % [worst, limit])
	return true


## 9c, per foot (#1639). Across the slope each foot stands at one ground height
## while it walks, so after subtracting the same walk with no ground sampled what
## is left of each tick's move is the terrain plant alone, which may move no
## faster than its ease. The ground comes and goes for both feet, then for the
## left foot only. Meanwhile the pelvis eases at the feet's own rate, so a
## planted downhill foot never lifts during a fade.
func _check_ground_fades_feet(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var to_world := skeleton.global_transform
	var lateral := to_world.basis * (animator.get("_lateral") as Vector3)
	lateral.y = 0.0
	lateral = lateral.normalized()
	var origin := to_world.origin
	var slope := _slope(skeleton, animator.get("_lateral") as Vector3)
	var none := func(_x: float, _z: float) -> float: return NAN
	# Ground under the right half of the body only: the left foot has none.
	var right_only := func(x: float, z: float) -> float:
		var side := (x - origin.x) * lateral.x + (z - origin.z) * lateral.z
		return float(slope.call(x, z)) if side < 0.02 else NAN
	var feet := [skeleton.find_bone("foot_l"), skeleton.find_bone("foot_r")]
	var standing: Array[float] = []
	for foot: int in feet:
		standing.append((to_world * skeleton.get_bone_global_rest(foot).origin).y - origin.y)
	var plan: Array[Callable] = [slope, none, slope, right_only, slope]
	var traces := {}
	var problem := ""
	var lifted := 0.0
	var faded := 0
	for label: String in ["ground", "plane"]:
		animator.ground_height = Callable()
		for _tick in int(0.4 / BLEND_DT):
			animator.advance_motion(0.0, true, false, BLEND_DT)
		var trace: Array[Array] = []
		for provider: Callable in plan:
			animator.ground_height = provider if label == "ground" else none
			for _tick in int(0.3 / BLEND_DT):
				animator.advance_motion(BLEND_SPEED, true, false, BLEND_DT)
				var heights: Array[float] = []
				for foot: int in feet:
					heights.append((to_world * skeleton.get_bone_global_pose(foot).origin).y)
				trace.append(heights)
				if label != "ground":
					continue
				var weights: Array = animator.get("_ground_weights")
				var body_weight := float(animator.get("_ground_body_weight"))
				var lasts: Array = animator.get("_ground_last")
				if provider == none and body_weight > 0.0 and body_weight < 1.0:
					faded += 1
					if absf(body_weight - float(weights[0])) > 0.000001 and problem.is_empty():
						problem = "fading off the slope, the pelvis weight %.3f ran ahead of the feet's %.3f" % [
							body_weight, float(weights[0])]
				var phase := float(animator.get("_phase"))
				for k in feet.size():
					if not _in_support(phase, k):
						continue
					var expected := standing[k] + float(weights[k]) * float(lasts[k])
					lifted = maxf(lifted, heights[k] - origin.y - expected)
		traces[label] = trace
	animator.ground_height = Callable()
	animator.advance_motion(0.0, true, false, BLEND_DT)
	if problem.is_empty() and faded < int(0.8 * WalkLocomotion.GROUND_BLEND_SECONDS / BLEND_DT):
		problem = "the pelvis faded off the slope in %d ticks, faster than the feet's %.2f s" % [
			faded, WalkLocomotion.GROUND_BLEND_SECONDS]
	if problem.is_empty() and lifted > POSITION_EPSILON_M:
		problem = "a planted foot lifted %.4f m off its eased ground while the ground came and went" % lifted
	var limit := WalkLocomotion.MAX_GROUND_OFFSET_M * BLEND_DT / WalkLocomotion.GROUND_BLEND_SECONDS + POSITION_EPSILON_M
	var worst := 0.0
	var at := ""
	var grounded: Array = traces["ground"]
	var plane: Array = traces["plane"]
	for tick in range(1, grounded.size()):
		for k in feet.size():
			var share := absf((grounded[tick][k] - grounded[tick - 1][k]) - (plane[tick][k] - plane[tick - 1][k]))
			if share > worst:
				worst = share
				at = "%s ankle at tick %d" % ["right" if k == 1 else "left", tick]
	if problem.is_empty() and worst > limit:
		problem = "as the ground came and went the %s moved %.4f m beyond the flat gait in one tick, above %.4f m" % [at, worst, limit]
	if problem.is_empty():
		print("fade: each ankle moves at most %.4f m a tick beyond the flat gait (bound %.4f m), the pelvis fades with the feet over %d ticks, and no planted foot lifts" % [
			worst, limit, faded])
	return problem.is_empty() or _fail(problem)


## 9e. A raised stone's lip passing under the feet (#1639): flat ground with an
## 8 cm step a little ahead of the hips. Each foot's ground target, and the pelvis
## drop, move over several ticks at the ease instead of by the lip in one.
func _check_lip_eases(subject: Dictionary) -> bool:
	var animator: WalkLocomotion = subject["animator"]
	var skeleton: Skeleton3D = subject["skeleton"]
	var to_world := skeleton.global_transform
	var forward := to_world.basis * (animator.get("_forward") as Vector3)
	forward.y = 0.0
	forward = forward.normalized()
	var origin := to_world.origin
	var lip := func(x: float, z: float) -> float:
		var ahead := (x - origin.x) * forward.x + (z - origin.z) * forward.z
		return origin.y + (LIP_HEIGHT_M if ahead > 0.15 else 0.0)
	animator.ground_height = lip
	for _tick in int(0.4 / BLEND_DT):
		animator.advance_motion(0.0, true, false, BLEND_DT)
	var limit := WalkLocomotion.MAX_GROUND_OFFSET_M * BLEND_DT / WalkLocomotion.GROUND_BLEND_SECONDS + 0.000001
	var previous: Array = (animator.get("_ground_last") as Array).duplicate()
	previous.append(float(animator.get("_ground_lower_last")))
	var worst := 0.0
	var reached := 0.0
	for _tick in int(0.6 / BLEND_DT):
		animator.advance_motion(BLEND_SPEED, true, false, BLEND_DT)
		var now: Array = (animator.get("_ground_last") as Array).duplicate()
		now.append(float(animator.get("_ground_lower_last")))
		for n in now.size():
			worst = maxf(worst, absf(float(now[n]) - float(previous[n])))
			reached = maxf(reached, absf(float(now[n])))
		previous = now
	animator.ground_height = Callable()
	animator.advance_motion(0.0, true, false, BLEND_DT)
	if reached < 0.9 * LIP_HEIGHT_M:
		return _fail("the lip moved the feet only %.4f m, so it tested nothing" % reached)
	if worst > limit:
		return _fail("a %.2f m lip moved a ground target %.4f m in one tick, above %.4f m" % [LIP_HEIGHT_M, worst, limit])
	print("lip: a %.2f m lip moves each ground target at most %.4f m a tick (bound %.4f m)" % [LIP_HEIGHT_M, worst, limit])
	return true


## At running speed the last ground change on a slope can exceed the
## single-tick ease. Once on level stone the pelvis must stop following it.
func _check_grade_ends() -> bool:
	var gait := WalkLocomotion.new()
	gait.fit_steps = true
	gait._ground_step = 1.0 / (60.0 * WalkLocomotion.GROUND_BLEND_SECONDS)
	for height: float in [0.0, 0.03, 0.09, 0.15]:
		gait._without_steps(2, height)
	var drop := 0.0
	for tick in 60:
		drop = gait._without_steps(2, 0.15)
	gait.free()
	if not is_equal_approx(drop, 0.15):
		return _fail("pelvis still following the grade after 60 stationary ticks: %f" % drop)
	return true


## 9f. The body-on-ground tolerance follows the floor under the body (#1639): on
## level ground it is the margin alone, so a body standing 0.2 m up on a rock is
## not planted on the terrain inside it; on the steepest walkable floor it is the
## capsule's whole ride, as before.
func _check_tolerance_follows_floor() -> bool:
	var player := Player.new()
	var steepest := cos(player.floor_max_angle)
	var level := player.body_ground_tolerance_for(Vector3.UP)
	var gentle := player.body_ground_tolerance_for(Vector3(0.0, cos(deg_to_rad(10.0)), sin(deg_to_rad(10.0))))
	var worst := player.body_ground_tolerance_for(Vector3(0.0, steepest, sqrt(1.0 - steepest * steepest)))
	var airborne := player.body_ground_tolerance_for(Vector3.ZERO)
	player.free()
	var ride := CaveSystemGen.BODY_RADIUS * (1.0 / steepest - 1.0) + Player.BODY_GROUND_MARGIN_M
	if not is_equal_approx(level, Player.BODY_GROUND_MARGIN_M):
		return _fail("on level ground the tolerance is %.4f m, not the %.2f m margin" % [level, Player.BODY_GROUND_MARGIN_M])
	if gentle >= 0.2 - 0.01:
		return _fail("on a 10 degree floor the tolerance %.4f m still accepts a body 0.2 m up" % gentle)
	if not is_equal_approx(worst, ride) or not is_equal_approx(airborne, ride):
		return _fail("the steepest floor or no floor gives %.4f m / %.4f m, not the capsule ride %.4f m" % [worst, airborne, ride])
	print("tolerance: %.3f m on level ground, %.3f m at 10 degrees, %.3f m on the steepest floor" % [level, gentle, worst])
	return true


## 9d. A leg-length push raises the body root to keep the historical floor
## contact, so the root stands above the floor the soles touch. Flat ground at
## that floor must leave such a body's gait exactly as it is with no ground.
func _check_long_legs_keep_plane() -> bool:
	var recipe := _recipe.duplicate(true)
	# Versions before 5 refuse leg-length pushes.
	recipe["version"] = 5
	recipe["joint_push"] = {"thigh": 1.05, "calf": 1.05}
	var body := CharacterFactory.build(recipe)
	if body == null:
		return _fail("could not build a leg-length-pushed %s" % RECIPE_PATH)
	add_child(body)
	var animator := WalkLocomotion.new()
	add_child(animator)
	animator.bind(body)
	var skeleton := CharacterFactory.find_skeleton(body)
	var lift := body.position.y
	var problem := "" if lift > 0.01 else "the pushed legs lifted the body root only %.4f m, so this tested nothing" % lift
	var bones := [skeleton.find_bone("pelvis"), skeleton.find_bone("foot_l"), skeleton.find_bone("foot_r")]
	var floor_y := body.global_transform.origin.y - lift
	var flat := func(_x: float, _z: float) -> float: return floor_y
	for running: bool in [false, true]:
		for phase: float in [0.0, 1.2, 2.6, 4.1, 5.5]:
			animator.ground_height = Callable()
			animator.apply_phase(phase, running)
			var expected: Array[Vector3] = []
			for bone: int in bones:
				expected.append(skeleton.get_bone_global_pose(bone).origin)
			animator.ground_height = flat
			animator.apply_phase(phase, running)
			for n in bones.size():
				var moved := skeleton.get_bone_global_pose(bones[n]).origin.distance_to(expected[n])
				if moved > POSITION_EPSILON_M and problem.is_empty():
					problem = "flat ground at the floor moved a long-legged body's %s %.4f m in the %s" % [
						skeleton.get_bone_name(bones[n]), moved, "run" if running else "walk"]
	animator.free()
	body.free()
	return problem.is_empty() or _fail(problem)


## 8. Without the pelvis and feet there is nothing to plant against; the gaits
## switch off, but the permanent airborne arc must still pose the body.
func _check_incomplete_rig_keeps_jump() -> bool:
	var body := Node3D.new()
	var skeleton := Skeleton3D.new()
	body.add_child(skeleton)
	add_child(body)
	for bone_name: String in WalkLocomotion.DRIVEN_BONES:
		skeleton.add_bone(bone_name)
	var animator := WalkLocomotion.new()
	add_child(animator)
	animator.bind(body)
	var bound: bool = animator.get("_skeleton") != null
	var gaits_on: bool = animator.get("_legs_ready")
	var thigh := skeleton.find_bone("thigh_l")
	animator.advance_motion(0.0, false, false, 0.016, Player.JUMP_VELOCITY)
	var jumped := not skeleton.get_bone_pose_rotation(thigh).is_equal_approx(Quaternion.IDENTITY)
	animator.free()
	body.free()
	if not bound or not jumped:
		return _fail("a rig that cannot plant a foot lost its jump")
	if gaits_on:
		return _fail("a rig that cannot plant a foot kept a grounded gait enabled")
	return true


func _bound_subject() -> Dictionary:
	var body := CharacterFactory.build(_recipe)
	if body == null:
		_fail("could not build %s" % RECIPE_PATH)
		return {}
	add_child(body)
	var animator := WalkLocomotion.new()
	add_child(animator)
	animator.bind(body)
	if not animator.get("_legs_ready"):
		animator.free()
		body.free()
		_fail("the shipped rig did not bind with planted legs and both gaits")
		return {}
	return {"body": body, "animator": animator, "skeleton": CharacterFactory.find_skeleton(body)}


func _fail(message: String) -> bool:
	print("TEST FAIL — " + message)
	push_error("planted_feet_test: " + message)
	get_tree().quit(1)
	return false
