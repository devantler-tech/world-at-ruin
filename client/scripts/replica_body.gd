extends MeshInstance3D
## One world-space anchor. A known kind carries a skinned model as a child.
## Only the neutral fallback uses the anchor's own mesh.

const HOUND_RADIUS_M := 0.30  # The smaller demo actors wear the kit at its baked size.
const HOUND_STRIDE_M := 1.28
const HOUND_DROP_M := 0.04

var kind: int
var detail_level := 0
var _model: Node3D
var _walk: WalkLocomotion
var _hound: Skeleton3D
var _legs: Array[HoundLeg] = []
var _phase := 0.0
var _moving := false


## Fitting the clothes includes cutting away covered triangles. Do that once
## per view. Instances share meshes, textures and skins but own their bones.
static func dressed_player() -> PackedScene:
	var model := CharacterFactory.build({
		"version": 3,
		"skin": "skin_male_deep",
		"equipment": {"torso": "shirt_ragged", "legs": "pants_wool", "feet": "shoes_cloth"},
	})
	var scene := PackedScene.new()
	for part in model.find_children("*", "", true, false):
		# Include the clothes added at runtime. Skip the fully covered wrap.
		if part is MeshInstance3D and not part.visible:
			part.free()
		else:
			part.owner = model
	scene.pack(model)
	model.free()
	return scene


func dress(player: PackedScene, id: int) -> void:
	if kind == WireCodec.ENTITY_PLAYER:
		_model = player.instantiate()
		# Packing does not retain the factory's one-shot ready callback.
		StandingArms.apply(CharacterFactory.find_skeleton(_model))
		var idle := _model.get_node("BreathingIdle") as BreathingIdle
		idle.phase_offset = fposmod(id * 1.7, BreathingIdle.BREATH_PERIOD)
		_walk = WalkLocomotion.new()
		_walk.bind(_model)
		add_child(_walk)
	else:
		_model = CreatureFactory.build({"version": 1, "tint": "bone"})
		_hound = CreatureFactory.find_skeleton(_model)
		for leg in ["fl", "fr", "bl", "br"]:
			_legs.append(HoundLeg.new(_hound, leg))
	add_child(_model)


func chest() -> Vector3:
	return _model.global_position + Vector3.UP


func place(at: Vector3, radius_m: float, ground: Callable, entering: bool, dt := 1.0 / GroundStep.TICK_HZ) -> void:
	var travel := at - global_position
	global_position = at
	if _model == null:
		return
	if _hound != null:
		_model.scale = Vector3.ONE * (radius_m / HOUND_RADIUS_M)
	# The demo zone simulates a flat floor. Like the predicted wanderer,
	# follow the terrain visually without changing the authoritative point.
	if entering or travel != Vector3.ZERO:
		var height := 0.0
		if at.y == 0.0 and ground.is_valid():
			var sample := float(ground.call(at.x, at.z))
			if sample > WorldGen.NO_GROUND:
				height = sample
		_model.position.y = height
	travel.y = 0.0
	if _walk != null:
		_walk.ground_height = ground if at.y == 0.0 else Callable()
	if entering or travel == Vector3.ZERO:
		stand(dt)
		return
	# The human faces +Z, the hound -Z. Stride follows horizontal travel,
	# never the render rate or the number of times a packet is polled.
	_model.rotation.y = atan2(travel.x, travel.z) + (PI if _hound != null else 0.0)
	_moving = true
	if _walk != null:
		_walk.stationary = false
		var speed := travel.length() / dt
		_walk.advance_motion(speed, true, speed > Player.WALK_SPEED, dt)
	else:
		_phase = fposmod(_phase + TAU * travel.length() / (HOUND_STRIDE_M * _model.scale.x), TAU)
		var root := _hound.find_bone("root")
		_hound.set_bone_pose_position(root, _hound.get_bone_rest(root).origin + Vector3.DOWN * HOUND_DROP_M)
		for leg in _legs:
			leg.step(_hound, _phase)


func stand(dt := 1.0 / GroundStep.TICK_HZ) -> void:
	if _walk != null:
		if not _walk.stationary:
			_walk.advance_motion(0.0, true, false, dt)
			_walk.stationary = _walk.settled()
	elif _moving:
		_hound.reset_bone_poses()
	_moving = false
	_phase = 0.0


## The kit's front knees fold back and the hind knees forward. Trot on
## diagonal pairs using the same planted-foot path and solve as the player.
class HoundLeg:
	const REACH_M := 0.12
	var opposite: bool
	var bend: float
	var length: Vector2
	var angle: Vector2
	var height: float
	var bones: Array[int]
	var rest: Array[Quaternion] = []
	var axis: Array[Vector3] = []

	func _init(rig: Skeleton3D, leg: String) -> void:
		opposite = leg in ["fr", "bl"]
		bend = -1.0 if leg.begins_with("f") else 1.0
		bones = [rig.find_bone("leg_" + leg + "_upper"), rig.find_bone("leg_" + leg + "_lower"),
			rig.find_bone("foot_" + leg)]
		for bone in bones:
			# Express the lateral axis in each joint's own resting frame.
			rest.append(rig.get_bone_rest(bone).basis.get_rotation_quaternion())
			axis.append((rig.get_bone_global_rest(bone).basis.inverse() * Vector3.RIGHT).normalized())
		for i in 2:
			var segment := rig.get_bone_global_rest(bones[i + 1]).origin - rig.get_bone_global_rest(bones[i]).origin
			length[i] = Vector2(segment.z, segment.y).length()
			angle[i] = atan2(-segment.z, -segment.y)
			height -= segment.y

	func step(rig: Skeleton3D, phase: float) -> void:
		var stance := WalkLocomotion.stance_fraction(REACH_M, HOUND_STRIDE_M)
		var u := WalkLocomotion.cycle_position(phase, stance, opposite)
		var paw := WalkLocomotion.foot_path(u, stance, REACH_M, 0.06)
		var target := Vector2(paw.x * bend, paw.y + HOUND_DROP_M - height)
		var turn := WalkLocomotion.solve_leg(length.x, length.y, target) * bend - angle
		# Relative knee turn, then undo the whole chain to keep the paw flat.
		var rotations := Vector3(turn.x, turn.y - turn.x, -turn.y)
		for i in 3:
			rig.set_bone_pose_rotation(bones[i], rest[i] * Quaternion(axis[i], rotations[i]))
