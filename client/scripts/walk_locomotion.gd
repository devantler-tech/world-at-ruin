class_name WalkLocomotion
extends Node
## Fixed-step controller for the kit. The camera, capsule and saves never
## consume pose data. Phase integrates horizontal distance divided by the
## current stride. Neither wall time nor render rate advances a moving step.
##
## The public walk/run capture endpoints are still ordinary travel (6) and
## sprint (10.5). Slow analog motion uses the actual walk clip. All three
## use the same feet and the same contact-centred clock.

const STRIDE_LENGTH_M := 4.1
const RUN_STRIDE_LENGTH_M := 4.9
const MIN_WALK_SPEED := 0.04
const GAIT_BLEND_SECONDS := 0.24
const POSE_EDGE_BLEND_SECONDS := 0.18
const MAX_GROUND_OFFSET_M := 0.30
const BODY_ON_GROUND_M := 0.2
const GROUND_BLEND_SECONDS := 0.15
const JUMP_REFERENCE_SPEED := 7.2
const DRIVEN_BONES := ["thigh_l", "thigh_r", "calf_l", "calf_r",
	"upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r"]

# Heights, in metres below standing pelvis. Start at maximum support.
const WALK_DROP := [0.008, 0.016, 0.040, 0.061, 0.068, 0.056, 0.040, 0.021, 0.008]
const RUN_DROP := [0.102, 0.095, 0.061, 0.026, 0.008, 0.021, 0.058, 0.089, 0.102]
const SWAY := [1.0, 0.87, 0.52, -0.07, -0.53, -0.85, -1.0, -0.87, -0.52, 0.07, 0.53, 0.85, 1.0]
const LANDING := [0.0, 0.76, 1.0, 0.82, 0.48, 0.22, 0.07, 0.0]
const RAD := PI / 180.0

var ground_height: Callable
# The raised-stone path fits an actual, rigid shoe outline after the pose.
# Predicted actors defer that pass until the interpolated root is known.
const ShoeSupport := preload("res://scripts/stone_soles.gd")
var fit_steps := false
var sole_support: Callable
var _soles: ShoeSupport
var _lift := Vector2.ZERO
var _walk_reach := 0.385
var _run_reach := 0.385
var stationary := false
var body_ground_tolerance := BODY_ON_GROUND_M
var _body: Node3D
var _skeleton: Skeleton3D
var _idle: BreathingIdle
var _pose: HumanPose
var _legs_ready := false
var _root_lift := 0.0
var _phase := 0.0
var _run_blend := 0.0
var _travel_blend := 0.0
var _stride := 1.42
var _jog := 0.0
var _speed := 0.0
var _drive := 0.0
var _turn := 0.0
var _heading := NAN
var _brake_time := 1.0
var _brake_heading := 0.0
var _front := 0
var _support: Vector3
var _exit: Vector3
var _lateral := Vector3.LEFT
var _forward := Vector3.BACK
var _was_grounded := true
var _has_pose := false
var _air_time := 0.0
var _landing_time := 1.0
var _impact := 0.0
var _last_vertical := 0.0
var _takeoff: Array[Quaternion] = []
var _takeoff_at: Vector3
var _ground_weights: Array[float] = [0.0, 0.0]
var _ground_last: Array[float] = [0.0, 0.0]
var _ground_lower := 0.0
var _ground_lower_last := 0.0
var _ground_body_weight := 0.0
var _ground_previous: Array[float] = [NAN, NAN, NAN]
var _ground_step := INF


func _physics_process(delta: float) -> void:
	if _idle != null:
		_idle.step_clock(delta)
	if stationary:
		advance_motion(0.0, true, false, delta)


func settled() -> bool:
	return _travel_blend <= 0.0


func bind(body: Node3D) -> void:
	_soles = null
	_lift = Vector2.ZERO
	_body = body
	_skeleton = CharacterFactory.find_skeleton(body)
	_root_lift = body.position.y if body != null else 0.0
	_legs_ready = false
	_phase = 0.0
	_travel_blend = 0.0
	_run_blend = 0.0
	_speed = 0.0
	_drive = 0.0
	_turn = 0.0
	_heading = NAN
	_brake_time = 1.0
	_has_pose = false
	_was_grounded = true
	_landing_time = 1.0
	_impact = 0.0
	_ground_previous.fill(NAN)
	_ground_weights.fill(0.0)
	_ground_body_weight = 0.0
	if _skeleton == null:
		push_error("WalkLocomotion needs a character skeleton")
		return
	for bone: String in DRIVEN_BONES:
		if _skeleton.find_bone(bone) < 0:
			push_error("Missing locomotion bone " + bone)
			_skeleton = null
			return
	for bone: String in ["pelvis","foot_l","foot_r","ball_l","ball_r","head","neck_01","spine_03"]:
		if _skeleton.find_bone(bone) < 0:
			return
	_idle = body.get_node_or_null("BreathingIdle") as BreathingIdle
	if _idle != null:
		_idle.controlled = true
	_pose = _idle.pose if _idle != null and _idle.pose != null else HumanPose.new(_skeleton)
	_legs_ready = true
	if fit_steps:
		_fit_step_shoes()


# A few cloth shoe vertices also follow the calf. Millimetres of relative
# motion can carry them over a high lip outside the rigid support outline.
# Keep the rest-space fit and use the foot transform for that weight on
# the stepped path. Duplicate only the item's skin, never the source mesh.
func _fit_step_shoes() -> void:
	var item := _skeleton.get_node_or_null(CharacterFactory.EQUIP_PREFIX + "shoes_cloth") as MeshInstance3D
	if item == null or item.skin == null:
		return
	var skin := item.skin.duplicate() as Skin
	for slot in skin.get_bind_count():
		var bone := skin.get_bind_bone(slot)
		if bone < 0:
			bone = _skeleton.find_bone(skin.get_bind_name(slot))
		if bone < 0:
			continue
		var key := _skeleton.get_bone_name(bone)
		if key != "calf_l" and key != "calf_r":
			continue
		var name_key := "foot_l" if key == "calf_l" else "foot_r"
		var foot := _skeleton.find_bone(name_key)
		var rest := _skeleton.get_bone_global_rest(bone) * skin.get_bind_pose(slot)
		skin.set_bind_pose(slot, _skeleton.get_bone_global_rest(foot).affine_inverse() * rest)
		skin.set_bind_name(slot, name_key)
		skin.set_bind_bone(slot, foot)
	item.skin = skin


static func stride_for(speed: float) -> float:
	# Two footfalls per stride. Shorten steps at the edge of the stick.
	if speed < 1.6:
		return lerpf(0.52, 1.42, speed / 1.6)
	if speed < 2.5:
		return lerpf(1.42, 1.92, (speed - 1.6) / 0.9)
	if speed < 6.0:
		return lerpf(1.92, STRIDE_LENGTH_M, (speed - 2.5) / 3.5)
	return lerpf(STRIDE_LENGTH_M, RUN_STRIDE_LENGTH_M, clampf((speed - 6.0) / 4.5, 0.0, 1.0))


func advance_motion(horizontal_speed: float, grounded: bool, _sprinting: bool, delta: float, vertical_speed: float = 0.0, fit_now: bool = true) -> void:
	if _skeleton == null:
		return
	var dt := maxf(delta, 0.0)
	_lift = Vector2.ZERO
	if not grounded:
		_brake_time = 1.0
		_flight(vertical_speed, dt)
		_last_vertical = vertical_speed
		_was_grounded = false
		_has_pose = true
		if fit_now and fit_steps:
			place_shoes(false)
		return
	if not _legs_ready:
		return
	var speed := maxf(0.0, horizontal_speed)
	if not _was_grounded:
		_capture_edge()
		_impact = clampf(-_last_vertical / JUMP_REFERENCE_SPEED, 0.0, 1.15)
		_landing_time = 0.0
		_phase = TAU * 0.095 if speed >= MIN_WALK_SPEED else 0.0
		_travel_blend = 1.0 if speed >= MIN_WALK_SPEED else 0.0
	_landing_time += dt
	var yaw := 0.0
	if _skeleton.is_inside_tree():
		var facing := _skeleton.global_basis.z
		yaw = atan2(facing.x, facing.z)
	var spin := angle_difference(_heading, yaw) if is_finite(_heading) else 0.0
	_heading = yaw
	_turn = lerpf(_turn, clampf(spin / maxf(0.001, dt * 6.0), -1.0, 1.0), minf(dt * 14.0, 1.0))
	var effort := clampf((speed - _speed) / maxf(dt * 35.0, 0.001), -1.0, 1.0) if _has_pose else 0.0
	_drive = lerpf(_drive, effort, minf(dt * 13.0, 1.0))
	_brake(speed, dt)
	_speed = speed
	var moving := speed >= MIN_WALK_SPEED
	if moving:
		_stride = stride_for(speed)
		_jog = smoothstep(2.0, 3.1, speed)
		var sprint := smoothstep(6.0, 10.5, speed)
		_run_blend = move_toward(_run_blend, sprint, dt / GAIT_BLEND_SECONDS) if _has_pose else sprint
		if speed >= 6.0:
			_stride = lerpf(STRIDE_LENGTH_M, RUN_STRIDE_LENGTH_M, _run_blend)
		# Shorter, quicker steps under an aged torso. Four metres per
		# cycle at travel speed, with a larger reduction at walking pace.
		var shorter := lerpf(0.060, 0.100, _jog) - 0.0125 * _run_blend
		_stride -= shorter * clampf(_pose.age / 0.85, 0.0, 1.0) * minf(1.0, speed / 1.6)
		_phase = fposmod(_phase + TAU * speed * dt / _stride, TAU)
	var blend_step := dt / POSE_EDGE_BLEND_SECONDS if _has_pose else 1.0
	_travel_blend = move_toward(_travel_blend, 1.0 if moving else 0.0, blend_step)
	if _travel_blend <= 0.0:
		_drive = 0.0
		_turn = 0.0
		_run_blend = 0.0
		_phase = 0.0
	_ground_step = dt / GROUND_BLEND_SECONDS if _has_pose and _was_grounded else INF
	_has_pose = true
	_was_grounded = true
	_ground_pose(smoothstep(0.0, 1.0, _travel_blend))
	if not _takeoff.is_empty():
		_edge(_landing_time, 0.10)
	_ground_step = INF
	if fit_now and fit_steps:
		place_shoes(true)


func place_shoes(grounded: bool) -> void:
	if _legs_ready and ground_height.is_valid() and sole_support.is_valid() and _has_pose:
		if _soles == null:
			_soles = ShoeSupport.new(_skeleton)
		_soles.place(ground_height, sole_support, _lift, grounded, _forward)


func apply_phase(phase: float, running: bool = false) -> void:
	apply_blended_phase(phase, 1.0 if running else 0.0)


func apply_blended_phase(phase: float, run_weight: float, travel_weight: float = 1.0) -> void:
	if not _legs_ready:
		return
	_phase = fposmod(phase, TAU)
	_brake_time = 1.0
	_run_blend = clampf(run_weight, 0.0, 1.0)
	_jog = 1.0
	_stride = lerpf(STRIDE_LENGTH_M, RUN_STRIDE_LENGTH_M, _run_blend)
	_turn = 0.0
	_drive = 0.0
	_impact = 0.0
	_ground_pose(travel_weight)


func _ground_pose(travel: float) -> void:
	var p := _pose
	if travel < 1.0:
		p.stand(_idle.current_time() if _idle != null else 0.0)
	else:
		p.breath = 0.0
	if travel > 0.0:
		_stride_pose(p, travel)
		if _brake_time < 0.22:
			_gather(p, travel)
	var impact := _impact * HumanPose.curve(LANDING, _landing_time / 0.34) if _landing_time < 0.34 else 0.0
	p.drop += 0.10 * impact + 0.023 * absf(_drive)
	p.lean += 9.0 * _drive + GaitCurves.LAND[1][5] * 0.36 * impact
	p.bank -= _turn * 14.0
	p.shift += _turn * 0.047
	p.look -= _turn * 25.0
	p.chest -= _turn * 9.0
	p.nod += _drive * 2.0 + impact * 6.0
	_ground_offsets(travel)
	p.draw()


# A reversal passes through walking speed in just a few ticks. Carry
# running arms through the brake and keep the front shoe where it lands.
# Work from measured speed and facing, including on a replica. The step
# is visual only. It never writes to the controller or its velocity.
func _brake(speed: float, dt: float) -> void:
	_brake_time += dt
	if _brake_time < 0.30 or not _was_grounded or not _skeleton.is_inside_tree():
		return
	if _speed < 4.0 or speed >= 4.0 or speed < 2.5 or _drive > -0.40:
		return
	_brake_time = -speed / Player.ACCEL
	_brake_heading = _heading
	var rig := _skeleton.global_transform
	_front = 0 if _pose.legs[0].target.z > _pose.legs[1].target.z else 1
	# Semi-implicit distance remaining under control acceleration.
	var distance := 0.5 * speed * (-_brake_time - dt)
	var ahead := rig.basis.z.normalized()
	var out := rig.basis.x.normalized() * _pose.legs[_front].sign_x
	_support = rig.origin + ahead * (distance + 0.11) + out * 0.10
	_exit = rig.origin + ahead * (distance - 0.345) + out * 0.08


func _gather(p: HumanPose, travel: float) -> void:
	var t := _brake_time
	var load := smoothstep(-0.094, -0.035, t) * (1.0 - smoothstep(0.10, 0.215, t)) * travel
	if load <= 0.0:
		return
	var world_to_rig := _skeleton.global_transform.affine_inverse()
	# Carry the original sole direction through loading. The other foot
	# can lead the change of direction before the old leg recovers.
	var back := angle_difference(_heading, _brake_heading)
	var hold := clampf(back, -1.05, 1.05) * (1.0 - smoothstep(0.044, 0.14, t))
	var lead := -signf(back) * minf(0.87, PI - absf(back)) * smoothstep(0.0, 0.65, absf(back))
	p.twist -= hold * load * 0.26 / RAD
	p.drop = lerpf(p.drop, 0.12 + 0.044 * smoothstep(-0.05, 0.07, t), load)
	for i in 2:
		var side := p.legs[i]
		var first := i == _front
		var point := world_to_rig * (_support if first else _exit)
		var raised := smoothstep(0.045, 0.165, t) if first else 1.0 - smoothstep(-0.005, 0.082, t)
		if first and point.x * side.sign_x < 0.045:
			# Release the inside shoe sooner to let the other knee come through.
			raised = smoothstep(0.024, 0.144, t)
		if not first:
			var gather := 1.0 - smoothstep(-0.012, 0.07, t)
			point = point.lerp(Vector3(0.11 * side.sign_x, 0.0, -0.19), gather)
		point.y = side.ankle + raised * (0.25 if first else 0.13)
		point.x = side.sign_x * clampf(point.x * side.sign_x, 0.015, 0.29)
		point.z = clampf(point.z, -0.42, 0.40)
		side.target = side.target.lerp(point, load)
		side.pitch = lerpf(side.pitch, -raised * 0.32, load)
		side.toe *= 1.0 - load
		side.splay = lerpf(side.splay, side.sign_x * (hold if first else lead), load)
		var pump := (1.0 if first else -1.0) * (smoothstep(-0.025, 0.15, t) * 2.0 - 1.0)
		side.swing = lerpf(side.swing, -27.0 + pump * 22.0, load)
		side.flex = lerpf(side.flex, 66.0 + pump * 9.0, load)


# One interpolation per source channel. Both arms use the clip paired with
# the *opposite* foot. Align mid-support across all clips before blending.
func _sample(u: float, result: Array[float]) -> void:
	var frame := fposmod(u + lerpf(0.266, 0.096, _jog), 1.0) * 24.0
	var a := int(frame)
	var b := (a+1) % 24
	var from: Array = GaitCurves.WALK if _jog < 1.0 else GaitCurves.RUN
	var to: Array = GaitCurves.RUN if _jog < 1.0 else GaitCurves.SPRINT
	var weight := _jog if _jog < 1.0 else _run_blend
	for i in 8:
		var first := lerpf(from[a][i], from[b][i], frame-a)
		if weight > 0.0:
			first = lerpf(first, lerpf(to[a][i], to[b][i], frame-a), weight)
		result[i] = first


var _keys: Array[float] = [0.,0.,0.,0.,0.,0.,0.,0.]

func _stride_pose(p: HumanPose, travel: float) -> void:
	var cycle := fposmod(_phase / TAU - 0.125, 1.0)
	# On raised steps the existing support clock marks toe-off at a
	# quarter-cycle. Keep both windows aligned when changing speed.
	if fit_steps:
		cycle = fposmod(_phase / TAU - 0.25 + _half_contact(), 1.0)
	var stride_scale := minf(1.0, _stride / 1.42)
	var wave := HumanPose.curve(SWAY, cycle)
	var step := fposmod(cycle * 2.0, 1.0)
	var depth := lerpf(HumanPose.curve(WALK_DROP, step), HumanPose.curve(RUN_DROP, step), _jog)
	# Broader builds carry the belt lower and spend more of the support
	# near the bottom of compression. Contact time stays distance-driven.
	var mass := _jog * p.build
	var compression := clampf((depth - 0.008) / 0.094, 0.0, 1.0)
	depth += mass * (0.036 - 0.006 * compression + 0.045 * compression * (1.0 - compression))
	p.drop = lerpf(p.drop, depth + 0.006 * p.age, travel)
	p.stretch = lerpf(p.stretch, 0.992, travel)
	p.shift = lerpf(p.shift, wave * lerpf(0.041, 0.018, _jog), travel)
	p.tilt = lerpf(p.tilt, wave * lerpf(3.2, 2.8, _jog), travel)
	p.breath *= 1.0 - travel
	p.collar_drop *= 1.0 - travel
	for i in 2:
		var u := fposmod(cycle + 0.5 * i + 0.5, 1.0) - 0.5
		_sample(u, _keys)
		if i == 0:
			var turn := _keys[6] * lerpf(0.82, 0.30 + _run_blend * 0.25, _jog) * stride_scale
			p.chest = lerpf(p.chest, turn, travel)
			p.twist = lerpf(p.twist, -turn * 0.59 + _keys[7] * 0.53, travel)
			p.lean = lerpf(p.lean, _keys[5] * 0.56 + p.age * 4.5 + mass * 7.0, travel)
			p.look = lerpf(p.look, 0.0, travel)
			p.nod = lerpf(p.nod, p.lean * 0.29, travel)
			p.bank = lerpf(p.bank, -wave * 1.4, travel)
		var arm := p.legs[1-i]
		var swing := _keys[3] * lerpf(1.18, 0.83 + 0.32 * _run_blend, _jog)
		swing += 2.5 + _jog * (16.0 + 19.0 * _run_blend)
		arm.swing = lerpf(arm.swing, swing * stride_scale * (1.0 - mass * 0.14 - p.age * 0.16), travel)
		var elbow := _keys[4] * lerpf(0.61, 0.91, _jog) + _jog * (5.0 + 0.18 * swing)
		arm.flex = lerpf(arm.flex, elbow + 6.5 * (1.0 - _jog), travel)
		arm.spread = lerpf(arm.spread, 12.5 + 6.0 * p.build + (15.5 - _jog * 3.0) * p.age, travel)
		_foot(p.legs[i], u, travel)


# A rigid sole pivots about heel or ball while it bears weight. Its flat
# footprint travels exactly -stride metres per cycle. The clip supplies
# the recovery arc in flight, faded into that constraint at both ends.
func _half_contact() -> float:
	return minf(0.29, lerpf(0.407, 0.385, _jog) / _stride)



func _foot(side: HumanPose.Limbs, u: float, travel: float) -> void:
	var half := _half_contact()
	var t := fposmod(u + half, 1.0)
	var swing := clampf((t - 2.0 * half) / (1.0 - 2.0 * half), 0.0, 1.0)
	var reach := half * _stride
	var z := -u * _stride
	var pitch := lerpf(15.0, 6.0 - 4.0 * _run_blend, _jog) * smoothstep(0.55, 1.0, -u / half)
	var peel := smoothstep(0.40, 1.0, u / half)
	pitch -= lerpf(32.0, 38.0, _jog) * peel
	var lift := 0.0
	var turn := 0.0
	if swing > 0.0:
		var lead := lerpf(15.0, 6.0 - 4.0 * _run_blend, _jog)
		var leave := lerpf(-32.0, -38.0, _jog)
		var toe := clampf(_keys[2] * lerpf(0.53, 0.68, _jog), -69.0, lead)
		pitch = lerpf(lerpf(leave, toe, smoothstep(0.0, 0.21, swing)), lead, smoothstep(0.72, 1.0, swing))
		# The heel keeps rising as the trailing knee folds into recovery.
		pitch -= _jog * 10.5 * smoothstep(0.0, 0.041, swing) * (1.0 - smoothstep(0.042, 0.19, swing))
		var thigh := _keys[0] * RAD
		var knee := _keys[1] * RAD
		var path := side.upper * sin(thigh) + side.lower * sin(thigh - knee)
		var height := side.upper * (1.0 - cos(thigh)) + side.lower * (1.0 - cos(thigh - knee))
		var recovery := smoothstep(0.0, 0.27, swing) * (1.0 - smoothstep(0.69, 1.0, swing))
		var arc := smoothstep(0.0, 0.30, swing) * (1.0 - smoothstep(0.58, 1.0, swing))
		var spread := lerpf(0.036, 0.083, _jog)
		var base := lerpf(-reach, reach, smoothstep(0.16, 0.89, swing))
		base += spread * HumanPose.curve([0.,-1.,-0.8,-0.41,0.,0.35,0.65,0.72,0.], swing)
		z = lerpf(base, path, recovery * lerpf(0.40, 0.64, _jog))
		# Match belt speed approaching heel contact. Height alone cannot
		# distinguish a slow scuff from a planted flat sole.
		var remaining := (1.0 - swing) * (1.0 - 2.0 * half)
		z = lerpf(z, reach + remaining * _stride, smoothstep(0.0, 0.035, 0.035 - remaining))
		var elapsed := swing * (1.0 - 2.0 * half)
		z = lerpf(-reach - elapsed * _stride, z, smoothstep(0.015, 0.075, elapsed))
		lift = arc * (lerpf(0.023, 0.134, _jog) + height * lerpf(0.28, 0.56, _jog))
		# A walking foot leaves the ground briskly, then passes the other one low.
		lift *= 1.0 - 0.62 * (1.0 - _jog) * smoothstep(0.08, 0.32, swing) * (1.0 - smoothstep(0.60, 0.86, swing))
		lift += minf(0.034, remaining * 0.94) * smoothstep(0.68, 0.88, swing)
		turn = arc * 0.018 * smoothstep(0.018, 0.12, swing)
		peel = 1.0 - smoothstep(0.0, 0.28, swing)
	pitch *= RAD
	var pivot := -0.049 if pitch > 0.0 else 0.134
	var offset := Vector2(pivot, -side.ankle)
	var roll := offset - offset.rotated(pitch)
	var x := lerpf(0.081, 0.055, _jog) + 0.03 * _pose.build + turn
	# Recover under the hips. Limit the last reach to avoid a straight,
	# braking shin. Let an older body take a lower path in flight.
	var settle := smoothstep(0.37, 0.68, swing) * (1.0 - smoothstep(0.76, 0.96, swing))
	z -= _jog * (0.032 + 0.068 * settle)
	lift *= 1.0 - (0.52 * _pose.age + 0.31 * _jog * _pose.build) * settle
	var target := Vector3(side.sign_x * x, side.ankle + lift + roll.y, z + roll.x - 0.022)
	side.target = side.target.lerp(target, travel)
	side.pitch = pitch * travel
	side.toe = maxf(0.0, -pitch) * peel * travel * 0.75
	if fit_steps:
		# The fitted outline includes the toes. Roll the whole shoe as
		# one piece and pass only flight clearance to the height solve.
		side.toe = 0.0
		_lift[0 if side.sign_x > 0 else 1] = lift * travel
	side.splay = lerpf(side.splay, 0.0, travel)
	side.roll = 0.0


# One terrain sample under each ankle and one toward its toes. These share
# the same world transform as the controller, including stature and scaling.
func _ground_offsets(travel: float) -> void:
	var valid := ground_height.is_valid() and _skeleton.is_inside_tree() and _body.is_inside_tree()
	var world := Transform3D.IDENTITY
	var scale := 1.0
	var plane := 0.0
	var slope := 0.0
	var crossfall := 0.0
	if valid:
		world = _skeleton.global_transform
		scale = world.basis.y.length()
		var root := _body.global_position
		var parent := _body.get_parent() as Node3D
		plane = root.y - _root_lift * (parent.global_basis.y.length() if parent != null else 1.0)
		var below := _ground_at(root.x, root.z)
		valid = scale > 0.0 and is_finite(below) and absf(plane - below) <= body_ground_tolerance
		if valid:
			var front := _offset_at(root + world.basis.z * 0.30, below, scale)
			var left := _offset_at(root + world.basis.x * 0.15, below, scale)
			slope = clampf(front / 0.30, -0.65, 0.65) if is_finite(front) else 0.0
			crossfall = clampf(left / 0.15, -0.6, 0.6) if is_finite(left) else 0.0
	var depth := 0.0
	var found_ground := false
	for i in 2:
		var side := _pose.legs[i]
		var point := world * side.target
		var height := _offset_at(point, plane, scale) if valid else NAN
		var found := is_finite(height)
		if found:
			found_ground = true
			depth = maxf(depth, -height * (1.0 - travel))
			var toe := _offset_at(point + world.basis.z * 0.14, plane, scale)
			# Continuous grades must pass unfiltered, even at high speed.
			var grade := is_finite(toe) and absf(slope) > 0.01 and absf((toe-height)/0.14 - slope) < 0.025
			_ground_last[i] = _without_steps(i, height, grade)
			if is_finite(toe):
				_tilt_sole(side, (toe - height) / 0.14, crossfall)
		else:
			_ground_previous[i] = NAN
		_ground_weights[i] = move_toward(_ground_weights[i], 1.0 if found else 0.0, _ground_step)
		side.target.y += _ground_weights[i] * _ground_last[i]
	if found_ground:
		# Allow the trailing ankle its whole reach, including toe-off.
		# Otherwise the leg hits its extension limit and jerks the belt down.
		depth = maxf(depth, (absf(slope) * 0.43 + absf(crossfall) * 0.08) * travel)
		_ground_lower_last = _without_steps(2, depth)
	else:
		_ground_previous[2] = NAN
	_ground_body_weight = move_toward(_ground_body_weight, 1.0 if found_ground else 0.0, _ground_step)
	_ground_lower = _ground_body_weight * _ground_lower_last
	_pose.drop += _ground_lower
	_pose.lean += travel * slope * 14.0


func _tilt_sole(side: HumanPose.Limbs, grade: float, crossfall: float) -> void:
	# Rotate the ankle's displacement about the bearing point with the
	# ground. Tilting only the shoe pulls the toe forward as the heel lifts.
	var pivot := -0.049 if side.pitch > 0.0 else 0.134
	var offset := Vector2(pivot, -side.ankle)
	var roll := offset - offset.rotated(side.pitch)
	var air := side.target.y - side.ankle - roll.y
	var planted := 1.0 - smoothstep(0.02, 0.16, air)
	var slope := clampf(grade, -0.65, 0.65)
	var angle := atan(slope)
	var change := (roll.rotated(angle) - roll) * planted
	side.target.z += change.x
	# The sample already contains the rise under the unrotated ankle.
	side.target.y += change.y - slope * roll.x * planted
	side.pitch += angle * planted
	side.roll = atan(crossfall) * planted


# Bound a discontinuous ledge against the previous *output*. Integrating
# the velocity of the previous swing can keep pulling a foot below a flat
# floor long after the character has left a grade.
func _without_steps(channel: int, sample: float, continuous := false) -> float:
	var last := _ground_previous[channel]
	if not continuous and is_finite(last) and is_finite(_ground_step):
		sample = move_toward(last, sample, _ground_step * MAX_GROUND_OFFSET_M)
	_ground_previous[channel] = sample
	return sample


## How far the ground at a world point stands off the plane at height `plane`,
## clamped and in skeleton metres, or NAN where there is no ground.
func _offset_at(point: Vector3, plane: float, scale: float) -> float:
	var ground := _ground_at(point.x, point.z)
	if is_nan(ground):
		return NAN
	return clampf(ground - plane, -MAX_GROUND_OFFSET_M, MAX_GROUND_OFFSET_M) / scale


## One [member ground_height] sample, NAN for anything that is not a height.
func _ground_at(x: float, z: float) -> float:
	var height: Variant = ground_height.call(x, z)
	if not (height is float or height is int) or not is_finite(float(height)):
		return NAN
	return float(height)


# Capture only at the ground/air boundaries. A short pose blend lets the
# controller launch on the input tick without snapping a trailing knee.
func _capture_edge() -> void:
	_takeoff.clear()
	for i in _skeleton.get_bone_count():
		_takeoff.append(_skeleton.get_bone_pose_rotation(i))
	_takeoff_at = _skeleton.get_bone_pose_position(_pose.spine[0])


func _edge(elapsed: float, duration: float) -> void:
	if elapsed >= duration:
		_takeoff.clear()
		return
	var f := smoothstep(0.0, duration, elapsed)
	var root := _pose.spine[0]
	_skeleton.set_bone_pose_position(root, _takeoff_at.lerp(_skeleton.get_bone_pose_position(root), f))
	for i in _takeoff.size():
		var target := _skeleton.get_bone_pose_rotation(i)
		_skeleton.set_bone_pose_rotation(i, _takeoff[i].slerp(target, f))


func _flight(vertical: float, dt: float) -> void:
	if _was_grounded:
		_air_time = 0.0
		if _has_pose and _legs_ready:
			_capture_edge()
	_air_time += dt
	apply_jump(vertical)
	if not _takeoff.is_empty():
		_edge(_air_time, 0.11)
		# Compress the visual only. Physics and the spring arm already rise.
		var bone := _pose.spine[0]
		var flex := HumanPose.curve([0.0, 0.051, 0.065, 0.025, 0.0], _air_time / 0.11)
		_skeleton.set_bone_pose_position(bone, _skeleton.get_bone_pose_position(bone) + _pose.root_inverse * Vector3.DOWN * flex)


func apply_jump(vertical_speed: float) -> void:
	if _skeleton == null:
		return
	var v := clampf(vertical_speed / JUMP_REFERENCE_SPEED, -1.0, 1.0)
	if not _legs_ready:
		for bone: String in DRIVEN_BONES:
			var i := _skeleton.find_bone(bone)
			var rest := _skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
			_skeleton.set_bone_pose_rotation(i, rest * Quaternion(Vector3.RIGHT, 0.48 - v * 0.3))
		return
	var p := _pose
	p.stand(0.0)
	var contact: Array = GaitCurves.JUMP[2] if v >= 0.0 else GaitCurves.LAND[0]
	var flight: Array = GaitCurves.JUMP[4]
	var tuck := 1.0 - smoothstep(0.0, 1.0, absf(v))
	p.lean = 7.0 + 5.0 * tuck
	p.nod = 3.0 - v * 7.0
	p.chest = -8.0
	p.twist = 5.0
	p.shift = 0.0
	p.tilt = 2.0
	p.collar_drop = 0.0
	p.drop = 0.027 * (1.0 - tuck)
	p.stretch = 0.992
	for i in 2:
		var side := p.legs[i]
		var k := 0 if i == 0 else 8
		var hip := lerpf(contact[k], flight[k], tuck) * RAD
		var knee := lerpf(contact[k+1], flight[k+1] * 0.82, tuck) * RAD
		var ankle := Vector3(side.sign_x * 0.11, p.pelvis_rest.y - p.drop, 0.0)
		ankle += Vector3(0, -cos(hip), sin(hip)) * side.upper
		ankle += Vector3(0, -cos(hip-knee), sin(hip-knee)) * side.lower
		side.target = ankle
		side.pitch = lerpf(contact[k+2], flight[k+2], tuck) * RAD
		side.spread = 17.0 + 8.0 * tuck
		var arm := p.legs[1-i]
		arm.swing = lerpf(contact[k+3], flight[k+3], tuck) * 0.41 + 8.0
		# Let the wrists come forward for balance before the shoes reach down.
		arm.swing += smoothstep(0.28, 1.0, -v) * 14.0
		arm.flex = lerpf(contact[k+4], flight[k+4], tuck) + 11.0 + 5.0 * tuck
	p.draw()


# The hound still uses a planar paw trajectory. Keep it independent of the
# humanoid timing, foot roll and contact solve.
static func stance_fraction(reach: float, stride_length: float) -> float:
	return clampf(2.0 * reach / stride_length, 0.05, 0.95)


## Where in its own cycle (0 to 1, stance first) one foot is at a gait phase. The
## left foot leaves the ground at a quarter phase, the moment the swung gait had
## that leg furthest back, so a phase names the same moment in both and a
## fixed-phase capture frames what it always did; the right foot is half a cycle
## behind.
static func cycle_position(phase: float, stance: float, right: bool) -> float:
	var u := fposmod(phase / TAU - 0.25 + stance, 1.0)
	return fposmod(u + 0.5, 1.0) if right else u


## One foot's place relative to its hip at cycle position `u`: how far forward,
## and how far above its standing height. Down for the first `stance` of the
## cycle, flat on the ground and moving from `reach` ahead to `reach` behind at
## exactly the body's speed; then carried forward again on an arc `clearance`
## high.
##
## The swing leaves and meets the ground still moving back under the body at the
## stance's speed — standing still over the ground — so a foot neither skids as it
## lifts nor as it lands: the forward travel is a cubic whose end slopes match the
## stance. Its height is a half sine, which rises at a finite rate: a lift that
## left the ground infinitely fast would snap a nearly straight knee through
## several degrees in a single millisecond.
static func foot_path(u: float, stance: float, reach: float, clearance: float) -> Vector2:
	if u < stance:
		return Vector2(reach * (1.0 - 2.0 * u / stance), 0.0)
	var w := (u - stance) / (1.0 - stance)
	var slope := -2.0 * reach * (1.0 - stance) / stance
	var w2 := w * w
	var w3 := w2 * w
	var forward := ((2.0 * w3 - 3.0 * w2 + 1.0) * -reach + (w3 - 2.0 * w2 + w) * slope
		+ (-2.0 * w3 + 3.0 * w2) * reach + (w3 - w2) * slope)
	return Vector2(forward, clearance * sin(PI * w))


## Absolute thigh and shin angles — from straight down, positive forward — that
## put an ankle at `target` from the hip, with the knee bending forward. A target
## out of reach is met at full stretch along the same line.
static func solve_leg(upper: float, lower: float, target: Vector2) -> Vector2:
	var distance := clampf(target.length(), absf(upper - lower) + 0.0001, upper + lower - 0.0001)
	var toward := atan2(target.x, -target.y)
	var opening := acos(clampf((upper * upper + distance * distance - lower * lower) / (2.0 * upper * distance), -1.0, 1.0))
	var thigh := toward + opening
	var knee := Vector2(upper * sin(thigh), -upper * cos(thigh))
	return Vector2(thigh, atan2(target.x - knee.x, -(target.y - knee.y)))
