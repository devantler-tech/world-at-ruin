class_name WalkLocomotion
extends Node
## The wanderer's recipe-skeleton motion: walk, run, and an airborne arc.
##
## The controller owns translation and this node owns only the recipe-built
## skeleton pose. Phase advances from horizontal DISTANCE, not elapsed render
## time, so a stride follows travel at every input strength and two machines
## moving the same distance pose the same body.
##
## ## The run is authored, not the walk played faster
##
## Sprint is the default travel verb, so it is on screen for most of a session.
## Scaling the walk's amplitudes would be the wrong run: a run differs from a
## walk in SHAPE, not size, and two things carry that difference.
##
## 1. THE ELBOWS BEND. The walk holds the arms straight and swings them from the
##    shoulder; a run carries them folded and drives them. `lowerarm_l/r` is a
##    channel the walk does not touch at all, which is why the run cannot be
##    mistaken for a louder walk.
## 2. THE KNEES NEVER STRAIGHTEN. The walk's planted leg stretches to
##    [constant WALK_LEG_REACH] of its length at the ends of contact; the run's
##    stops at [constant RUN_LEG_REACH], so its stance knee stays bent even as a
##    foot lands and leaves — the running leg's spring — and its pelvis rides
##    lower.
##
## The arm half is why [method run_angles] is not [method angles] times a
## constant, and `walk_locomotion_test` asserts exactly that rather than trusting
## the wording.
##
## ## Planted feet
##
## A leg is solved, not swung (#890). Each foot follows [method foot_path]:
## while it is down it stays where it landed as the body passes over it, and in
## swing it is carried forward on an arc, leaving and meeting the ground without
## skidding. The thigh and knee angles are whatever put the ankle there
## ([method solve_leg]), turned about the body's lateral axis so a stride never
## walks a foot sideways, over a pelvis lowered by [constant WALK_PELVIS_DROP_M] or
## [constant RUN_PELVIS_DROP_M].
##
## How long a foot stays down is geometry, not a choice. A planted foot sweeps
## back under the hip by exactly the distance the body covers while it is down,
## and a leg only reaches so far, so [method stance_fraction] is derived at bind
## from the rig's leg length and that pelvis height: about a quarter of each cycle
## per foot at the walk and a fifth at the run. At 6 and 10.5 m/s with these
## strides, that leaves both gaits a flight phase, which is how a body actually
## moves at those speeds.
##
## ## Feet on the ground under them
##
## The path above is drawn on the body's own flat ground plane. On a slope that
## plane is not where the ground is: the foot ahead stands on higher ground and
## the foot behind on lower (#909). When the controller supplies
## [member ground_height], each foot is raised or lowered by how far the ground
## under it stands above or below that plane, and the pelvis drops by how far
## the ground at the deeper end of a stance lies below it, so the downhill leg
## still reaches without the body bobbing. With no ground supplied, or where a
## sample finds none (a cave, the terrain's edge, a body standing well off the
## ground it sampled), the offsets are zero and the gait is exactly the
## flat-plane one; mid-stride, the feet ease between the two over
## [constant GROUND_BLEND_SECONDS] instead of jumping.
##
## Standing still plants the same way (#1638): each
## ankle rests its standing height above the ground under it and the pelvis
## drops by the deeper foot's offset. On flat or unsampled ground the standing
## pose settles into the rest pose exactly.
##
## ## Speed comes from stride length, not cadence
##
## [constant RUN_STRIDE_LENGTH_M] is longer than [constant STRIDE_LENGTH_M], so
## going 75% faster raises the step rate only ~17% (2.5 to 2.9 cycles/s at the
## two top speeds). Matching the walk's stride instead would have kept cadence
## proportional to speed and turned the run into a blur of 525 steps/min. People
## get faster mainly by covering more ground per step, and the eye knows it.
##
## ## What this still does not author
##
## The airborne slice is the ordinary jump: takeoff, apex, and descent follow
## the controller's actual vertical velocity. The displayed pose eases between
## standing, travel and air. There is no separate anticipation, impact,
## directional lean or turn cue. There is also no vertical
## bob on the run's flight phase: bob is TRANSLATION, and this node poses a
## skeleton the controller moves. The feet follow the terrain height under them,
## not its tilt: a planted foot keeps its standing orientation, so on a slope its
## sole meets the ground at the ankle but not along its whole length.
## On the raised-stone trial, finish the blended pose against the supporting
## edge of the shoe. An ankle alone can stand on ash with the toe inside rock.

const ShoeSupport := preload("res://scripts/stone_soles.gd")

## Walk↔run pose crossfade. Short enough to keep sprint input responsive, but
## long enough to show a dozen-plus intermediate frames at 60 Hz. Smoothstep is
## applied to this linear progress before the authored channels are mixed.
const GAIT_BLEND_SECONDS := 0.24

## Time for the last displayed pose to settle into the next motion state.
const POSE_EDGE_BLEND_SECONDS := 0.18

## Metres travelled per complete left/right cycle. The amplitude stays fixed
## while the cadence follows speed, avoiding short-input foot sliding without
## making slow analog input shrink into a shuffle.
const STRIDE_LENGTH_M := 2.4
const MIN_WALK_SPEED := 0.2

## Local-X swing on the shipped game-engine rig, in degrees.
const THIGH_SWING_DEG := 24.0
const ARM_SWING_DEG := 18.0
const KNEE_FLEX_DEG := 20.0

## Metres per cycle at a run. Longer than the walk's stride on purpose — see the
## cadence note in the class docs; shortening this to the walk's 2.4 m is what
## turns the run into a sprint-speed shuffle.
const RUN_STRIDE_LENGTH_M := 3.6

## Run swing amplitudes, in degrees. Larger than the walk's, but the amplitude
## is NOT what distinguishes the gaits — the elbow and knee channels below are.
const RUN_THIGH_SWING_DEG := 30.0
const RUN_ARM_SWING_DEG := 26.0

## Knee flex held even by the leg carrying weight. A run has no straight-legged
## planted phase, so this is a floor the swing rides on rather than a peak; at
## 0.0 the run's legs would pass through the walk's exact planted pose and the
## gaits would differ only in size.
const RUN_KNEE_BASE_DEG := 14.0
const RUN_KNEE_SWING_DEG := 34.0

## Elbow carriage. 🔑 MEASURED on the shipped kit rather than reasoned (the
## #237/#243 lesson): a POSITIVE rotation of `lowerarm_l` about local RIGHT
## moves the hand +80 mm FORWARD and +82 mm UP per 30 degrees — elbow FLEXION.
## Unlike the clavicles, the sign is NOT mirrored between the sides: `lowerarm_r`
## at +30 moves its hand forward and up by the same amounts. So both elbows flex
## on the same sign, and a mirrored one would hyperextend an arm backwards.
##
## ⚠️ The value is bounded by where the HAND ends up, not by how a running elbow
## looks in isolation, because the shoulder swing and the elbow stack. This
## started at 70 degrees, which every test passed and the render refuted: the
## hand peaked 86 mm under the neck — at the chin, reading as a body touching
## its own face rather than running. Sweeping the constant against measured hand
## height put the peak at 221 mm under the neck here, which is mid-chest and
## where a runner actually carries. Retune it against a rendered frame, never
## against the number alone; the walk's hands peak 440 mm under the neck.
const RUN_ELBOW_FLEX_DEG := 42.0

## How much further the elbow closes as its arm drives forward. Small beside the
## carriage: the fold is what reads as a run, and this only stops it reading as
## a mannequin holding a fixed angle.
const RUN_ELBOW_PUMP_DEG := 7.0

## How far the pelvis sits below its standing height while each gait moves. It
## is what lets a planted leg reach far enough fore and aft to hold the ground
## (see "Planted feet" in the class docs).
const WALK_PELVIS_DROP_M := 0.06
const RUN_PELVIS_DROP_M := 0.10

## How far a swinging foot clears the ground at the top of its arc.
const WALK_FOOT_CLEARANCE_M := 0.09
const RUN_FOOT_CLEARANCE_M := 0.2

## The longest a leg is stretched, as a share of its full length. The walk
## nearly straightens its planted leg; the run never does — its stance knee
## stays bent even at the ends of contact, which is the running leg's spring.
const WALK_LEG_REACH := 0.995
const RUN_LEG_REACH := 0.97

## The furthest one foot is moved off the body's ground plane to meet the
## terrain, in metres either way: about a 40-degree slope at the end of a run's
## stance. A sample further off is clamped to this, so at a ledge or a hole the
## foot stops short of the ground rather than folding the body to reach it.
const MAX_GROUND_OFFSET_M := 0.3

## How far the body may stand off the ground sampled under it and still count as
## standing on that ground, unless the controller sets
## [member body_ground_tolerance] from its own capsule. Anything further is a
## rock, a ruin or the air, where the terrain is not what the feet stand on.
const BODY_ON_GROUND_M := 0.2

## How long the feet take to move onto the terrain, or back onto the body's
## plane, when the ground under them appears or disappears mid-stride (a cave
## mouth, the terrain's edge, stepping onto a rock). A hard switch would move
## both feet and the pelvis by the whole offset in one tick.
const GROUND_BLEND_SECONDS := 0.15

## Bones the planted legs are solved against, beyond the eight that are posed:
## the pelvis carries the height channel and the feet set the ground and the
## body's forward direction.
const PLANT_BONES := ["pelvis", "foot_l", "foot_r", "ball_l"]
const ARM_BONES := ["upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r"]

## The controller launches at 7.2 m/s. Clamping to that shipped envelope keeps
## a bad external velocity from folding the skeleton further while preserving a
## continuous, deterministic pose through the whole arc.
const JUMP_REFERENCE_SPEED := 7.2
const JUMP_TAKEOFF_ANGLES := {
	"thigh_l": -12.0,
	"thigh_r": 12.0,
	"calf_l": 18.0,
	"calf_r": 18.0,
	"upperarm_l": 8.0,
	"upperarm_r": -8.0,
	"lowerarm_l": 20.0,
	"lowerarm_r": 20.0,
}
const JUMP_APEX_ANGLES := {
	"thigh_l": 28.0,
	"thigh_r": -28.0,
	"calf_l": 52.0,
	"calf_r": 52.0,
	"upperarm_l": 0.0,
	"upperarm_r": 0.0,
	"lowerarm_l": 24.0,
	"lowerarm_r": 24.0,
}
const JUMP_DESCENT_ANGLES := {
	"thigh_l": 8.0,
	"thigh_r": -8.0,
	"calf_l": 16.0,
	"calf_r": 16.0,
	"upperarm_l": -8.0,
	"upperarm_r": 8.0,
	"lowerarm_l": 18.0,
	"lowerarm_r": 18.0,
}

const DRIVEN_BONES := [
	"thigh_l", "thigh_r",
	"calf_l", "calf_r",
	"upperarm_l", "upperarm_r",
	"lowerarm_l", "lowerarm_r",
]

var _phase := 0.0
var _run_blend := 0.0
var _travel_blend := 0.0
var _skeleton: Skeleton3D = null
var _has_pose := false
var _was_grounded := true
var _pose_edge_elapsed := 0.0
var _pose_edge_rotations: Dictionary[int, Quaternion] = {}
var _pose_edge_pelvis := Vector3.ZERO

# The rig facts the planted legs are solved from, captured at bind.
var _legs_ready := false
var _soles: ShoeSupport
var _lift := Vector2.ZERO
var _lateral := Vector3.LEFT
var _forward := Vector3.BACK
var _pelvis := -1
var _pelvis_rest_origin := Vector3.ZERO
var _pelvis_parent_rest := Quaternion.IDENTITY
var _legs: Array[Dictionary] = []
var _walk_reach := 0.0
var _run_reach := 0.0

## The ground height at a world (x, z), in metres, or NAN where there is no
## ground to stand on. Supplied by the controller; unset, the feet plant on the
## body's own flat ground plane (see "Feet on the ground under them").
var ground_height: Callable
var fit_steps := false
var sole_support: Callable

## See [constant BODY_ON_GROUND_M]. The player sets it from its capsule's radius
## and steepest walkable slope, the most a resting capsule rides above the
## ground under its centre.
var body_ground_tolerance := BODY_ON_GROUND_M

# The body root, and how far the factory lifted it above the floor its soles
# touch (a leg-length push raises the root to keep the historical contact).
# The body's ground plane is the root's height less that lift.
var _body: Node3D = null
var _root_lift := 0.0
# Terrain plant state, eased by [method advance_motion] and snapped by a pure
# pose: each foot's weight on the terrain, the last offset its sample gave, and
# the extra pelvis drop now applied.
var _ground_weights: Array[float] = [0.0, 0.0]
var _ground_last: Array[float] = [0.0, 0.0]
var _ground_lower := 0.0
# The pelvis drop the ground asks for, and how much of it applies: the body's
# own weight on the terrain, eased over the same [constant GROUND_BLEND_SECONDS]
# as each foot's, so the pelvis never leaves a downhill foot out of reach (#1639).
var _ground_lower_last := 0.0
var _ground_body_weight := 0.0
# Per sampled channel (left foot, right foot, pelvis drop): the previous sample,
# NAN when there was none, its previous per-tick change, and what is left of a
# step that change could not explain. See [method _without_steps].
var _ground_previous: Array[float] = [NAN, NAN, NAN]
var _ground_change: Array[float] = [0.0, 0.0, 0.0]
var _ground_residual: Array[float] = [0.0, 0.0, 0.0]
# How far one pose may move those, as a share of the whole change: INF snaps.
var _ground_step := INF
# Whether the newest [method advance_motion] posed a terrain plant, moving or
# standing, so the next one eases from it rather than snapping.
var _planted := false


## Bind the driver to the newest recipe-built body. Character editing rebuilds
## that body in place, so the player keeps one driver and rebinds it.
func bind(body: Node3D) -> void:
	_soles = null
	_skeleton = CharacterFactory.find_skeleton(body)
	_body = body
	_root_lift = body.position.y if body != null else 0.0
	_phase = 0.0
	_run_blend = 0.0
	_travel_blend = 0.0
	_planted = false
	_has_pose = false
	_was_grounded = true
	_pose_edge_rotations.clear()
	if _skeleton == null:
		push_error("WalkLocomotion: character body has no skeleton")
		return
	for bone_name: String in DRIVEN_BONES:
		if _skeleton.find_bone(bone_name) < 0:
			push_error("WalkLocomotion: rig has no bone %s" % bone_name)
			_skeleton = null
			return
	# The grounded gaits need the planted-leg facts; the airborne arc does not,
	# so a rig lacking them loses only the gaits.
	_legs_ready = _capture_legs()


## Read the leg geometry the planted gait is solved from, all from the REST
## skeleton, so every body built from the same recipe solves identically.
## Everything happens in the body's sagittal plane: the forward direction is
## where the toes point, and each leg turns about the lateral axis through its
## hip, so solving can never move a foot sideways.
func _capture_legs() -> bool:
	for bone_name: String in PLANT_BONES:
		if _skeleton.find_bone(bone_name) < 0:
			push_error("WalkLocomotion: rig has no bone %s, so the gaits cannot plant a foot" % bone_name)
			return false
	var toes := (_skeleton.get_bone_global_rest(_skeleton.find_bone("ball_l")).origin
		- _skeleton.get_bone_global_rest(_skeleton.find_bone("foot_l")).origin)
	toes.y = 0.0
	if toes.length() < 0.001:
		push_error("WalkLocomotion: the rig's toes do not point anywhere, so it has no forward")
		return false
	_forward = toes.normalized()
	# A positive turn about this axis swings a leg forward.
	_lateral = _forward.cross(Vector3.UP).normalized()
	_pelvis = _skeleton.find_bone("pelvis")
	_pelvis_rest_origin = _skeleton.get_bone_rest(_pelvis).origin
	var pelvis_parent := _skeleton.get_bone_parent(_pelvis)
	_pelvis_parent_rest = (_skeleton.get_bone_global_rest(pelvis_parent).basis.get_rotation_quaternion()
		if pelvis_parent >= 0 else Quaternion.IDENTITY)
	_legs.clear()
	for side: String in ["l", "r"]:
		var thigh := _skeleton.find_bone("thigh_" + side)
		var calf := _skeleton.find_bone("calf_" + side)
		var foot := _skeleton.find_bone("foot_" + side)
		var hip := _skeleton.get_bone_global_rest(thigh).origin
		var knee := _skeleton.get_bone_global_rest(calf).origin
		var ankle := _skeleton.get_bone_global_rest(foot).origin
		var upper := _sagittal(knee - hip)
		var lower := _sagittal(ankle - knee)
		_legs.append({
			"thigh": thigh,
			"calf": calf,
			"foot": foot,
			# Where on the ground plane a foot at zero forward travel stands: under
			# the hip, at the ankle's own sideways offset, which the sagittal solve
			# never changes.
			"plant": hip + _lateral * (ankle - hip).dot(_lateral),
			"upper_m": upper.length(),
			"lower_m": lower.length(),
			"thigh_rest_angle": atan2(upper.x, -upper.y),
			"calf_rest_angle": atan2(lower.x, -lower.y),
			"hip_over_ankle_m": -_sagittal(ankle - hip).y,
			# How far ahead of its hip the ankle stands at rest: where the standing
			# pose samples the ground under it.
			"rest_forward_m": _sagittal(ankle - hip).x,
			"thigh_rest": _skeleton.get_bone_rest(thigh).basis.get_rotation_quaternion(),
			"calf_rest": _skeleton.get_bone_rest(calf).basis.get_rotation_quaternion(),
			"foot_rest": _skeleton.get_bone_rest(foot).basis.get_rotation_quaternion(),
			# The frame the whole leg is solved in: the pelvis as it stands at rest.
			"hip_frame": _skeleton.get_bone_global_rest(_skeleton.get_bone_parent(thigh)).basis.get_rotation_quaternion(),
		})
	_walk_reach = _reach(WALK_PELVIS_DROP_M, WALK_LEG_REACH)
	_run_reach = _reach(RUN_PELVIS_DROP_M, RUN_LEG_REACH)
	if _walk_reach <= 0.0 or _run_reach <= 0.0:
		push_error("WalkLocomotion: the legs cannot reach the ground at the gait's pelvis height")
		return false
	return true


## A skeleton-space offset as (forward, up) in the body's sagittal plane.
func _sagittal(offset: Vector3) -> Vector2:
	return Vector2(offset.dot(_forward), offset.dot(Vector3.UP))


## How far fore and aft of the hip a planted foot can sit with the pelvis
## dropped by `drop`, on the shorter-reaching leg.
func _reach(drop: float, limit: float) -> float:
	var reach := INF
	for leg: Dictionary in _legs:
		var length := limit * (float(leg["upper_m"]) + float(leg["lower_m"]))
		var height := float(leg["hip_over_ankle_m"]) - drop
		reach = minf(reach, sqrt(maxf(length * length - height * height, 0.0)))
	return reach


## Grounded travel selects the walk or sprint gait. Leaving the ground selects
## the jump arc while keeping the last displayed pose as the blend origin.
func advance_motion(
		horizontal_speed: float,
		grounded: bool,
		sprinting: bool,
		delta: float,
		vertical_speed: float = 0.0,
		fit_now: bool = true) -> void:
	if _skeleton == null:
		return
	if _has_pose and grounded != _was_grounded:
		_capture_pose_edge()
	_has_pose = true
	_was_grounded = grounded
	_lift = Vector2.ZERO
	_pose_motion(horizontal_speed, grounded, sprinting, delta, vertical_speed)
	if not _pose_edge_rotations.is_empty():
		_blend_pose_edge(delta)
	if fit_now and fit_steps:
		place_shoes(grounded)


func place_shoes(grounded: bool) -> void:
	if _legs_ready and ground_height.is_valid() and sole_support.is_valid() and _has_pose:
		if _soles == null:
			_soles = ShoeSupport.new(_skeleton)
		_soles.place(ground_height, sole_support, _lift, grounded, _forward)


## Keep the pose the player actually saw, including the feet and pelvis that
## the grounded solve adjusts. A second edge can interrupt a running blend.
func _capture_pose_edge() -> void:
	_pose_edge_rotations.clear()
	_pose_edge_elapsed = 0.0
	for bone_name: String in DRIVEN_BONES:
		var bone := _skeleton.find_bone(bone_name)
		_pose_edge_rotations[bone] = _skeleton.get_bone_pose_rotation(bone).normalized()
	if _legs_ready:
		_pose_edge_pelvis = _skeleton.get_bone_pose_position(_pelvis)
		for leg: Dictionary in _legs:
			var foot: int = leg["foot"]
			_pose_edge_rotations[foot] = _skeleton.get_bone_pose_rotation(foot).normalized()


func _blend_pose_edge(delta: float) -> void:
	_pose_edge_elapsed += maxf(delta, 0.0)
	if _pose_edge_elapsed >= POSE_EDGE_BLEND_SECONDS:
		_pose_edge_rotations.clear()
		return
	var weight := smoothstep(0.0, POSE_EDGE_BLEND_SECONDS, _pose_edge_elapsed)
	for bone: int in _pose_edge_rotations:
		var target := _skeleton.get_bone_pose_rotation(bone).normalized()
		_skeleton.set_bone_pose_rotation(bone, _pose_edge_rotations[bone].slerp(target, weight))
	if _legs_ready:
		var target_position := _skeleton.get_bone_pose_position(_pelvis)
		_skeleton.set_bone_pose_position(_pelvis, _pose_edge_pelvis.lerp(target_position, weight))


func _pose_motion(horizontal_speed: float, grounded: bool, sprinting: bool, delta: float, vertical_speed: float) -> void:
	if not grounded:
		_phase = 0.0
		_travel_blend = 0.0
		_planted = false
		apply_jump(vertical_speed)
		return
	var frame_time := maxf(delta, 0.0)
	var blend_step := frame_time / POSE_EDGE_BLEND_SECONDS
	var ground_step := frame_time / GROUND_BLEND_SECONDS if _planted else INF
	if not _legs_ready or horizontal_speed < MIN_WALK_SPEED:
		_travel_blend = move_toward(_travel_blend, 0.0, blend_step)
		if _travel_blend > 0.0:
			_ground_step = ground_step
			apply_blended_phase(_phase, smoothstep(0.0, 1.0, _run_blend), smoothstep(0.0, 1.0, _travel_blend))
			_ground_step = INF
		else:
			_phase = 0.0
			_pose_standing(ground_step)
		return
	var target_blend := 1.0 if sprinting else 0.0
	if _travel_blend == 0.0:
		_run_blend = target_blend
	else:
		_run_blend = move_toward(_run_blend, target_blend, frame_time / GAIT_BLEND_SECONDS)
	# There is no planted stand to ease from on a fresh bind or landing.
	_travel_blend = move_toward(_travel_blend, 1.0, blend_step) if _planted else 1.0
	_planted = true
	var distance := horizontal_speed * frame_time
	# Phase is continuous across a gait change — the stride LENGTH changes, so
	# cadence changes without the legs jumping to a different point in the
	# cycle. Every pose channel crossfades from that shared phase, and the stride
	# crossfades with them: a planted foot holds the ground only while the phase
	# advances at the rate of the stride its path was drawn for, so during a
	# blend it must advance at the blend of the two.
	var weight := smoothstep(0.0, 1.0, _run_blend)
	var stride_length := lerpf(STRIDE_LENGTH_M, RUN_STRIDE_LENGTH_M, weight)
	_phase = fposmod(_phase + TAU * distance / stride_length, TAU)
	_ground_step = ground_step
	apply_blended_phase(_phase, weight, smoothstep(0.0, 1.0, _travel_blend))
	# Pure evidence poses snap.
	_ground_step = INF


## Pose one exact point on the airborne arc. Runtime and evidence capture share
## this method so a deterministic frame sequence cannot drift into preview-only
## animation. Positive speed blends from the compact apex to push-off; negative
## speed opens into a landing-ready descent.
func apply_jump(vertical_speed: float) -> void:
	if _skeleton == null:
		push_error("WalkLocomotion: cannot pose an unbound skeleton")
		return
	# The gaits lower the pelvis and turn the feet; the arc is posed from standing.
	_reset_plant()
	var angles := jump_angles(vertical_speed)
	for bone_name: String in DRIVEN_BONES:
		var bone := _skeleton.find_bone(bone_name)
		var standing := StandingArms.rotation(_skeleton, bone)
		_skeleton.set_bone_pose_rotation(
			bone,
			standing * Quaternion(Vector3.RIGHT, deg_to_rad(angles[bone_name])))


## Pure airborne angles for a vertical speed in metres per second.
static func jump_angles(vertical_speed: float) -> Dictionary:
	var travel := clampf(vertical_speed / JUMP_REFERENCE_SPEED, -1.0, 1.0)
	var target: Dictionary = JUMP_TAKEOFF_ANGLES if travel >= 0.0 else JUMP_DESCENT_ANGLES
	var weight := absf(travel)
	var result := {}
	for bone_name: String in DRIVEN_BONES:
		result[bone_name] = lerpf(
			JUMP_APEX_ANGLES[bone_name],
			target[bone_name],
			weight)
	return result


## Pose one exact phase. The fixed-phase evidence capture uses the same method
## as the runtime driver, so its frame sequence cannot drift into a preview-only
## implementation.
##
## `running` defaults to the walk so existing single-argument callers keep
## posing the gait they asked for.
func apply_phase(phase: float, running: bool = false) -> void:
	apply_blended_phase(phase, 1.0 if running else 0.0)


## Pose an interpolation between the authored walk and run at one shared phase.
## The runtime supplies an eased weight; keeping the interpolation itself pure
## makes every driven channel explicit, including the walk's zeroed elbows.
##
## The arms follow [method angles] and [method run_angles]. The legs are solved
## (see [method _pose_legs]); only a rig without the bones that solve needs
## falls back to the swung leg channels in those same tables.
func apply_blended_phase(phase: float, run_weight: float, travel_weight: float = 1.0) -> void:
	if _skeleton == null:
		push_error("WalkLocomotion: cannot pose an unbound skeleton")
		return
	var at := fposmod(phase, TAU)
	var walk := angles(at)
	var run := run_angles(at)
	var weight := clampf(run_weight, 0.0, 1.0)
	for bone_name: String in (ARM_BONES if _legs_ready else DRIVEN_BONES):
		var bone := _skeleton.find_bone(bone_name)
		var standing := StandingArms.rotation(_skeleton, bone)
		var angle := lerpf(walk[bone_name], run[bone_name], weight) * travel_weight
		_skeleton.set_bone_pose_rotation(
			bone,
			standing * Quaternion(Vector3.RIGHT, deg_to_rad(angle)))
	if _legs_ready:
		_pose_legs(at, weight, travel_weight)


## Plant the feet: lower the pelvis, then turn each thigh and knee about the
## body's lateral axis so its ankle lands where [method foot_path] puts it. The
## walk and run are each solved and their angles crossfaded, so a gait change
## blends exactly as the arms do.
##
## Each leg is solved in the pelvis's REST frame and then carried into the frame
## the pelvis stands in now. The breathing idle rolls the pelvis to shift the
## body's weight; a leg that followed that roll would swing its planted foot
## sideways, so the leg counter-rotates it instead. The foot counter-rotates the
## leg's whole turn in the same way, keeping the orientation it stands in, so its
## toe and heel cannot sweep the ground as the knee flexes.
func _pose_legs(phase: float, run_weight: float, travel_weight: float) -> void:
	var walk_stance := stance_fraction(_walk_reach, STRIDE_LENGTH_M)
	var run_stance := stance_fraction(_run_reach, RUN_STRIDE_LENGTH_M)
	var walk_paths: Array[Vector2] = []
	var run_paths: Array[Vector2] = []
	var forwards: Array[float] = []
	for i in _legs.size():
		var right := i == 1
		var resting := Vector2(_legs[i]["rest_forward_m"], 0.0)
		# Ease foot targets before solving. Mixing grounded bone angles here
		# would lift planted feet off the terrain as a step starts or stops.
		walk_paths.append(resting.lerp(foot_path(cycle_position(phase, walk_stance, right), walk_stance,
			_walk_reach, WALK_FOOT_CLEARANCE_M), travel_weight))
		run_paths.append(resting.lerp(foot_path(cycle_position(phase, run_stance, right), run_stance,
			_run_reach, RUN_FOOT_CLEARANCE_M), travel_weight))
		forwards.append(lerpf(walk_paths[i].x, run_paths[i].x, run_weight))
		_lift[i] = lerpf(walk_paths[i].y, run_paths[i].y, run_weight)
	var grounds := _ground_offsets(forwards, lerpf(_walk_reach, _run_reach, run_weight) * travel_weight)
	var walk_drop := WALK_PELVIS_DROP_M * travel_weight + _ground_lower
	var run_drop := RUN_PELVIS_DROP_M * travel_weight + _ground_lower
	_set_pelvis_drop(lerpf(walk_drop, run_drop, run_weight))
	var walk_limit := lerpf(1.0, WALK_LEG_REACH, travel_weight)
	var run_limit := lerpf(1.0, RUN_LEG_REACH, travel_weight)
	for i in _legs.size():
		var leg := _legs[i]
		var walk := _leg_turns(leg, walk_paths[i], walk_drop, walk_limit, grounds[i])
		var run := _leg_turns(leg, run_paths[i], run_drop, run_limit, grounds[i])
		var turns := walk.lerp(run, run_weight)
		_apply_leg_turns(leg, turns)


## Pose one leg from its solved thigh and knee turns (see [method _leg_turns]).
func _apply_leg_turns(leg: Dictionary, turns: Vector2) -> void:
	var thigh: int = leg["thigh"]
	var parent_now := _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(thigh)).basis.get_rotation_quaternion()
	var hip_frame: Quaternion = leg["hip_frame"]
	var thigh_rest: Quaternion = leg["thigh_rest"]
	# The thigh's pose is whatever carries the live pelvis to the turned rest
	# chain. Axes and results are renormalised: a unit vector carried through a
	# frame change drifts off unit length, and a rotation built on it would stop
	# being exactly one.
	_skeleton.set_bone_pose_rotation(thigh,
		(parent_now.inverse() * Quaternion(_lateral, turns.x) * hip_frame * thigh_rest).normalized())
	# The knee turns about the same lateral axis, expressed in the thigh's rest
	# frame before its own turn, so the shin stays in the thigh's plane.
	var thigh_frame := hip_frame * thigh_rest
	var calf_rest: Quaternion = leg["calf_rest"]
	_skeleton.set_bone_pose_rotation(int(leg["calf"]),
		(Quaternion((thigh_frame.inverse() * _lateral).normalized(), turns.y) * calf_rest).normalized())
	# The foot undoes the leg's whole turn, so it keeps its standing orientation.
	var calf_frame := thigh_frame * calf_rest
	var foot_rest: Quaternion = leg["foot_rest"]
	_skeleton.set_bone_pose_rotation(int(leg["foot"]),
		(Quaternion((calf_frame.inverse() * _lateral).normalized(), -(turns.x + turns.y)) * foot_rest).normalized())


## The thigh turn and the knee turn relative to it, in radians about the lateral
## axis, that put this leg's ankle where the gait's [method foot_path] wants it,
## `ground` metres above the body's ground plane.
##
## A foot leaving the ground keeps travelling back under the body for a moment,
## further than the leg reaches at the gait's `limit`. There it rises instead of
## the knee straightening: the heel lifts behind, as it does at lift-off.
func _leg_turns(leg: Dictionary, path: Vector2, drop: float, limit: float, ground: float) -> Vector2:
	var target := Vector2(path.x, -(float(leg["hip_over_ankle_m"]) - drop) + path.y + ground)
	var longest := limit * (float(leg["upper_m"]) + float(leg["lower_m"]))
	if target.length() > longest:
		var forward := clampf(target.x, -longest, longest)
		target = Vector2(forward, -sqrt(longest * longest - forward * forward))
	var solved := solve_leg(float(leg["upper_m"]), float(leg["lower_m"]), target)
	var thigh_turn := solved.x - float(leg["thigh_rest_angle"])
	return Vector2(thigh_turn, solved.y - float(leg["calf_rest_angle"]) - thigh_turn)


## How far each foot is raised (positive) or lowered off the body's own ground
## plane to stand on the terrain, in the skeleton's own metres, for feet
## `forwards` metres ahead of their hips; also eases [member _ground_lower].
##
## The plane is where the soles stand at rest: the body root's height less the
## factory's lift. Measuring from it rather than from the ground sampled under
## the body puts a planted foot on the terrain even while a capsule on a slope
## rides a little above that sample. A foot whose sample finds no ground eases
## back onto the plane, and both do when the body is not standing on the ground
## under it.
##
## The extra pelvis drop comes from the ground at the two ends of each foot's
## stance, `reach` ahead of and behind its hip, never from where the feet are
## now: the swinging foot travels beyond those ends, and following it would bob
## the whole body up and down every step on a slope. At the deeper end a planted
## foot needs exactly that much more leg.
## A NAN `reach` is the standing pose (#1638): both feet are down where they
## stand, so the drop comes from the deeper of the two.
func _ground_offsets(forwards: Array[float], reach: float) -> Array[float]:
	var raw: Array[float] = [NAN, NAN]
	var lower_target := 0.0
	var body_found := false
	if (ground_height.is_valid() and _body != null and _skeleton.is_inside_tree()
			and _body.is_inside_tree()):
		var to_world := _skeleton.global_transform
		var scale := to_world.basis.get_scale().y
		var root := _body.global_transform.origin
		var parent := _body.get_parent() as Node3D
		var plane := root.y - _root_lift * (parent.global_transform.basis.get_scale().y if parent != null else 1.0)
		var under_body := _ground_at(root.x, root.z)
		if scale > 0.0 and not is_nan(under_body) and absf(plane - under_body) <= body_ground_tolerance:
			var deepest := INF
			for i in _legs.size():
				var plant: Vector3 = _legs[i]["plant"]
				raw[i] = _offset_at(to_world * (plant + _forward * forwards[i]), plane, scale)
				if is_nan(reach):
					# Standing: both feet are down where they are.
					if not is_nan(raw[i]):
						deepest = minf(deepest, raw[i])
					continue
				for end: float in [reach, -reach]:
					var at_end := _offset_at(to_world * (plant + _forward * end), plane, scale)
					if not is_nan(at_end):
						deepest = minf(deepest, at_end)
			if deepest < INF:
				lower_target = maxf(0.0, -deepest)
				body_found = true
	var offsets: Array[float] = [0.0, 0.0]
	for i in _legs.size():
		var found := not is_nan(raw[i])
		if found:
			_ground_last[i] = _without_steps(i, raw[i])
		else:
			_ground_previous[i] = NAN
		_ground_weights[i] = move_toward(_ground_weights[i], 1.0 if found else 0.0, _ground_step)
		offsets[i] = _ground_weights[i] * _ground_last[i]
	if body_found:
		_ground_lower_last = maxf(0.0, _without_steps(2, lower_target))
	else:
		_ground_previous[2] = NAN
	_ground_body_weight = move_toward(_ground_body_weight, 1.0 if body_found else 0.0, _ground_step)
	_ground_lower = _ground_body_weight * _ground_lower_last
	return offsets


## One sampled channel with any step in it spread over several ticks (#1639).
##
## Ground the body moves over changes a sample smoothly: on an even slope by
## about the same amount every tick, however fast the foot travels. A raised
## stone's lip passing under a swinging foot instead steps it by the lip's
## height in one tick. A change that differs from the previous tick's by more
## than the ease allows one tick is taken as such a step: the part the previous
## change does not explain is held back and released at that ease, while the
## smooth change passes through untouched, so a steady plant is exact. A pure
## pose (an INF step) and the first sample after none take the sample as it is.
func _without_steps(channel: int, sample: float) -> float:
	if is_inf(_ground_step) or is_nan(_ground_previous[channel]):
		_ground_previous[channel] = sample
		_ground_change[channel] = 0.0
		_ground_residual[channel] = 0.0
		return sample
	var limit := _ground_step * MAX_GROUND_OFFSET_M
	var change := sample - _ground_previous[channel]
	var surprise := change - _ground_change[channel]
	if absf(surprise) > limit:
		if fit_steps:
			# The lip may end a slope. Extrapolating the last steep change
			# every tick can move the pelvis metres while standing still.
			_ground_residual[channel] -= change
			_ground_change[channel] = 0.0
		else:
			_ground_residual[channel] -= surprise
	else:
		_ground_change[channel] = change
	_ground_previous[channel] = sample
	_ground_residual[channel] = move_toward(_ground_residual[channel], 0.0, limit)
	return sample + _ground_residual[channel]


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


func _set_pelvis_drop(drop: float) -> void:
	_skeleton.set_bone_pose_position(_pelvis,
		_pelvis_rest_origin + _pelvis_parent_rest.inverse() * (Vector3.DOWN * drop))


## Stand the plant back up: the pelvis at its rest height and the feet, which
## only the gaits pose, at their rest orientation.
func _reset_plant() -> void:
	if not _legs_ready:
		return
	_skeleton.set_bone_pose_position(_pelvis, _pelvis_rest_origin)
	for leg: Dictionary in _legs:
		_skeleton.set_bone_pose_rotation(int(leg["foot"]), leg["foot_rest"])


## How much of each cycle one foot can stay down: while it does, it sweeps from
## `reach` ahead of the hip to `reach` behind it, and the body covers exactly that
## much ground meanwhile, so a longer stance would drag the foot.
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


## The selected gait's angles for a phase in radians. Both gaits answer for
## every driven bone, so a channel one of them leaves alone is an explicit zero
## rather than a missing key that would pose whatever the other gait left behind.
static func gait_angles(phase: float, running: bool) -> Dictionary:
	return run_angles(phase) if running else angles(phase)


## Pure WALK angles for a phase in radians.
##
## The arm keys pose every rig. The leg keys pose only a rig lacking the bones
## the planted solve needs ([constant PLANT_BONES]); a full rig takes its legs
## from [method foot_path] instead. The same holds for [method run_angles].
static func angles(phase: float) -> Dictionary:
	var stride := sin(phase)
	return {
		"thigh_l": THIGH_SWING_DEG * stride,
		"thigh_r": -THIGH_SWING_DEG * stride,
		# The advancing leg bends while its opposite stays long enough to read
		# as the planted side. Half a cycle later the roles exchange.
		"calf_l": KNEE_FLEX_DEG * maxf(stride, 0.0),
		"calf_r": KNEE_FLEX_DEG * maxf(-stride, 0.0),
		# Arms counter-swing against their same-side legs.
		"upperarm_l": -ARM_SWING_DEG * stride,
		"upperarm_r": ARM_SWING_DEG * stride,
		# Straight arms, stated rather than implied: a walk that swings from the
		# shoulder with a loose elbow is the posture, and it is what the run's
		# folded carriage reads against.
		"lowerarm_l": 0.0,
		"lowerarm_r": 0.0,
	}


## Pure RUN angles for a phase in radians.
##
## Deliberately not a scaled [method angles]: the knee keeps a standing bias so
## it never straightens, and the elbows drive a channel the walk holds at zero.
static func run_angles(phase: float) -> Dictionary:
	var stride := sin(phase)
	return {
		"thigh_l": RUN_THIGH_SWING_DEG * stride,
		"thigh_r": -RUN_THIGH_SWING_DEG * stride,
		# Bias PLUS swing. The walk's `KNEE_FLEX * max(stride, 0)` returns to
		# exactly rest on the planted leg; at a run the trailing heel is still
		# folded when the leading foot lands, so neither knee ever reaches 0.
		"calf_l": RUN_KNEE_BASE_DEG + RUN_KNEE_SWING_DEG * maxf(stride, 0.0),
		"calf_r": RUN_KNEE_BASE_DEG + RUN_KNEE_SWING_DEG * maxf(-stride, 0.0),
		# Same counter-swing law as the walk, driven harder.
		"upperarm_l": -RUN_ARM_SWING_DEG * stride,
		"upperarm_r": RUN_ARM_SWING_DEG * stride,
		# Folded, and closing further on the arm that is driving forward. The
		# left arm leads when `stride` is negative (it counter-swings its own
		# leg), hence the opposed pump signs — the CARRIAGE sign is shared,
		# because flexion is unmirrored on this rig.
		"lowerarm_l": RUN_ELBOW_FLEX_DEG - RUN_ELBOW_PUMP_DEG * stride,
		"lowerarm_r": RUN_ELBOW_FLEX_DEG + RUN_ELBOW_PUMP_DEG * stride,
	}


## The standing pose while a gait is opted in (#1638): each foot rests on the
## ground under it, as a planted gait foot does. Each ankle is raised or lowered
## by how far that ground stands off the body's plane, and the pelvis drops by
## the deeper foot's offset so that leg still reaches. On flat ground, and where
## no ground is sampled or the body is not standing on it, the pose is exactly
## the rest pose. `ground_step` eases the offsets as [method advance_motion]
## does; INF snaps them.
func _pose_standing(ground_step: float) -> void:
	_reset_pose()
	_planted = true
	if not _legs_ready:
		return
	var forwards: Array[float] = []
	for leg: Dictionary in _legs:
		forwards.append(float(leg["rest_forward_m"]))
	_ground_step = ground_step
	var grounds := _ground_offsets(forwards, NAN)
	_ground_step = INF
	if grounds[0] == 0.0 and grounds[1] == 0.0 and _ground_lower == 0.0:
		return
	var lower := _ground_lower
	_set_pelvis_drop(lower)
	for i in _legs.size():
		_apply_leg_turns(_legs[i], _leg_turns(_legs[i], Vector2(forwards[i], 0.0), lower, 1.0, grounds[i]))


func _reset_pose() -> void:
	_reset_plant()
	for bone_name: String in DRIVEN_BONES:
		var bone := _skeleton.find_bone(bone_name)
		var standing := StandingArms.rotation(_skeleton, bone)
		_skeleton.set_bone_pose_rotation(bone, standing)
