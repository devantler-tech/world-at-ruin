extends "res://tests/boolean_verdict.gd"
## Follow the actual idle clock and inspect the active material on the fitted
## eye surface. A schedule disconnected from the character cannot pass.

var _portrait := WardrobePortrait.new()


func _ready() -> void:
	add_child(_portrait)
	_portrait.size = Vector2(352, 390)
	_portrait.setup()
	var signatures := {}
	for look: String in CharacterCreator.PRESETS:
		var recipe: Dictionary = CharacterFactory.load_recipe(ArchetypePortrait.recipe_path(look))
		_portrait.dress(recipe, {})
		var motion = _portrait._body.get_node_or_null("EyeMotion")
		if motion == null:
			_fail("missing motion on the fitted eyes")
			return
		var signature: Vector3 = motion.synchronize_to(0.0)
		_check(signatures.has(signature), false, "shared starting gaze")
		signatures[signature] = true
		var closed_at := _timeline(motion)
		_projection(motion, closed_at)
		var seed_value: int = motion.seed
		recipe.erase("equipment")
		_portrait.dress(recipe, {})
		motion = _portrait._body.get_node("EyeMotion")
		_check(motion.seed == seed_value and motion.synchronize_to(0.0) == signature, true, "redress changed gaze")
		if _failed:
			return
	await _hold()
	if not _failed:
		print("TEST PASS — fitted eyes blink, rest, repeat, hold for Inspect and sleep at distance")
		get_tree().quit(0)


func _timeline(motion: Node) -> float:
	var previous: Vector3 = motion.sample(0.0, motion.seed)
	var last := -10.0
	var first := -1.0
	var singles := 0
	var doubles := 0
	var changes := 0
	var intervals := {}
	var active := 0
	for tick in range(1, 120 * 180):
		var now := tick / 120.0
		var frame: Vector3 = motion.sample(now, motion.seed)
		_check(absf(frame.x) < 0.14 and absf(frame.y) < 0.06 and frame.z >= 0.0 and frame.z <= 1.0, true, "eye excursion")
		if frame.x != previous.x or frame.y != previous.y:
			changes += 1
			active += 1
			_check(active < 10, true, "gaze swept instead of stepping")
		else:
			active = 0
		if frame.z == 1.0 and previous.z < 1.0:
			if first < 0.0:
				first = now
			elif now - last < 0.5:
				doubles += 1
			else:
				singles += 1
				intervals[roundi((now - last) * 10)] = true
			last = now
		previous = frame
	_check(singles > 34 and doubles > 0 and doubles < singles / 2 and intervals.size() > 10, true, "missing irregular blinks")
	_check(changes > 600 and changes < 2200, true, "missing eye steps or rests")
	return first


func _projection(motion: Node, closed_at: float) -> void:
	var mesh := CharacterFactory.find_skinned_mesh(_portrait._rig)
	var material := mesh.get_active_material(1) as ShaderMaterial
	var chart := mesh.mesh.get_meta("sockets").surface_get_material(1) as StandardMaterial3D
	var head := _portrait._rig.find_bone("head")
	var initial := _portrait._rig.get_bone_global_pose(head)
	var closed: Vector3 = motion.synchronize_to(closed_at)
	_check(material != null and material.next_pass == null, true, "eyes need a single draw")
	if _failed:
		return
	_check(material.get_shader_parameter("iris") == chart.albedo_texture, true, "wrong iris chart")
	_check(closed.z == 1.0 and mesh.get_instance_shader_parameter("eye_pose") == closed, true, "missing lid over iris")
	_check(mesh.get_instance_shader_parameter("eyelid_tone") == motion._tone, true, "missing lid tone")
	var opened: Vector3 = motion.synchronize_to(0.0)
	_check(opened.z < 1.0 and mesh.get_instance_shader_parameter("eye_pose") == opened, true, "lid stuck shut")
	_check(motion.synchronize_to(closed_at) == closed, true, "seeking changed the pose")
	_check(_portrait._rig.get_bone_global_pose(head) == initial, true, "eye motion moved the head")


func _packed(eyes: Node, body: MeshInstance3D) -> void:
	var actor := CharacterFactory.build(CharacterFactory.load_recipe(ArchetypePortrait.recipe_path("villager")))
	for part in actor.find_children("*", "", true, false):
		part.owner = actor
	var packed := PackedScene.new()
	_check(packed.pack(actor) == OK, true, "could not pack visitor")
	var person: int = actor.get_node("EyeMotion").seed
	actor.free()
	var visitor := packed.instantiate()
	_portrait._studio.add_child(visitor)
	var copy := visitor.get_node("EyeMotion")
	var face := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(visitor))
	_check(copy.seed == person and person != eyes.seed, true, "packed eyes lost identity")
	_check(face.get_active_material(1) == body.get_active_material(1), true, "unshared eye shader")
	var held: Vector3 = eyes.frame
	var pose: Vector3 = copy.synchronize_to(0.0)
	_check(pose != held and face.get_instance_shader_parameter("eye_pose") == pose, true, "visitor pose")
	_check(body.get_instance_shader_parameter("eye_pose") == held, true, "visitor moved another gaze")
	visitor.free()


func _hold() -> void:
	_portrait.dress(CharacterFactory.load_recipe(ArchetypePortrait.recipe_path("wanderer")), {})
	var body := CharacterFactory.find_skinned_mesh(_portrait._rig)
	var eyes := _portrait._body.get_node("EyeMotion")
	_portrait.inspect("shirt_ragged", true, "torso")
	await get_tree().process_frame
	var held: Vector3 = eyes.synchronize_to(2.2)
	_packed(eyes, body)
	for i in 12:
		await get_tree().process_frame
		_check(eyes.frame == held, true, "Inspect advanced the eyes")
	_portrait._idle.synchronize_to(0.0)
	await get_tree().process_frame
	_check(eyes.frame == eyes.sample(0.0, eyes.seed), true, "Inspect ignored a clock seek")
	_portrait.whole()
	await get_tree().process_frame
	_check(eyes.frame == eyes.sample(_portrait._idle.current_time(), eyes.seed), true, "eyes lost the idle clock")
	_portrait._camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_portrait._camera.position = Vector3(0, 1.5, 6)
	var active := body.get_active_material(1)
	eyes._check_distance()
	_check(not eyes.is_processing() and body.get_instance_shader_parameter("eye_pose") == Vector3.ZERO, true, "distant eyes still running")
	_check(body.get_active_material(1) == active, true, "material changed at distance")
	_portrait._camera.position.z = 1.5
	eyes._check_distance()
	_check(eyes.is_processing() and body.get_instance_shader_parameter("eye_pose") == eyes.frame, true, "eyes never woke up")
