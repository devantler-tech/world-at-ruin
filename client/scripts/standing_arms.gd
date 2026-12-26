class_name StandingArms
extends RefCounted
## Where the arms hang when a person stands: beside the body, not inside it.
##
## CharacterFactory turns the upper arms down by a fixed angle. That is more than
## this body needs, so they end up past vertical, with the forearms inside the
## stomach (#2022). How a body is BUILT must stay exactly as it shipped, because
## that is a character's identity. So this corrects the POSE, which nothing saves:
## CharacterFactory sets it on every person, and WalkLocomotion starts from it.

const UPPER_ARMS := ["upperarm_l", "upperarm_r"]
## Degrees between a hanging upper arm and vertical, away from the body.
const CLEARANCE_DEG := 9.0


## The rotation a bone has while the person just stands.
static func rotation(skeleton: Skeleton3D, bone: int) -> Quaternion:
	var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
	var bone_name := skeleton.get_bone_name(bone)
	if bone_name not in UPPER_ARMS:
		return rest
	var frame := skeleton.get_bone_global_rest(skeleton.get_bone_parent(bone)).basis.get_rotation_quaternion()
	var arm := (frame * rest) * Vector3.UP
	# The left side is at +X. Positive means away from the body.
	var side := 1.0 if bone_name.ends_with("_l") else -1.0
	# The leg on the right carries no weight, and its arm hangs a little freer.
	var clearance := CLEARANCE_DEG if side > 0.0 else CLEARANCE_DEG + CharacterFactory.FREE_ARM_EXTRA_HANG_DEG
	var now := atan2(arm.x * side, -arm.y)
	var turn := Quaternion(Vector3.BACK, (deg_to_rad(clearance) - now) * side)
	return (frame.inverse() * turn * frame * rest).normalized()


static func apply(skeleton: Skeleton3D) -> void:
	for bone_name: String in UPPER_ARMS:
		var bone := skeleton.find_bone(bone_name)
		if bone < 0:
			push_error("StandingArms: rig has no bone %s" % bone_name)
			continue
		skeleton.set_bone_pose_rotation(bone, rotation(skeleton, bone))
