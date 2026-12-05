extends Node
## The trusted runner uses this test from main with the proposed cave generator.
## Check the live preview controls until the approved ordinary launch replaces them.
##
## Run: godot --headless --path client res://tests/cave_foot_talus_world_test.tscn

const FLAG_ENV := "WAR_CAVE_FOOT_TALUS"
const CAVE_SCRIPT := preload("res://scripts/cave_system_gen.gd")
const SEED := 42
const MAX_PLACEMENTS := 72


func _ready() -> void:
	var flat_ground := CaveTestSupport.flat_ground
	var material := CaveTestSupport.flat_material
	var cave_script: Script = CAVE_SCRIPT
	var constants := cave_script.get_script_constant_map()
	var has_preview := constants.has("CAVE_FOOT_TALUS_ENV")

	OS.unset_environment(FLAG_ENV)
	var baseline := CaveSystemGen.build_geometry(SEED)
	var rock_fingerprint := CaveSystemGen.fingerprint(baseline[&"mesh"])
	if has_preview:
		if constants["CAVE_FOOT_TALUS_ENV"] != FLAG_ENV:
			_fail("the cave preview setting differs from its published name")
			return
		var off := _build_cave(flat_ground, material)
		if off.get_node_or_null("CaveFootTalus") != null or _rock_fingerprint(off) != rock_fingerprint:
			_fail("the default-off preview changed the ordinary cave")
			return
		OS.set_environment(FLAG_ENV, "true")
		var malformed := _build_cave(flat_ground, material)
		if malformed.get_node_or_null("CaveFootTalus") != null:
			_fail("a malformed preview setting enabled the treatment")
			return
		OS.set_environment(FLAG_ENV, "1")

	var cave := _build_cave(flat_ground, material)
	var batches := _named_batches(cave)
	if batches.size() != 1:
		_fail("the cave rendered %d CaveFootTalus batches, expected exactly one" %
			batches.size())
		return
	var batch := batches[0]
	if batch.multimesh == null or batch.multimesh.mesh == null:
		_fail("the on-state batch has no MultiMesh geometry")
		return
	if batch.multimesh.instance_count <= 0 \
			or batch.multimesh.instance_count > MAX_PLACEMENTS:
		_fail("the on-state batch has %d instances, outside 1..%d" %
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
		_fail("enabling cosmetic talus changed the cave rock/collision geometry")
		return

	var instance_count: int = batch.multimesh.instance_count
	var batch_id := batch.get_instance_id()
	OS.unset_environment(FLAG_ENV)
	if not has_preview:
		OS.set_environment(FLAG_ENV, "0")
	cave.rebuild(flat_ground, material)
	batches = _named_batches(cave)
	if has_preview:
		if cave.get_node_or_null("CaveFootTalus") != null:
			_fail("rebuilding with the preview off retained the talus batch")
			return
	else:
		if batches.size() != 1 or batches[0].get_instance_id() == batch_id:
			_fail("a stale setting prevented the rebuild from replacing the talus batch")
			return
		if batches[0].multimesh == null or batches[0].multimesh.instance_count != instance_count:
			_fail("rebuilding with a stale setting changed the talus count")
			return
	if _rock_fingerprint(cave) != rock_fingerprint:
		_fail("rebuilding changed the cave rock/collision geometry")
		return

	OS.unset_environment(FLAG_ENV)
	var path := "opt-in preview" if has_preview else "ordinary launch"
	print("TEST PASS: cave-foot talus world — %s, %d stones in one cosmetic batch; cave geometry stable" %
		[path, instance_count])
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
	OS.unset_environment(FLAG_ENV)
	push_error(message)
	print("TEST FAIL: cave-foot talus world — %s" % message)
	get_tree().quit(1)
