extends "res://tests/boolean_verdict.gd"
## Regenerate from the local physics scene, independently of the runtime reader.

const Bake = preload("res://tools/ruin_footprints.gd")


func _ready() -> void:
	var world := WorldGen.new()
	add_child(world)
	var expected := FileAccess.get_file_as_string(Bake.REGISTRY)
	_check(not expected.is_empty() and Bake.encode(world) == expected, true, "stale ruin footprints")
	if not _failed:
		_check_source(world, expected)
		_check_gap(world)
	world.free()
	if not _failed:
		print("TEST PASS — ruin footprints match WorldGen colliders, including wall gaps")
	get_tree().quit(1 if _failed else 0)


func _check_source(world: WorldGen, expected: String) -> void:
	var registry: Dictionary = JSON.parse_string(expected)
	_check(registry.version == 1 and registry.seed == WorldGen.WORLD_SEED, true, "layout identity")
	_check(registry.polygons.size() == 200, true, "shrine and ruins including wall sections")
	# Move only a collision child. A bake of visual meshes or body origins
	# alone would miss this, including the offset of every fallen column.
	var pillar := world.get_node("WardensShrine").get_child(0)
	var shape: CollisionShape3D
	for child in pillar.get_children():
		if child is CollisionShape3D:
			shape = child
	_check(shape != null, true, "missing pillar collider")
	if _failed:
		return
	shape.global_position.x += 1.0
	var moved: Dictionary = JSON.parse_string(Bake.encode(world))
	for point: Array in registry.polygons[0]:
		point[0] += 1000
	_check(moved == registry, true, "one displaced pillar must change exactly its own polygon")


func _check_gap(world: WorldGen) -> void:
	# Two touching courses and a third beyond a 700 mm opening.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for x: float in [0.0, 0.6, 1.9]:
		world._add_box(surface, Vector3(x, 0, 0), Vector3(x + 0.6, 2, 0.45))
	var parts := Bake._parts(surface.commit().create_trimesh_shape())
	_check(parts.size() == 2, true, "touching wall courses merge and missing courses stay open")
	if not _failed:
		var pose := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3.ZERO)
		var first := Bake._project(parts[0], pose)
		var next := Bake._project(parts[1], pose)
		_check(first == [[0, -1200], [450, -1200], [450, 0], [0, 0]], true, "rotated wall")
		_check(next == [[0, -2500], [450, -2500], [450, -1900], [0, -1900]], true, "rotated gap")
