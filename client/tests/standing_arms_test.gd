extends Node
## Nobody's arms go through their own body (#2022): standing, walking and running,
## for slim, heavy and muscular people. How a body is built must not change.
##
## Run: godot --headless --path client res://tests/standing_arms_test.tscn

const BODIES := {
	"plain": {},
	"slim": {"body_slim": 1.0, "body_female": 1.0},
	"heavy": {"body_heavy": 1.0, "belly": 1.0, "hips_wide": 1.0},
	"muscular": {"torso_muscle": 1.0, "torso_broad": 1.0, "shoulders_broad": 1.0, "arms_muscle": 1.0},
}
## How far inside the shoulder an elbow may be, in metres.
const ELBOW_SLACK := 0.02

var _failed := false


func _ready() -> void:
	for label: String in BODIES:
		var person := CharacterFactory.build({"version": 3, "shapes": BODIES[label]})
		var skeleton := CharacterFactory.find_skeleton(person)
		var built := CharacterFactory.fingerprint(person)
		add_child(person)
		await get_tree().process_frame
		_check_arms(skeleton, "%s, standing" % label)
		_check(CharacterFactory.fingerprint(person) == built, "%s: the pose changes how the body is built" % label)
		var walk := WalkLocomotion.new()
		add_child(walk)
		walk.bind(person)
		for running: bool in [false, true]:
			for step in 12:
				walk.apply_phase(TAU * step / 12.0, running)
				_check_arms(skeleton, "%s, %s %d" % [label, "running" if running else "walking", step])
		walk.free()
		person.free()
	if not _failed:
		print("TEST PASS — arms stay beside the body")
	get_tree().quit(1 if _failed else 0)


func _check_arms(skeleton: Skeleton3D, what: String) -> void:
	for side: String in ["_l", "_r"]:
		var out := 1.0 if side == "_l" else -1.0
		var shoulder := _at(skeleton, "upperarm" + side).x * out
		var elbow := _at(skeleton, "lowerarm" + side).x * out
		var hand := _at(skeleton, "hand" + side).x * out
		var hip := _at(skeleton, "thigh" + side).x * out
		_check(elbow > shoulder - ELBOW_SLACK, "%s: the elbow%s is %.0f mm inside the shoulder" % [what, side, (shoulder - elbow) * 1000.0])
		_check(hand > hip, "%s: the hand%s is in front of the body" % [what, side])


func _at(skeleton: Skeleton3D, bone: String) -> Vector3:
	return skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin


func _check(ok: bool, what: String) -> void:
	if not ok and not _failed:
		_failed = true
		print("TEST FAIL — ", what)
