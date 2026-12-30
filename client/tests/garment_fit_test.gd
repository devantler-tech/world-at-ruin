extends "res://tests/boolean_verdict.gd"
## #1985. Probe both rendered cloth index lists against the skinned body.
## The source pose alone misses the moving shoulder and a full-muscle calf.
const ORACLE := preload("res://tests/equipment_visibility_test.gd")
var _oracle := ORACLE.new()


func _ready() -> void:
	for look: String in ["brute", "wanderer", "broad", "slim", "heavy"]:
		var preset := look if look in ["brute", "wanderer"] else "wanderer"
		var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/" + preset + ".json")
		if look == "broad":
			recipe.shapes = {"shoulders_broad": 1.2, "arms_muscle": 1.2,
				"torso_muscle": 1.2, "legs_muscle": 1.2}
		elif look != preset:
			recipe.shapes = {"body_" + look: 1.2, "legs_muscle": 1.2}
			recipe.bone_girth.calf = 0.9 if look == "slim" else 1.25
		var person := CharacterFactory.build(recipe)
		add_child(person)
		var walk := WalkLocomotion.new()
		walk.bind(person)
		var rig := CharacterFactory.find_skeleton(person)
		var body := CharacterFactory.find_skinned_mesh(rig)
		for pose in ["stand", "sprint"]:
			if pose == "sprint":
				walk.apply_phase(PI * 0.5, true)
			rig.force_update_all_bone_transforms()
			var skin := _oracle.drawn(rig, body)
			var rest: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for id in ["pants_wool", "shirt_ragged"]:
				if look == "brute" and id == "shirt_ragged":
					continue
				var piece := rig.get_node("Equip_" + id) as MeshInstance3D
				var worn: PackedVector3Array = _oracle.drawn(rig, piece)[0]
				var probes := _samples(rest, id == "shirt_ragged")
				_check(probes.size() > 5, true, "lost the skin sample area")
				_coverage(look + " " + pose + " " + id, skin, probes, worn, piece.mesh)
		walk.free()
		person.free()
	_oracle.free()
	if not _failed:
		print("TEST PASS — shirt and trousers clear the back and calves at both distances")
		get_tree().quit(0)


## Use kit coordinates to follow the same skin into each pose. Exclude the
## open collar and cuffs. Cast outwards along the posed skin normals.
func _samples(rest: PackedVector3Array, shirt: bool) -> PackedInt32Array:
	var samples := PackedInt32Array()
	for i in rest.size():
		var p := rest[i]
		if shirt:
			if p.y > 1.24 and p.y < 1.36 and absf(p.x) > 0.09 and p.z < -0.035:
				samples.append(i)
		elif p.y > 0.31 and p.y < 0.39 and p.z < -0.024:
			samples.append(i)
	return samples


func _coverage(label: String, skin: Array, samples: PackedInt32Array,
		worn: PackedVector3Array, mesh: Mesh) -> void:
	var index: PackedInt32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var near := _misses(skin, samples, worn, index)
	_check(near == 0, true, "%s — %d uncovered near" % [label, near])
	# Inspect the actual index stream submitted to the renderer. Calling
	# the simplifier here would miss an old LOD left on the worn mesh.
	var data := RenderingServer.mesh_get_surface(mesh.get_rid(), 0)
	var lods: Array = data.get("lods", [])
	_check(data.vertex_count < 65536 and not lods.is_empty(), true, label + " reduction")
	for lod in lods:
		var encoded: PackedByteArray = lod.index_data
		var reduced := PackedInt32Array()
		for offset in range(0, encoded.size(), 2):
			reduced.append(encoded.decode_u16(offset))
		_check(reduced.size() < index.size(), true, label + " retains a cheaper distance view")
		var far := _misses(skin, samples, worn, reduced)
		print("%s %d probes, misses near %d far %d" % [label, samples.size(), near, far])
		_check(far == 0, true, "%s — %d uncovered far" % [label, far])


func _misses(skin: Array, samples: PackedInt32Array, cloth: PackedVector3Array,
		index: PackedInt32Array) -> int:
	var misses := 0
	for i in samples:
		var origin: Vector3 = skin[0][i] + skin[1][i] * 0.0001
		var clear := false
		for t in range(0, index.size(), 3):
			var a := cloth[index[t]]
			if a.distance_squared_to(origin) > 0.01:
				continue
			var hit = Geometry3D.ray_intersects_triangle(origin, skin[1][i],
				a, cloth[index[t + 1]], cloth[index[t + 2]])
			if hit != null and origin.distance_to(hit) < 0.045:
				clear = true
				break
		if not clear:
			misses += 1
	return misses
