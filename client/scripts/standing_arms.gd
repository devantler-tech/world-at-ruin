class_name StandingArms
extends RefCounted
## Apply once per body. The kit's straight fingers point along local Y and
## their positive X rotation closes them toward the palm on both hands.
## Leave the thumb clear of the index. Don't disturb the saved rests.

# Shape keys move the skin but not the rig. On the Elder the knuckles end up
# about 6 cm away from the original joint centres. A curl around those old
# centres pulls the fingertips apart. Carry the pivot with the dressed skin.
static var _deltas := {}

# Shapes widen the hips and thicken the hands, but the shoulder joints stay.
# So one angle for everybody puts the hands of a broad-hipped person inside the
# trousers. Millimetres between hand and clothes, measured over a whole idle in
# shirt and trousers: on the plain body, and what each shape adds at full weight.
const PLAIN_GAP_MM := -49.0
const GAP_MM := {
	"torso_vshape": 20.0, "torso_broad": 37.0, "shoulders_broad": 19.0, "belly": 6.0,
	"hips_wide": -31.0, "legs_muscle": -11.0, "legs_heavy": -6.0, "body_female": 29.0,
	"body_male": -42.0, "body_aged": 68.0, "body_heavy": -8.0, "body_slim": 15.0,
	"phenotype_african": 29.0, "phenotype_asian": -36.0, "phenotype_caucasian": 6.0,
}
const WANTED_GAP_MM := 12.0
# One degree further out moves the hand this much.
const MM_PER_DEGREE := 8.6
const MOST_ROOM_DEG := 20.0


## How many degrees the arms of this body have to lean out to clear its clothes.
static func room(form: Dictionary) -> float:
	var gap := PLAIN_GAP_MM
	for shape: String in GAP_MM:
		gap += GAP_MM[shape] * float(form.get(shape, 0.0))
	return clampf((WANTED_GAP_MM - gap) / MM_PER_DEGREE, 0.0, MOST_ROOM_DEG)


static func fit(skeleton: Skeleton3D, mesh: MeshInstance3D, form: Dictionary) -> void:
	if _deltas.is_empty():
		_measure_mesh(mesh)
	var pivots := {}
	for name: String in _deltas:
		var centre := Vector3.ZERO
		for shape: String in _deltas[name]:
			centre += _deltas[name][shape] * float(form.get(shape, 0.0))
		pivots[name] = centre
	skeleton.set_meta("finger_pivots", pivots)
	skeleton.set_meta("arm_room", room(form))


static func apply(skeleton: Skeleton3D) -> void:
	var pivots: Dictionary = skeleton.get_meta("finger_pivots", {})
	for side: String in ["_l", "_r"]:
		var close := 0.0
		for digit: String in ["index", "middle", "ring", "pinky"]:
			close += 3.0
			for joint in 3:
				var name := "%s_0%d%s" % [digit, joint + 1, side]
				var bone := skeleton.find_bone(name)
				if bone >= 0:
					var rest := skeleton.get_bone_rest(bone)
					var angle := float([27, 38, 17][joint]) + close
					var turn := Quaternion(Vector3.RIGHT, deg_to_rad(angle))
					var pivot: Vector3 = pivots.get(name, Vector3.ZERO)
					skeleton.set_bone_pose_position(bone, rest * pivot - rest.basis * (turn * pivot))
					skeleton.set_bone_pose_rotation(bone, rest.basis.get_rotation_quaternion() * turn)


# Sample one strongly weighted vertex per phalanx. All kit bodies share
# the same binds and blend-shape order. Cache sparse joint-local offsets.
static func _measure_mesh(instance: MeshInstance3D) -> void:
	var skin := instance.skin
	var mesh := instance.mesh as ArrayMesh
	var arrays := mesh.surface_get_arrays(0)
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var base: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var sample := PackedInt32Array()
	sample.resize(skin.get_bind_count())
	sample.fill(-1)
	for i in joints.size():
		var at := sample[joints[i]]
		if at == -1 or weights[i] > weights[at]:
			sample[joints[i]] = i
	var shapes := mesh.surface_get_blend_shape_arrays(0)
	var per_vertex := joints.size() / base.size()
	for bind in sample.size():
		var name := String(skin.get_bind_name(bind))
		if sample[bind] < 0 or name.get_slice("_", 0) not in ["index", "middle", "ring", "pinky"]:
			continue
		var point := sample[bind] / per_vertex
		var offsets := {}
		for key in shapes.size():
			var delta: Vector3 = shapes[key][Mesh.ARRAY_VERTEX][point]
			if mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
				delta -= base[point]
			if not delta.is_zero_approx():
				offsets[String(mesh.get_blend_shape_name(key))] = skin.get_bind_pose(bind).basis * delta
		_deltas[name] = offsets
