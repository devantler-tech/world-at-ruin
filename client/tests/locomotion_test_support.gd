class_name LocomotionTestSupport
extends RefCounted
## Real Player fixtures for directly driven motion laws. The suite selects its
## flags and may re-enable physics for its runtime-hook scenario.


static func recipe_fixture(path: String) -> Dictionary:
	var loaded = CharacterFactory.load_recipe(path)
	if loaded is not Dictionary:
		return {"problem": "could not load %s" % path}
	return {"problem": "", "recipe": loaded}


static func require_recipe(path: String, fail: Callable) -> Dictionary:
	var fixture := recipe_fixture(path)
	if not fixture["problem"].is_empty():
		fail.call(fixture["problem"])
		return {}
	var recipe: Dictionary = fixture["recipe"]
	if recipe.is_empty():
		fail.call("empty recipe %s" % path)
	return recipe


## Builds the recipe's character for a capture tool, or names why it could not.
static func recipe_body(path: String) -> Dictionary:
	var fixture := recipe_fixture(path)
	if not fixture["problem"].is_empty():
		return fixture
	var body := CharacterFactory.build(fixture["recipe"])
	if body == null:
		return {"problem": "could not build %s" % path}
	return {"problem": "", "body": body}


static func build_subject(parent: Node, recipe: Dictionary, bones: Array, motion: String) -> Dictionary:
	var player := Player.new()
	parent.add_child(player)
	player.set_physics_process(false)
	player.set_character(recipe)
	var skeleton := CharacterFactory.find_skeleton(player.get_node("Visual"))
	if skeleton == null:
		player.free()
		return {"problem": "real Player path built no recipe skeleton"}
	for bone_name: String in bones:
		if skeleton.find_bone(bone_name) < 0:
			player.free()
			return {"problem": "the shipped rig has no required %s bone %s" % [motion, bone_name]}
	var animator := player.get_node_or_null("WalkLocomotion")
	if animator == null:
		player.free()
		var description := "shipping locomotion" if motion == "jump" else "WalkLocomotion"
		return {"problem": "real Player path has no %s driver" % description}
	return {"problem": "", "player": player, "skeleton": skeleton, "animator": animator}


## Compare animation contributions rather than independently imported rests.
static func snapshot(skeleton: Skeleton3D, bones: Array) -> Dictionary:
	var result := {}
	for bone_name: String in bones:
		var bone := skeleton.find_bone(bone_name)
		var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
		result[bone_name] = rest.inverse() * skeleton.get_bone_pose_rotation(bone)
	return result


## Exact near zero, where angle_to's acos cannot resolve single-precision dust.
static func rotation_distance(a: Quaternion, b: Quaternion) -> float:
	var delta := a.inverse() * b
	return 2.0 * atan2(Vector3(delta.x, delta.y, delta.z).length(), absf(delta.w))


## The caller retains its angle definition and tolerance. In particular jump's
## angle_to contract is distinct from walk's near-zero comparison.
static func pose_difference(a: Dictionary, b: Dictionary, bones: Array, epsilon: float, distance: Callable) -> Dictionary:
	for bone_name: String in bones:
		var apart: float = distance.call(a[bone_name], b[bone_name])
		if apart > epsilon:
			return {"bone": bone_name, "angle": apart}
	return {}


## Report the first difference through the caller's existing failure method.
## Empty messages still return false without emitting a failure, and the caller
## retains its bone list, epsilon and distinct rotation-distance definition.
static func same_pose(a: Dictionary, b: Dictionary, bones: Array, epsilon: float, distance: Callable, message: String, fail: Callable) -> bool:
	var difference := pose_difference(a, b, bones, epsilon, distance)
	if not difference.is_empty():
		return fail.call("%s (%s differs by %.6f rad)" %
			[message, difference["bone"], difference["angle"]]) if not message.is_empty() else false
	return true


## Drive every starting character through the real player on one wide floor.
## [param exercise] takes the player and its skeleton, and returns a problem or
## nothing. The inputs it pressed are released before the next body.
static func on_every_player(host: Node, bones: Array, motion: String, inputs: Array, exercise: Callable) -> String:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80.0, 0.2, 80.0)
	shape.shape = box
	shape.position.y = -0.1
	ground.add_child(shape)
	host.add_child(ground)
	for key: String in ["wanderer", "villager", "elder", "brute"]:
		var subject := build_subject(host, CharacterFactory.load_recipe("res://recipes/%s.json" % key), bones, motion)
		var problem: String = subject["problem"]
		if problem.is_empty():
			var player: Player = subject["player"]
			player.position.y = 0.02
			player.set_physics_process(true)
			problem = await exercise.call(player, subject["skeleton"])
			for action: String in inputs:
				Input.action_release(action)
			player.free()
		if not problem.is_empty():
			return "%s, %s" % [key, problem]
	return ""
