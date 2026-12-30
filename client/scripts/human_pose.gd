class_name HumanPose
extends RefCounted
## Anatomical space for the kit. +Z is forward, +X the person's left.
## All rotations are absolute in this space until the final conversion
## through the PARENT'S live frame. Saved rests include a six degree hip
## hike, a bent right knee, forearm flexion and the original T-pose roll.
## Adding the clip to those edits doubles the bend on just one side.

const RAD := PI / 180.0
const SPINE := ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head"]
const LEVEL := [6.0, 1.5, -3.0, -7.5, 0.0, 0.0]
const HANG := Quaternion(0, 0, 1, 0)
# Independent authored idle events. Seconds, then signed load or gaze.
const LOAD := [[0,0.83],[3.1,0.94],[4.9,0.7],[6.5,-0.72],[9.2,-0.97],[11,-0.86],
	[14.4,-0.57],[15.9,0.91],[21.5,0.71],[23.8,0.89],[26,-0.79],[32,-0.96],
	[33.6,-0.62],[35.2,0.72],[39,0.87],[43,0.83]]
const LOOK := [[0,0],[3.4,1],[3.99,17],[5.41,14],[6.35,-1],[12.6,-3],[13.07,-20],
	[14.71,-16],[15.36,0],[22.7,2],[23.12,9],[24.3,1],[29.9,0],[30.5,-13],[33,-15],[34,0],[37,0]]
const BREATH := [0.0,0.48,0.93,1.0,0.68,0.23,-0.28,-0.7,-0.93,-1.0,-0.84,-0.5,0.0]

var rig: Skeleton3D
var legs: Array[Limbs] = []
var spine: Array[int] = []
var neutral: Array[Quaternion] = []
var pelvis_rest: Vector3
var root_inverse: Quaternion
var age := 0.0
var build := 0.0
var casual := 0.0
var width := 0.13
var drop := 0.0
var shift := 0.0
var tilt := 0.0
var collar_drop := 0.0
var twist := 0.0
var lean := 0.0
var bank := 0.0
var chest := 0.0
var look := 0.0
var nod := 0.0
var breath := 0.0
# How far a leg may stretch, as a share of its bones. The belt sinks until both do.
var stretch := 0.992

class Limbs:
	var sign_x: float
	var thigh: int
	var calf: int
	var shoe: int
	var ball: int
	var collar: int
	var arm: int
	var forearm: int
	var hand: int
	var hip: Vector3
	var upper: float
	var lower: float
	var ankle: float
	var clavicle: Quaternion
	var thigh_roll: Quaternion
	var toe_rest: Quaternion
	var pivot: Vector3
	var target: Vector3
	var pitch := 0.0
	var roll := 0.0
	var toe := 0.0
	var swing := 0.0
	var flex := 0.0
	var spread := 0.0
	var splay := 0.0
	# Degrees this body needs its arms to lean out, see StandingArms.
	var room := 0.0

	func _init(s: Skeleton3D, suffix: String) -> void:
		sign_x = 1.0 if suffix == "_l" else -1.0
		thigh = s.find_bone("thigh" + suffix)
		calf = s.find_bone("calf" + suffix)
		shoe = s.find_bone("foot" + suffix)
		ball = s.find_bone("ball" + suffix)
		collar = s.find_bone("clavicle" + suffix)
		arm = s.find_bone("upperarm" + suffix)
		forearm = s.find_bone("lowerarm" + suffix)
		hand = s.find_bone("hand" + suffix)
		hip = s.get_bone_rest(thigh).origin
		var knee := s.get_bone_global_rest(calf).origin
		upper = knee.distance_to(s.get_bone_global_rest(thigh).origin)
		lower = knee.distance_to(s.get_bone_global_rest(shoe).origin)
		ankle = s.get_bone_global_rest(shoe).origin.y
		clavicle = s.get_bone_rest(collar).basis.get_rotation_quaternion()
		thigh_roll = Quaternion(Vector3.UP, -sign_x * 0.466)
		toe_rest = s.get_bone_rest(ball).basis.get_rotation_quaternion()

	func arms(s: Skeleton3D, shoulder: Quaternion, inhale: float) -> void:
		var clav := clavicle * Quaternion(Vector3.BACK, sign_x * inhale * 0.037)
		var upper_q := Quaternion(Vector3.BACK, sign_x * (spread + room * 0.35) * RAD) * Quaternion(Vector3.LEFT, swing * RAD) * HANG
		# The hand comes inward from the elbow, but stays outside the clothes.
		var out := sign_x * room * RAD
		var lower_q := Quaternion(Vector3.BACK, out) * Quaternion(Vector3.UP, out - sign_x * 0.14) * Quaternion(Vector3.LEFT, (swing + flex) * RAD) * HANG
		var wrist := lower_q * Quaternion(Vector3.UP, sign_x * 0.95) * Quaternion(Vector3.RIGHT, -0.07)
		s.set_bone_pose_rotation(collar, clav)
		s.set_bone_pose_rotation(arm, (shoulder * clav).inverse() * upper_q)
		s.set_bone_pose_rotation(forearm, upper_q.inverse() * lower_q)
		s.set_bone_pose_rotation(hand, lower_q.inverse() * wrist)

	# Pole in front of the knee. The same plane contains both segments.
	# Its normal fixes bone roll, even when the foot moves across the slope.
	func solve(s: Skeleton3D, parent: Quaternion, pelvis: Vector3) -> void:
		var offset := target - (pelvis + pivot)
		var length := clampf(offset.length(), absf(upper - lower) + 0.0001, upper + lower - 0.0001)
		var down := offset.normalized()
		var pole := Vector3(sign_x * 0.08, 0, 1)
		# Follow the toe with the knee rather than twisting only the ankle.
		if absf(splay) > 0.18:
			pole = pole.rotated(Vector3.UP, sign_x * (splay - signf(splay) * 0.18) * 0.71)
		var lateral := pole.cross(down).normalized()
		var reach := (upper * upper + length * length - lower * lower) / (2.0 * length)
		var knee := down * reach + down.cross(lateral) * sqrt(maxf(0.0, upper * upper - reach * reach))
		var thigh_y := knee.normalized()
		var shin_y := (down * length - knee).normalized()
		var thigh_q := Basis(lateral, thigh_y, lateral.cross(thigh_y)).get_rotation_quaternion() * thigh_roll
		var shin_q := Basis(lateral, shin_y, lateral.cross(shin_y)).get_rotation_quaternion()
		var shoe_q := Quaternion(Vector3.BACK, roll) * Quaternion(Vector3.UP, sign_x * splay) * Quaternion(Vector3.RIGHT, 2.048 - pitch)
		s.set_bone_pose_rotation(thigh, parent.inverse() * thigh_q)
		s.set_bone_pose_rotation(calf, thigh_q.inverse() * shin_q)
		s.set_bone_pose_rotation(shoe, shin_q.inverse() * shoe_q)
		s.set_bone_pose_rotation(ball, Quaternion(Vector3.LEFT, toe) * toe_rest)


func _init(s: Skeleton3D) -> void:
	rig = s
	var profile: Vector3 = s.get_meta("posture", Vector3.ZERO)
	age = profile.x
	build = profile.y
	casual = profile.z
	width = 0.129 + 0.047 * build + 0.012 * casual - 0.018 * age
	for i in SPINE.size():
		var bone := s.find_bone(SPINE[i])
		spine.append(bone)
		neutral.append(Quaternion(Vector3.FORWARD, LEVEL[i] * RAD) * s.get_bone_global_rest(bone).basis.get_rotation_quaternion())
	pelvis_rest = s.get_bone_global_rest(spine[0]).origin
	root_inverse = s.get_bone_global_rest(s.get_bone_parent(spine[0])).basis.get_rotation_quaternion().inverse()
	legs = [Limbs.new(s, "_l"), Limbs.new(s, "_r")]
	for side in legs:
		side.room = s.get_meta("arm_room", 0.0)


static func event(t: float, keys: Array) -> float:
	var at := fposmod(t, float(keys[-1][0]))
	for i in range(1, keys.size()):
		if at <= keys[i][0]:
			return lerpf(keys[i-1][1], keys[i][1], smoothstep(keys[i-1][0], keys[i][0], at))
	return keys[0][1]


static func curve(keys: Array, t: float) -> float:
	var x := clampf(t, 0.0, 1.0) * (keys.size() - 1)
	var i := mini(int(x), keys.size() - 2)
	return cubic_interpolate(keys[i], keys[i+1], keys[maxi(i-1,0)], keys[mini(i+2,keys.size()-1)], x-i)


func stand(t: float) -> void:
	var load_side := event(t * (1.0 - 0.14 * age) + casual * 4.0, LOAD)
	breath = curve(BREATH, fposmod(t * (1.0 + 0.035 * build) / 4.3, 1.0))
	look = event(t + 2.1 * build, LOOK)
	nod = 1.6 + 6.0 * age + 2.5 * build + absf(look) * 0.11 - breath * 0.8
	# Stand up as far as the legs allow. The leg under the weight ends almost
	# straight and the free knee gives, as when a person really rests on one leg.
	stretch = 0.9975 - 0.010 * age
	drop = -0.012
	shift = (width * 0.66 - 0.012 * age) * load_side
	tilt = load_side * (4.4 - age)
	# The sternoclavicular joints glide by a few millimetres as the
	# loaded shoulder relaxes. Keep the two shoulders in opposition.
	collar_drop = 0.0032 * load_side
	twist = -3.6 * load_side
	chest = -twist
	bank = 0.0
	lean = 1.5 + 9.0 * age + 2.7 * build + 1.8 * casual - 0.9 * breath
	for side in legs:
		var out := side.sign_x
		side.target = Vector3(out * width, side.ankle, 0.01 - out * (0.046 + 0.016 * casual))
		side.splay = 0.104 + 0.06 * build
		side.pitch = 0.0
		side.toe = 0.0
		side.roll = 0.0
		side.swing = -6.5 - lean * 0.5 - out * (load_side * 3.7 + 1.6 * breath)
		side.flex = 19.0 + 7.0 * age + 8.0 * build + 3.0 * out * load_side
		side.spread = 10.1 + 14.5 * age + 5.2 * build + 2.0 * casual - 1.4 * out * load_side


func draw() -> void:
	var hips := Quaternion(Vector3.UP, -twist * RAD) * Quaternion(Vector3.BACK, tilt * RAD) * neutral[0]
	var pelvis := pelvis_rest + Vector3(shift, -drop, 0)
	for side in legs:
		side.pivot = hips * side.hip
		var offset := pelvis + side.pivot - side.target
		# Keep both ankles exactly on target without stretching a short leg.
		var max_reach := (side.upper + side.lower) * stretch
		var vertical := sqrt(maxf(0.0, max_reach * max_reach - offset.x * offset.x - offset.z * offset.z))
		pelvis.y -= maxf(0.0, offset.y - vertical)
	rig.set_bone_pose_position(spine[0], root_inverse * (pelvis - rig.get_bone_global_rest(rig.get_bone_parent(spine[0])).origin))
	rig.set_bone_pose_rotation(spine[0], root_inverse * hips)
	var parent := hips
	var shoulder := Quaternion.IDENTITY
	for i in range(1, 6):
		var share := minf(1.0, i / 3.0)
		var yaw := lerpf(twist, chest, share)
		var roll := lerpf(tilt, -tilt * 0.78 + bank, share)
		var pitch := lean * (0.48 + 0.52 * share)
		if i >= 4:
			var head_weight := 0.53 if i == 4 else 1.0
			yaw = lerpf(yaw, look + chest * 0.14, head_weight)
			roll = lerpf(roll, bank * 0.48, head_weight)
			pitch = lerpf(pitch, nod, head_weight)
		var q := Quaternion(Vector3.UP, -yaw * RAD) * Quaternion(Vector3.BACK, roll * RAD) * Quaternion(Vector3.RIGHT, pitch * RAD) * neutral[i]
		rig.set_bone_pose_rotation(spine[i], parent.inverse() * q)
		if i == 3:
			shoulder = q
		parent = q
	for side in legs:
		var slide := shoulder.inverse() * Vector3.DOWN * (side.sign_x * collar_drop)
		rig.set_bone_pose_position(side.collar, rig.get_bone_rest(side.collar).origin + slide)
		side.arms(rig, shoulder, breath)
		side.solve(rig, hips, pelvis)
