extends Node
## The ordinary cave build renders talus as one cosmetic MultiMesh batch.
##
## Run: godot --headless --path client res://tests/cave_foot_talus_world_test.tscn

const SEED := 42
const MAX_PLACEMENTS := 72


func _ready() -> void:
	var flat_ground := CaveTestSupport.flat_ground
	var material := CaveTestSupport.flat_material

	var cave := _build_cave(flat_ground, material)
	var baseline := CaveSystemGen.build_geometry(SEED)
	var rock_fingerprint := CaveSystemGen.fingerprint(baseline[&"mesh"])
	var batches := _named_batches(cave)
	if batches.size() != 1:
		_fail("an ordinary build rendered %d CaveFootTalus batches, expected exactly one" %
			batches.size())
		return
	var batch := batches[0]
	if batch.multimesh == null or batch.multimesh.mesh == null:
		_fail("the batch has no MultiMesh geometry")
		return
	if batch.multimesh.instance_count <= 0 \
			or batch.multimesh.instance_count > MAX_PLACEMENTS:
		_fail("the batch has %d instances, outside 1..%d" %
			[batch.multimesh.instance_count, MAX_PLACEMENTS])
		return
	if _mesh_fingerprint(batch.multimesh.mesh) \
			!= _mesh_fingerprint(FoliageArt.mesh_for(FoliageGen.Kind.RUBBLE)):
		_fail("the batch does not reuse the generated rubble mesh")
		return
	var mat := batch.material_override as ShaderMaterial
	if mat == null or mat.shader != FoliageArt.DEBRIS_SHADER \
			or mat.get_shader_parameter("albedo_tex") == null:
		_fail("the batch does not reuse the textured opaque rubble material")
		return
	for child in batch.get_children():
		if child is CollisionObject3D or child is CollisionShape3D:
			_fail("the cosmetic talus batch gained collision")
			return
	if _rock_fingerprint(cave) != rock_fingerprint:
		_fail("cosmetic talus changed the cave rock/collision geometry")
		return

	var instance_count: int = batch.multimesh.instance_count
	var batch_id := batch.get_instance_id()
	cave.rebuild(flat_ground, material)
	batches = _named_batches(cave)
	if batches.size() != 1 or batches[0].get_instance_id() == batch_id:
		_fail("rebuild did not replace the talus with one batch")
		return
	if batches[0].multimesh == null or batches[0].multimesh.instance_count != instance_count:
		_fail("rebuild changed the talus count")
		return
	if _rock_fingerprint(cave) != rock_fingerprint:
		_fail("rebuild changed the cave rock/collision geometry")
		return

	print("TEST PASS: cave-foot talus world — %d stones in one cosmetic batch; rebuild preserves cave geometry" %
		instance_count)
	get_tree().quit(0)


func _build_cave(ground: Callable, material: Callable) -> CaveSystemGen:
	var cave := CaveSystemGen.new()
	cave.seed_value = SEED
	add_child(cave)
	cave.rebuild(ground, material)
	return cave


func _named_batches(cave: CaveSystemGen) -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	for child in cave.get_children():
		if child is MultiMeshInstance3D and child.name == &"CaveFootTalus":
			out.append(child as MultiMeshInstance3D)
	return out


func _rock_fingerprint(cave: CaveSystemGen) -> String:
	var rock := cave.get_node_or_null("RockHull") as MeshInstance3D
	if rock == null or not rock.mesh is ArrayMesh:
		return "missing"
	return CaveSystemGen.fingerprint(rock.mesh as ArrayMesh)


func _mesh_fingerprint(mesh: Mesh) -> String:
	var acc := PackedInt32Array()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for vertex: Vector3 in verts:
			acc.append(roundi(vertex.x * 1000.0))
			acc.append(roundi(vertex.y * 1000.0))
			acc.append(roundi(vertex.z * 1000.0))
	return "%x" % hash(acc)


func _fail(message: String) -> void:
	push_error(message)
	print("TEST FAIL: cave-foot talus world — %s" % message)
	get_tree().quit(1)
