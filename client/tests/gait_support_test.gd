extends Node
## Measure #224 from the posed player on level ground and 15% grades, including the heel
## and toe portions of stance. No driver phase, desired target or gait helper.
## Oversample the 60 Hz trajectory 4x so even a sprint contact spans 18+ ticks.

const HZ := 240.0
const FLOOR_M := 0.001
const MAX_DRIFT_M := 0.0005
# Calibrated markers on the kit's rigid shoe, in metres relative to the ankle.
# Undo the foot bone's downward bind angle before projecting into sole space.
const HEEL := -0.049
const BALL := 0.134
const SOLE := Basis(Vector3.RIGHT, -2.048)

# Steps/s, whole support (ms), both down (+ms) or both up (-ms),
# pelvis peak-to-peak (mm), pelvic and chest yaw peak-to-peak (degrees).
const EXPECTED := {
	1.6:  [2.25, 519.0,   73.0, 60.0,  7.7, 16.6],
	6.0:  [2.93, 138.0, -204.0, 94.0, 14.6, 23.9],
	10.5: [4.29,  79.0, -154.0, 94.0, 18.4, 27.6],
}

var _errors := PackedStringArray()


class Foot:
	var sole_height: float
	var index: int
	var down := false
	var strikes: Array[int] = []
	var duration: Array[int] = []
	var low: Vector3
	var high: Vector3
	var slide := Vector3.ZERO
	var min_y := INF
	var lift := 0.0

	func _init(skel: Skeleton3D, side: String) -> void:
		index = skel.find_bone("foot_" + side)
		sole_height = skel.get_bone_global_rest(index).origin.y

	func observe(skel: Skeleton3D, tick: int, slope: float) -> void:
		var shoe := skel.global_transform * skel.get_bone_global_pose(index)
		var axes := shoe.basis.orthonormalized() * SOLE
		var base := shoe.origin - axes.y * sole_height
		var pivot := HEEL if axes.z.y + axes.z.z * slope > 0 else BALL
		var bearing := base + axes.z * pivot
		lift = bearing.y + bearing.z * slope
		min_y = minf(min_y, lift)
		if lift <= FLOOR_M:
			# Express heel and ball in one footprint. Switching which end
			# bears weight must not count 183 mm of normal roll as sliding.
			var footprint := bearing - skel.global_basis.z * pivot / sqrt(1.0 + slope * slope)
			if not down:
				if tick > 0:
					strikes.append(tick)
				low = footprint
				high = footprint
			low = low.min(footprint)
			high = high.max(footprint)
			slide = slide.max(high - low)
			down = true
		elif down:
			if not strikes.is_empty():
				duration.append(tick - strikes[-1])
			down = false

	func rate() -> float:
		if strikes.size() < 2:
			return 0.0
		return 2.0 * HZ * (strikes.size() - 1) / (strikes[-1] - strikes[0])

	func summary() -> String:
		var ticks := "%s-%s" % [duration.min(), duration.max()]
		return "%.3f steps/s %s ticks, drift %.3f/%.3f mm" % [
			rate(), ticks, slide.x * 1000, slide.z * 1000]


# Normalised dot product across the complete sequence. A stationary side
# gives zero, and opposite motion with different amplitudes approaches +1.
class Pair:
	var dot := 0.0
	var length_a := 0.0
	var length_b := 0.0
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)

	func add(a: float, b: float) -> void:
		dot += a * b
		length_a += a * a
		length_b += b * b
		low = low.min(Vector2(a, b))
		high = high.max(Vector2(a, b))

	func opposition() -> float:
		return -dot / maxf(sqrt(length_a * length_b), 0.000001)


func _ready() -> void:
	for body: String in ["wanderer", "villager", "elder", "brute"]:
		var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/%s.json" % body)
		var subject := LocomotionTestSupport.build_subject(self, recipe, [], "support")
		if not subject.problem.is_empty():
			_errors.append(body + " " + subject.problem)
			continue
		var player: Player = subject.player
		for slope: float in [0.0, 0.15, -0.15]:
			player.ground_height_provider = func(_x: float, z: float) -> float: return -z * slope
			for speed: float in EXPECTED:
				_measure(slope, body, speed, player, subject.skeleton, subject.animator)
		player.free()
	if not _errors.is_empty():
		push_error("\n".join(_errors))
		get_tree().quit(1)
		return
	print("TEST PASS — 36 measured gaits hold contact, cadence, weight transfer and arm clearance")
	get_tree().quit(0)


func _measure(slope: float, body: String, speed: float, player: Player, skel: Skeleton3D, drive: WalkLocomotion) -> void:
	var feet := [Foot.new(skel, "l"), Foot.new(skel, "r")]
	var low := INF
	var high := -INF
	var trunk := Pair.new()
	var elbows := Pair.new()
	var wrists := Pair.new()
	var clearance := INF
	var periods: Array[int] = []
	var since := -1
	var peak := 0.0
	var lowest_peak := INF
	var unexpected := false
	# Half a second to settle after a change of speed, then four seconds
	# including at least three complete supports on each side.
	for tick in range(-120, 960):
		player.position.z = -speed * tick / HZ
		player.position.y = -player.position.z * slope
		drive.advance_motion(speed, true, speed > 6.0, 1.0 / HZ)
		if tick < 0:
			continue
		var pelvis := skel.get_bone_global_pose(skel.find_bone("pelvis"))
		low = minf(low, pelvis.origin.y)
		high = maxf(high, pelvis.origin.y)
		var chest := skel.get_bone_global_pose(skel.find_bone("spine_03"))
		trunk.add(_yaw(pelvis), _yaw(chest))
		var legs := _span(skel, "foot")
		elbows.add(legs, _span(skel, "lowerarm"))
		wrists.add(legs, _span(skel, "hand"))
		for i in 2:
			var side := "_l" if i == 0 else "_r"
			var sign_x := 1.0 if i == 0 else -1.0
			var hip := _bone(skel, "thigh" + side)
			for joint in ["lowerarm", "hand", "middle_01"]:
				var arm := _bone(skel, joint + side)
				clearance = minf(clearance, sign_x * (arm.x - hip.x))
			feet[i].observe(skel, tick, slope)
		if feet[0].down == feet[1].down:
			if feet[0].down != (speed == 1.6):
				unexpected = true
			if since < 0:
				since = tick
				peak = 0.0
			peak = maxf(peak, minf(feet[0].lift, feet[1].lift))
		elif since >= 0:
			if since > 0:
				periods.append(tick - since)
				lowest_peak = minf(lowest_peak, peak)
			since = -1

	var label := "%s %.1f m/s grade %.2f" % [body, speed, slope]
	var e: Array = EXPECTED[speed]
	if body == "elder":
		# Shorter stride, independent measured targets at the same speeds.
		# Keep every threshold, including the 0.5 mm whole-support limit.
		e = {
			1.6: [2.35, 504.0, 79.0, 60.0, 7.4, 15.9],
			6.0: [3.00, 133.0, -202.0, 94.0, 14.6, 23.9],
			10.5: [4.36, 79.0, -150.0, 94.0, 18.4, 27.6],
		}[speed]
	var bob := (high - low) * 1000.0
	var yaw := trunk.high - trunk.low
	print("%s L %s R %s overlap/flight %s-%s ticks, bob %.1f mm, yaw %.1f/%.1f°, opposition %.3f/%.3f/%.3f, arm margin %.1f mm" % [
		label, feet[0].summary(), feet[1].summary(), periods.min(), periods.max(), bob, yaw.x, yaw.y,
		trunk.opposition(), elbows.opposition(), wrists.opposition(), clearance * 1000.0])
	for i in 2:
		var foot: Foot = feet[i]
		var side := label + (" left" if i == 0 else " right")
		if foot.slide.x > MAX_DRIFT_M or foot.slide.z > MAX_DRIFT_M or foot.min_y < -FLOOR_M:
			_errors.append(side + " sole slid or penetrated the floor")
		if not _durations_match(foot.duration, e[1]) or absf(foot.rate() - e[0]) > 0.04:
			_errors.append(side + " support duration or cadence")
	if unexpected or not _durations_match(periods, absf(e[2])) or periods.size() < feet[0].strikes.size() + feet[1].strikes.size() - 2:
		_errors.append(label + " missing or mistimed double support / flight")
	if speed > 1.6 and lowest_peak < 0.09:
		_errors.append(label + " insufficient clearance in flight")
	if absf(bob - e[3]) > 5.0 or absf(yaw.x - e[4]) > 1.7 or absf(yaw.y - e[5]) > 2.0 or trunk.opposition() < 0.97:
		_errors.append(label + " pelvis bob or counter-rotation")
	if minf(elbows.opposition(), wrists.opposition()) < 0.92 or clearance < 0.035:
		_errors.append(label + " arm timing or clearance")


func _durations_match(ticks: Array[int], expected_ms: float) -> bool:
	if ticks.size() < 3:
		return false
	for duration in ticks:
		if absf(duration * 1000.0 / HZ - expected_ms) > 8.0:
			return false
	return true


func _yaw(frame: Transform3D) -> float:
	return rad_to_deg(atan2(frame.basis.x.z, frame.basis.x.x))


func _bone(skel: Skeleton3D, bone: String) -> Vector3:
	return skel.get_bone_global_pose(skel.find_bone(bone)).origin


func _span(skel: Skeleton3D, bone: String) -> float:
	return _bone(skel, bone + "_l").z - _bone(skel, bone + "_r").z
