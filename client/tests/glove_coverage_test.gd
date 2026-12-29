extends Node
## A nail can pierce a finger between the glove's vertices (#1983).
## Check both meshes' edges against the other's triangles in the standing pose.

const SHAPES := {
	"wanderer": {},
	"slim": {"body_slim": 1.2, "body_female": 1.0},
	"heavy": {"body_heavy": 1.2, "arms_heavy": 1.2, "belly": 1.0, "hips_wide": 1.0},
	"slim limit": {"body_slim": CharacterFactory.SHAPE_WEIGHT_MAX},
	"heavy limit": {"body_heavy": CharacterFactory.SHAPE_WEIGHT_MAX, "arms_heavy": CharacterFactory.SHAPE_WEIGHT_MAX},
}


func _ready() -> void:
	var oracle := load("res://tests/equipment_visibility_test.gd").new() as Node
	var failed := false
	for label: String in SHAPES:
		var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/wanderer.json")
		if label != "wanderer":
			recipe.shapes = SHAPES[label]
		if label == "slim limit":
			recipe.bone_scale.hand = 0.9
			recipe.bone_girth.lowerarm = 0.9
		elif label == "heavy limit":
			recipe.bone_scale.hand = 1.35
			recipe.bone_girth.lowerarm = 1.25
		recipe.equipment.hands = "ashen_bindings"
		var person := CharacterFactory.build(recipe)
		add_child(person)
		person.get_node("BreathingIdle").freeze_at()
		var skeleton := CharacterFactory.find_skeleton(person)
		skeleton.force_update_all_bone_transforms()
		var body := CharacterFactory.find_skinned_mesh(skeleton)
		var gloves := skeleton.get_node("Equip_ashen_bindings") as MeshInstance3D
		var drawn: PackedVector3Array = oracle.call("drawn", skeleton, body)[0]
		var skin := _faces(body.mesh, drawn)
		# Taking the gloves off must restore the missing triangles. Put
		# those indices on the same posed, inset skin as a positive control.
		recipe.equipment.erase("hands")
		var bare := CharacterFactory.build(recipe)
		var hands := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(bare))
		var control := _faces(hands.mesh, drawn)
		bare.free()
		var leather := _faces(gloves.mesh, oracle.call("drawn", skeleton, gloves)[0])
		var cuffs: Array[Plane] = [_cuff(skeleton, "_l"), _cuff(skeleton, "_r")]
		var outer := _crossings(leather, skin, cuffs)
		var inner := _crossings(skin, leather, cuffs)
		var original := _crossings(leather, control, cuffs)
		print("%s: glove edges %s, skin edges %s (L, R), glove edges with skin restored %s" % [label, outer, inner, original])
		if not gloves.visible or outer != Vector2i.ZERO or inner != Vector2i.ZERO or original.x <= 0 or original.y <= 0:
			failed = true
		person.free()
	oracle.free()
	if not failed:
		print("TEST PASS — skin stays inside both standing gloves")
	else:
		print("TEST FAIL — standing glove coverage or its control failed")
	get_tree().quit(1 if failed else 0)


## Use millimetres. At metre scale TriangleMesh misses tiny nail triangles.
func _faces(mesh: Mesh, drawn: PackedVector3Array) -> PackedVector3Array:
	var faces := PackedVector3Array()
	for index: int in mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]:
		faces.append(drawn[index] * 1000.0)
	return faces


## The open cuff meets the arm halfway to the elbow. Check the whole hand
## and 40% of the forearm along its own axis, including the back of the wrist.
func _cuff(skeleton: Skeleton3D, side: String) -> Plane:
	var wrist := skeleton.get_bone_global_pose(skeleton.find_bone("hand" + side)).origin
	var elbow := skeleton.get_bone_global_pose(skeleton.find_bone("lowerarm" + side)).origin
	return Plane(elbow.direction_to(wrist), wrist.lerp(elbow, 0.4) * 1000.0)


func _crossings(edges: PackedVector3Array, faces: PackedVector3Array, cuffs: Array[Plane]) -> Vector2i:
	var surface := TriangleMesh.new()
	if not surface.create_from_faces(faces):
		return Vector2i(-1, -1)
	var hits := Vector2i.ZERO
	for i in range(0, edges.size(), 3):
		for j in 3:
			var hit := surface.intersect_segment(edges[i + j], edges[i + (j + 1) % 3])
			if not hit.is_empty():
				var point: Vector3 = hit.position
				var side := 0 if point.x > 0 else 1
				if cuffs[side].is_point_over(point):
					hits[side] += 1
	return hits
