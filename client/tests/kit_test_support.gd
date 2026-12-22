class_name KitTestSupport
extends RefCounted
## Test-only kit inspection and CPU morph oracle. This reads imported mesh
## arrays independently of production assembly, so deterministic composition
## checks cannot agree with a bug by sharing the assembler under test.


static func check_contract(
	scene_path: String, report_path: String, shape_label: String,
	weights_a: Dictionary, weights_b: Dictionary, shipped_shapes_path: String = "",
) -> Dictionary:
	var fixture := _load_contract(scene_path, report_path)
	var problem: String = fixture["problem"]
	if not problem.is_empty():
		return fixture
	var kit: Node = fixture["kit"]
	var mesh: Mesh = fixture["mesh"]
	var report: Dictionary = fixture["report"]
	var contracted: PackedStringArray = report["shapes"].split(",")
	problem = shape_contract_problem(mesh, contracted, shape_label)
	if problem.is_empty() and not shipped_shapes_path.is_empty():
		for shipped_shape in LedgerTestSupport.names(shipped_shapes_path):
			if not contracted.has(shipped_shape):
				problem = "SHIPPED SHAPE '%s' VANISHED from the kit (no-resets law)" % shipped_shape
				break
	if not problem.is_empty():
		kit.free()
		return {"problem": problem}

	var mix := mix_contract(mesh, weights_a, weights_b)
	kit.free()
	return {
		"problem": mix["problem"], "fingerprint": mix["fingerprint"],
		"report": report, "shape_count": contracted.size(),
	}


static func report_result(tree: SceneTree, result: Dictionary, success_pattern: String) -> void:
	var problem: String = result["problem"]
	if not problem.is_empty():
		push_error(problem)
		print("TEST FAIL — %s" % problem)
		tree.quit(1)
		return
	var report: Dictionary = result["report"]
	print(success_pattern % [
		report["kit_version"], report["bones"], result["shape_count"], result["fingerprint"],
	])
	tree.quit(0)


static func _load_contract(scene_path: String, report_path: String) -> Dictionary:
	var report := read_report(report_path)
	if report.is_empty():
		return {"problem": "cannot read %s" % report_path}
	var packed: PackedScene = load(scene_path)
	if packed == null:
		return {"problem": "kit GLB missing or unimported: %s" % scene_path}
	var kit := packed.instantiate()
	var skeleton := find_skeleton(kit)
	var problem := ""
	if skeleton == null:
		problem = "no Skeleton3D in the kit"
	elif skeleton.get_bone_count() != int(report["bones"]):
		problem = "bone count %d != contracted %s" % [skeleton.get_bone_count(), report["bones"]]
	if not problem.is_empty():
		kit.free()
		return {"problem": problem}
	var mesh_instance := find_skinned_mesh(skeleton)
	if mesh_instance == null:
		kit.free()
		return {"problem": "no skinned MeshInstance3D under the kit skeleton"}
	return {"problem": "", "kit": kit, "mesh": mesh_instance.mesh, "report": report}


static func read_report(report_path: String) -> Dictionary:
	var f := FileAccess.open(report_path, FileAccess.READ)
	if f == null:
		return {}
	var out := {}
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.contains("="):
			out[line.get_slice("=", 0)] = line.get_slice("=", 1)
	return out


## Compare imported shape count and order with the caller's historical contract.
## Vocabulary is diagnostic only; creature and humanoid suites retain their labels.
static func shape_contract_problem(mesh: Mesh, names: PackedStringArray, label: String) -> String:
	if mesh.get_blend_shape_count() != names.size():
		return "%s count %d != contracted %d" % [label, mesh.get_blend_shape_count(), names.size()]
	for index in names.size():
		var actual := String(mesh.get_blend_shape_name(index))
		if actual != names[index]:
			return "%s %d is '%s', contract says '%s' — shipped shape names may never change" % [label, index, actual, names[index]]
	return ""


static func find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := find_skeleton(child)
		if found != null:
			return found
	return null


static func find_skinned_mesh(skel: Skeleton3D) -> MeshInstance3D:
	for child in skel.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).skin != null:
			return child
	return null


static func base_vertices(mesh: Mesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


## base + sum(weight * delta). Normalized targets store absolute positions;
## relative targets store offsets. Hash the mixed raw vertex bytes unchanged.
static func mix_fingerprint(mesh: Mesh, weights: Dictionary) -> String:
	var base := base_vertices(mesh)
	var mixed := PackedVector3Array(base)
	var blends := mesh.surface_get_blend_shape_arrays(0)
	var normalized: bool = mesh is ArrayMesh \
		and (mesh as ArrayMesh).blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for shape_name: String in weights:
		var idx := -1
		for i in mesh.get_blend_shape_count():
			if String(mesh.get_blend_shape_name(i)) == shape_name:
				idx = i
				break
		if idx < 0:
			return "missing-shape:%s" % shape_name
		var targets: PackedVector3Array = blends[idx][Mesh.ARRAY_VERTEX]
		var w: float = weights[shape_name]
		for v in mixed.size():
			var delta := targets[v] - base[v] if normalized else targets[v]
			mixed[v] += delta * w
	return hash_bytes(mixed.to_byte_array())


static func hash_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()

## Compare repeated, different and empty weight sets through the independent oracle.
static func mix_contract(mesh: Mesh, weights_a: Dictionary, weights_b: Dictionary) -> Dictionary:
	var first := mix_fingerprint(mesh, weights_a)
	var second := mix_fingerprint(mesh, weights_a)
	var different := mix_fingerprint(mesh, weights_b)
	var zero := mix_fingerprint(mesh, {})
	var base := hash_bytes(base_vertices(mesh).to_byte_array())
	return {"problem": mix_problem(first, second, different, zero, base), "fingerprint": first}


## Keep each failed comparison's diagnostic independent of the generator.
static func mix_problem(first: String, second: String, different: String, zero: String, base: String) -> String:
	if first != second:
		return "same weights produced different mixes:\n  %s\n  %s" % [first, second]
	if first == different:
		return "different weights produced identical mixes: %s" % first
	if zero != base:
		return "zero-weight mix differs from base geometry"
	return ""
