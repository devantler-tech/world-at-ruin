extends RefCounted
## A capsule can be held up by one side of a step. The two shoes can be
## supported by different surfaces. Keep each leg's length and the ankle's
## attitude while solving to the supporting point under that shoe.

var _rig: Skeleton3D
var _feet: Array[Foot] = []


func _init(rig: Skeleton3D) -> void:
	_rig = rig
	for piece in ["shoes_cloth", "boots_worn", "rime_greaves"]:
		var shoe := rig.get_node_or_null(CharacterFactory.EQUIP_PREFIX + piece) as MeshInstance3D
		if shoe == null or not shoe.visible:
			continue
		var sole := _sole(shoe)
		for side in ["l", "r"]:
			_feet.append(Foot.new(rig, side, sole))
		break


## Shoes are bound to the foot and toes, which turn together. Fit the
## outline once, after the wardrobe and the wearer's proportions are known.
func _sole(item: MeshInstance3D) -> PackedVector3Array:
	var points := KitAssembly.mixed_vertices(item)
	var arrays := item.mesh.surface_get_arrays(0)
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var rest: Array[Transform3D] = []
	for b in item.skin.get_bind_count():
		var bone := item.skin.get_bind_bone(b)
		if bone < 0:
			bone = _rig.find_bone(item.skin.get_bind_name(b))
		rest.append(_rig.get_bone_global_rest(bone) * item.skin.get_bind_pose(b))
	var unique := {}
	var dense := points.size() > 1000
	for i in points.size():
		var p := Vector3.ZERO
		for j in 4:
			var slot := i * 4 + j
			p += (rest[bones[slot]] * points[i]) * weights[slot]
		if dense:
			# High density leather and armour have thousands of stitches
			# above the sole. Keep the lowest surface per centimetre.
			var cell := Vector2i(floori(p.x * 100), floori(p.z * 100))
			if not unique.has(cell) or p.y < unique[cell].y:
				unique[cell] = p
		else:
			unique[p] = p
	return PackedVector3Array(unique.values())


func place(ground: Callable, support: Callable, lifts: Vector2, grounded: bool, forward: Vector3) -> void:
	if _feet.is_empty():
		return
	var world := _rig.global_transform
	var root := world.origin
	var under: float = ground.call(root.x, root.z)
	if not is_finite(under) or absf(root.y - under) > WalkLocomotion.MAX_GROUND_OFFSET_M:
		return
	var drop := 0.0
	for i in _feet.size():
		var foot := _feet[i]
		var ankle := _rig.get_bone_global_pose(foot.ankle)
		var correction: float = support.call((world * ankle) * foot.points)
		if not is_finite(correction):
			return
		var lift := correction + lifts[i] if grounded else maxf(0.0, correction)
		foot.target = ankle.origin + Vector3.UP * lift / world.basis.get_scale().y
		drop = maxf(drop, foot.lowering(_rig))
	# A landing can span both a grade and the full height of a lip.
	# A cliff beyond that reach must not drag the pelvis down with it.
	if drop * world.basis.get_scale().y > WalkLocomotion.MAX_GROUND_OFFSET_M + ExposedSlabGeometry.MAX_THICKNESS:
		return
	if drop > 0.0:
		var pelvis := _rig.find_bone("pelvis")
		var parent := _rig.get_bone_global_pose(_rig.get_bone_parent(pelvis))
		var shift := parent.basis.inverse() * (Vector3.DOWN * drop)
		_rig.set_bone_pose_position(pelvis, _rig.get_bone_pose_position(pelvis) + shift)
	for foot in _feet:
		foot.solve(_rig, forward)


class Foot:
	var hip: int
	var knee: int
	var ankle: int
	var points := PackedVector3Array()
	var target: Vector3

	func _init(rig: Skeleton3D, side: String, sole: PackedVector3Array) -> void:
		ankle = rig.find_bone("foot_" + side)
		knee = rig.get_bone_parent(ankle)
		hip = rig.get_bone_parent(knee)
		var rest := rig.get_bone_global_rest(ankle)
		for p in sole:
			if p.x * rest.origin.x > 0:
				points.append(rest.affine_inverse() * p)

	func lowering(rig: Skeleton3D) -> float:
		var h := rig.get_bone_global_pose(hip).origin
		var k := rig.get_bone_global_pose(knee).origin
		var a := rig.get_bone_global_pose(ankle).origin
		var reach := h.distance_to(k) + k.distance_to(a)
		var offset := h - target
		return offset.y - sqrt(maxf(0.0, reach * reach - offset.x * offset.x - offset.z * offset.z))

	func solve(rig: Skeleton3D, forward: Vector3) -> void:
		var h := rig.get_bone_global_pose(hip).origin
		var k := rig.get_bone_global_pose(knee).origin
		var a := rig.get_bone_global_pose(ankle)
		var axis := h.direction_to(target)
		var upper := k - h
		var lower := a.origin - k
		var length := h.distance_to(target)
		if length < 0.001:
			return
		var along := (upper.length_squared() - lower.length_squared() + length * length) / (2.0 * length)
		# The old knee can be behind the new line of support on a descent.
		var bend := forward.slide(axis).normalized()
		var joint := h + along * axis + bend * sqrt(maxf(0.0, upper.length_squared() - along * along))
		_turn(rig, hip, upper, joint - h)
		_turn(rig, knee, rig.get_bone_global_pose(ankle).origin - joint, target - joint)
		var parent := rig.get_bone_global_pose(knee).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(ankle, (parent.inverse() * a.basis.get_rotation_quaternion()).normalized())

	func _turn(rig: Skeleton3D, bone: int, from: Vector3, to: Vector3) -> void:
		var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.get_rotation_quaternion()
		var turn := Quaternion(from.normalized(), to.normalized())
		var rotation := rig.get_bone_global_pose(bone).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(bone, (parent.inverse() * turn * rotation).normalized())
