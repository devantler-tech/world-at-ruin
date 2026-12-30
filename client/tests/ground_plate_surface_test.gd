extends Node
## #548. Check the regional preview against the geometry the renderer receives,
## independently of the slab polygons and the lookup that answers height queries.

const READBACK := "stone-readback"
const TOLERANCE := 0.002
## Seed 1409. Each row is X, Z, bare ground Y and the highest surface Y.
## The first three cross a seam. The middle point is 0.45 mm inside
## the higher top. The next three cross an open gap. The last two
## lie just outside a lip and under a cluster of loose chips.
const SAMPLES := [
	[-92.97724915, -109.26936340, -0.904968452, -0.823735590],
	[-92.98596954, -109.26360321, -0.902072424, -0.764501431],
	[-92.99393463, -109.25833893, -0.899425502, -0.761854508],
	[-0.65, 2.5, -0.015209567, 0.075981426],
	[-0.50, 2.5, -0.019906580, -0.019906580],
	[-0.35, 2.5, -0.024603594, 0.038348608],
	[85.86499786, -82.83300018, 4.134439371, 4.134439371],
	[-69.09302521, 59.74964523, -0.483838894, -0.483838894],
]

var _ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	var readback := OS.get_cmdline_user_args().has(READBACK)
	var original := ""
	if not readback:
		OS.set_environment("WAR_GROUND_PLATES", "0")
		OS.unset_environment("WAR_REGION_STONE")
		var ordinary := WorldGen.new()
		add_child(ordinary)
		if ordinary.has_node(WorldGen.GROUND_PLATES_NODE) or ordinary.has_node(WorldGen.GROUND_PLATES_BODY) \
				or ordinary.visible_foliage_placements != ordinary.foliage_placements():
			_fail("a boot with plates disabled built stone or filtered the original plants")
			return
		original = _base(ordinary) + " plain=" + _queries(ordinary.walkable_height_at)
		ordinary.free()

	OS.set_environment("WAR_GROUND_PLATES", "1")
	OS.set_environment("WAR_REGION_STONE", "1")
	var world := WorldGen.new()
	add_child(world)
	for _tick in 3:
		await get_tree().physics_frame
	var base := _base(world) + " plain=" + _queries(world.surface_height_at)
	if not readback and original != base:
		_fail("building the preview changed the original collision, ground, cave or plant positions")
		return
	var overlay := world.get_node(WorldGen.GROUND_PLATES_NODE) as MeshInstance3D
	var body := world.get_node(WorldGen.GROUND_PLATES_BODY) as StaticBody3D
	var collider := body.get_child(0) as CollisionShape3D
	var shape := collider.shape as ConcavePolygonShape3D
	var faces := shape.get_faces()
	var drawn := overlay.mesh.surface_get_arrays(0)
	var indices := drawn[Mesh.ARRAY_INDEX] as PackedInt32Array
	var vertices := drawn[Mesh.ARRAY_VERTEX] as PackedVector3Array
	if collider.disabled or not shape.backface_collision or body.get_child_count() != 1 \
			or overlay.global_transform != collider.global_transform or faces.size() != indices.size():
		_fail("the solid faces differ from the drawn tops and lips")
		return
	for i in indices.size():
		if vertices[indices[i]] != faces[i]:
			_fail("collision corner %d does not match the drawn vertex" % i)
			return
	# Compare within this run, across process boundaries. A different machine
	# can have different last bits in its generated vertex attributes.
	var record := "STONE %s render=%s collision=%s query=%s" % [base,
		_digest(drawn), _digest(faces), _queries(world.walkable_height_at)]
	print(record)
	if readback:
		get_tree().quit(0)
		return
	if not _check_rays(world, faces):
		return
	world.free()
	var output: Array = []
	var status := OS.execute(OS.get_executable_path(), ["--headless", "--path",
		ProjectSettings.globalize_path("res://"), scene_file_path, "--", READBACK], output, true)
	var log := "\n".join(output)
	if status != 0 or log.contains("ERROR:") or not log.split("\n").has(record):
		_fail("a fresh process did not reproduce both worlds: " + log)
		return
	print("TEST PASS: regional stone, open ground and two independent boot fingerprints agree")
	get_tree().quit(0)


func _check_rays(world: WorldGen, faces: PackedVector3Array) -> bool:
	var excluded: Array[RID] = []
	for item: CollisionObject3D in world.find_children("*", "CollisionObject3D", true, false):
		if item.name not in ["TerrainBody", WorldGen.GROUND_PLATES_BODY]:
			excluded.append(item.get_rid())
	_ray.exclude = excluded
	for row: Array in SAMPLES:
		var at := Vector2(row[0], row[1])
		var base := world.surface_height_at(at.x, at.y)
		var answer := world.walkable_height_at(at.x, at.y)
		var ash: bool = row[2] == row[3]
		if absf(base - row[2]) > 0.0001 or absf(answer - row[3]) > 0.0001 or (ash and answer != base):
			return _fail("at %s expected base %.6f and surface %.6f, got %.6f and %.6f" %
				[at, row[2], row[3], base, answer])
		if not _hit(Vector3(at.x, row[3], at.y), ash):
			return false
	var tested := 0
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		if (c - a).cross(b - a).y <= 0.0:
			continue  # Vertical lip.
		var point := (a + b + c) / 3.0
		if absf(world.walkable_height_at(point.x, point.z) - point.y) > TOLERANCE:
			return _fail("height query missed the rendered triangle at %s" % point)
		if not _hit(point, false):
			return false
		tested += 1
	if tested < 30000:
		return _fail("only %d regional top triangles were checked" % tested)
	print("STONE RAYS: %d regional top triangles, seam, open gap and rubble" % tested)
	return true


func _hit(point: Vector3, ash: bool) -> bool:
	# Keep the origin close for precision. A two-metre ray misses tiny
	# triangles clipped at grid corners on the default physics backend.
	_ray.from = point + Vector3.UP
	_ray.to = point + Vector3.DOWN * 300.0
	var hit := get_viewport().world_3d.direct_space_state.intersect_ray(_ray)
	var expected := "TerrainBody" if ash else WorldGen.GROUND_PLATES_BODY
	if hit.is_empty() or hit.collider.name != expected or absf(hit.position.y - point.y) > TOLERANCE:
		return _fail("expected %s at %s, ray returned %s" % [expected, point, hit])
	return true


func _queries(height: Callable) -> String:
	var heights := PackedFloat64Array()
	for x in range(-109, 110, 2):
		for z in range(-109, 110, 2):
			heights.append(height.call(x, z))
	for row: Array in SAMPLES:
		heights.append(height.call(row[0], row[1]))
	return _digest(heights)


func _base(world: WorldGen) -> String:
	var collision := []
	for collider: CollisionShape3D in world.find_children("*", "CollisionShape3D", true, false):
		if collider.get_parent().name == WorldGen.GROUND_PLATES_BODY:
			continue
		var shape := collider.shape
		collision.append([collider.global_transform, collider.disabled,
			shape.get_faces() if shape is ConcavePolygonShape3D else shape.points])
	var cave := world.get_node("StarterCave") as Node3D
	var hull := cave.get_node("RockHull") as MeshInstance3D
	return "solid=%s height=%s cave=%s plants=%s" % [_digest(collision), _digest(world.get("_heights")),
		_digest([cave.global_transform, world.cave_spawn_point(), hull.mesh.surface_get_arrays(0)]),
		_digest(world.foliage_placements())]


func _digest(value: Variant) -> String:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes(value))
	return digest.finish().hex_encode()


func _fail(reason: String) -> bool:
	print("TEST FAIL: " + reason)
	get_tree().quit(1)
	return false
