extends Node
## Measure the posed body through the same bind and tick as the player.
## A frozen capture pose, moving feet, or a head carried only by the chest
## can all look plausible in one frame.

const RECIPES := ["wanderer", "villager", "elder", "brute"]
const FOOT_MARKERS := ["foot_l", "foot_r", "ball_l", "ball_r"]


func _ready() -> void:
	var widths := {}
	for name_key: String in RECIPES:
		var recipe = CharacterFactory.load_recipe("res://recipes/%s.json" % name_key)
		var model := CharacterFactory.build(recipe)
		add_child(model)
		var driver := WalkLocomotion.new()
		add_child(driver)
		driver.bind(model)
		var rig := CharacterFactory.find_skeleton(model)
		var identity := CharacterFactory.fingerprint(model)
		var problem := _check_pose(driver, rig)
		if identity != CharacterFactory.fingerprint(model):
			problem = "idle modified the saved identity"
		var width := _point(rig, "foot_l").x - _point(rig, "foot_r").x
		for other: String in widths:
			if absf(width - float(widths[other])) < 0.005:
				problem = "the stance has the same span as " + other
		widths[name_key] = width
		driver.free()
		model.free()
		if not problem.is_empty():
			_fail("%s, %s" % [name_key, problem])
			return
	if widths["brute"] - widths["elder"] < 0.06:
		_fail("the Brute lacks a wider base than the Elder")
		return
	print("TEST PASS — four distinct stances transfer weight over fixed feet with curled hands and independent glances")
	get_tree().quit(0)


func _check_pose(driver: WalkLocomotion, rig: Skeleton3D) -> String:
	for side in ["_l", "_r"]:
		for digit in ["index", "middle", "ring", "pinky"]:
			for joint in 3:
				var bone := rig.find_bone("%s_0%d%s" % [digit, joint + 1, side])
				var rest := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
				var turn := rest.inverse() * rig.get_bone_pose_rotation(bone)
				var bend := rad_to_deg(turn.get_euler().x)
				if bend < 10.0 or bend > 65.0:
					return "unrelaxed %s, %.1f degrees" % [rig.get_bone_name(bone), bend]
	var anchors := {}
	var low := INF
	var high := -INF
	var previous_side := 0
	var changes := 0
	for tick in 2160:
		driver._physics_process(1.0 / 60.0)
		driver.advance_motion(0.0, true, false, 1.0 / 60.0)
		for marker: String in FOOT_MARKERS:
			var at := _point(rig, marker)
			if tick == 0:
				anchors[marker] = at
			if at.distance_to(anchors[marker]) > 0.001:
				return "%s moved off the ground anchor at tick %d" % [marker, tick]
		var pelvis := _point(rig, "pelvis").x
		var l := _point(rig, "foot_l").x
		var r := _point(rig, "foot_r").x
		var share := inverse_lerp(r, l, pelvis)
		var hips := _point(rig, "thigh_l").y - _point(rig, "thigh_r").y
		var shoulders := _point(rig, "upperarm_l").y - _point(rig, "upperarm_r").y
		if share > 0.71 or share < 0.29:
			var side := 1 if share > 0.5 else -1
			if hips * side <= 0.003 or shoulders * side >= -0.003:
				return "hip and shoulder load disagree at tick %d" % tick
			if previous_side != 0 and previous_side != side:
				changes += 1
			previous_side = side
		var head := rig.get_bone_global_pose(rig.find_bone("head")).basis.z
		var chest := rig.get_bone_global_pose(rig.find_bone("spine_03")).basis.z
		var glance := angle_difference(atan2(chest.x, chest.z), atan2(head.x, head.z))
		low = minf(low, glance)
		high = maxf(high, glance)
	if changes < 2:
		return "the body never shifted to the other foot and back"
	if low > -0.15 or high < 0.15 or high - low < 0.4:
		return "no glance in both directions relative to the chest"
	return ""


func _point(rig: Skeleton3D, bone: String) -> Vector3:
	return rig.get_bone_global_pose(rig.find_bone(bone)).origin


func _fail(reason: String) -> void:
	print("TEST FAIL — " + reason)
	get_tree().quit(1)
