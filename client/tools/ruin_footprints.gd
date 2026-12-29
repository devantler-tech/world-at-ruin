extends SceneTree
## Bake the one shared XZ layout from the same collision shapes used by local physics.
## godot --headless --path client --script res://tools/ruin_footprints.gd
## Append -- /absolute/output.json to compare a fresh bake without replacing the registry.

const REGISTRY := "res://registries/ruin_footprints.json"


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	var world := WorldGen.new()
	root.add_child(world)
	var data := encode(world)
	world.free()
	var args := OS.get_cmdline_user_args()
	if data.is_empty() or args.size() > 1:
		printerr("Could not bake the ruin layout")
		quit(1)
		return
	var path := REGISTRY if args.is_empty() else args[0]
	var output := FileAccess.open(path, FileAccess.WRITE)
	if output == null or not output.store_string(data):
		printerr("Could not write ", path)
		quit(1)
		return
	output.close()
	print("Baked ", path)
	quit(0)


static func encode(world: WorldGen) -> String:
	# Shrine first, then WorldGen's seeded site and body order. Godot renames
	# duplicate Ruin nodes, so use the same structure as _foliage_keep_outs.
	var shrine := world.get_node_or_null("WardensShrine")
	var sites := [shrine]
	for child in world.get_children():
		if child != shrine and child.get_class() == "Node3D" and child.get_script() == null:
			sites.append(child)
	if shrine == null or sites.size() != WorldGen.RUIN_SITES + 1:
		return ""
	var lines := PackedStringArray()
	for site: Node in sites:
		var start := lines.size()
		for body in site.get_children():
			if body is StaticBody3D and not _append_body(body, lines):
				return ""
		if lines.size() == start:
			return ""
	return '{\n  "version": 1,\n  "seed": %d,\n  "polygons": [\n%s\n  ]\n}\n' % [WorldGen.WORLD_SEED, ",\n".join(lines)]


static func _append_body(body: StaticBody3D, lines: PackedStringArray) -> bool:
	var start := lines.size()
	for child in body.get_children():
		if not child is CollisionShape3D or child.disabled:
			continue
		var parts := _parts(child.shape)
		if parts.is_empty():
			return false
		for part in parts:
			var polygon := _project(part, child.global_transform)
			if polygon.size() < 3 or polygon.size() > 64:
				return false
			# Keep pairs together in the repository's JSON format.
			var pairs := PackedStringArray()
			for pair: Array in polygon:
				pairs.append("      [%d, %d]" % pair)
			lines.append("    [\n%s\n    ]" % ",\n".join(pairs))
	return lines.size() > start


static func _parts(shape: Shape3D) -> Array[PackedVector3Array]:
	if shape is ConvexPolygonShape3D:
		return [shape.points]
	if not shape is ConcavePolygonShape3D:
		return []
	# _broken_wall_mesh emits vertical box courses along local X, with missing
	# courses. Merge touching triangle spans *before* rotating into world space.
	# One hull around the whole wall would bridge the openings.
	var faces: PackedVector3Array = shape.get_faces()
	var spans: Array[AABB] = []
	for i in range(0, faces.size(), 3):
		spans.append(AABB(faces[i], Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2]))
	spans.sort_custom(func(a: AABB, b: AABB) -> bool: return a.position.x < b.position.x)
	var runs: Array[AABB] = []
	for span in spans:
		if runs.is_empty() or span.position.x > runs[-1].end.x + 0.0001:
			runs.append(span)
		else:
			runs[-1] = runs[-1].merge(span)
	var parts: Array[PackedVector3Array] = []
	for box in runs:
		var corners := PackedVector3Array()
		for index in 8:
			corners.append(box.get_endpoint(index))
		parts.append(corners)
	return parts


## Carry the collider's full transform, including the in-body shift of each
## fallen column. Quantize once, then take the integer hull so rounding cannot
## make a concavity. Every ring starts at the least (x,z) and turns left.
static func _project(vertices: PackedVector3Array, pose: Transform3D) -> Array:
	var unique := {}
	for vertex in vertices:
		var p := pose * vertex
		unique[Vector2i(roundi(p.x * 1000), roundi(p.z * 1000))] = true
	var points := unique.keys()
	if points.size() < 3:
		return []
	points.sort()
	var hull := _chain(points)
	points.reverse()
	hull.append_array(_chain(points))
	var polygon := []
	for p in hull:
		polygon.append([p.x, p.y])
	return polygon


## Monotone chain. Its endpoint starts the other half.
static func _chain(points: Array) -> Array[Vector2i]:
	var chain: Array[Vector2i] = []
	for p: Vector2i in points:
		while chain.size() >= 2:
			var a := chain[-1] - chain[-2]
			var b := p - chain[-1]
			if a.x * b.y > a.y * b.x:
				break
			chain.pop_back()
		chain.append(p)
	chain.pop_back()
	return chain
