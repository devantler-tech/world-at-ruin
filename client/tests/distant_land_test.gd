extends Node
## The land beyond the edge (#1991) is only a picture. It must join the playable
## ground without a gap and without a jump in the light, face upward, reach far into
## the haze, and give nobody anything to stand on.
##
## Run: godot --headless --path client res://tests/distant_land_test.tscn

const JOIN_TOLERANCE := 0.001
## From here on the haze has taken nearly all of the ground's own colour, metres past the edge.
const REACH := 300.0
## The land has to reach that far in each of these directions, the four corners included.
const DIRECTIONS := 16


func _ready() -> void:
	var world := WorldGen.new()
	add_child(world)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var problem := _problem(world)
	if problem.is_empty():
		print("TEST PASS — the distant land joins the ground and carries nobody")
	else:
		push_error(problem)
		print("TEST FAIL — %s" % problem)
	get_tree().quit(0 if problem.is_empty() else 1)


func _problem(world: WorldGen) -> String:
	var land := world.get_node_or_null(NodePath(WorldGen.DISTANT_LAND_NODE)) as MeshInstance3D
	if land == null:
		return "the world has no distant land"
	var space := world.get_world_3d().direct_space_state
	for at: Vector2 in [
		Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(-1, 1),
		Vector2(-1, 0), Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1),
	]:
		for metres: float in [0.5, 20.0, 200.0]:
			var over := at * (WorldGen.SIZE / 2.0 + metres)
			var down := PhysicsRayQueryParameters3D.create(Vector3(over.x, 200, over.y), Vector3(over.x, -200, over.y))
			if not space.intersect_ray(down).is_empty():
				return "there is something to stand on beyond the edge at %s" % over
	if world.surface_height_at(WorldGen.SIZE / 2.0 + 1.0, 0.0) != WorldGen.NO_GROUND:
		return "the world says there is ground beyond its edge"
	var half := WorldGen.SIZE / 2.0
	var arrays := land.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var ground_light := _ground_light(world)
	var joined := {}
	var farthest := PackedFloat32Array()
	farthest.resize(DIRECTIONS)
	for i in points.size():
		var p := points[i]
		var out := maxf(absf(p.x), absf(p.z))
		var towards := posmod(roundi(atan2(p.z, p.x) * DIRECTIONS / TAU), DIRECTIONS)
		farthest[towards] = maxf(farthest[towards], out)
		if out < half - JOIN_TOLERANCE:
			return "the distant land reaches into the playable ground at %s" % p
		if normals[i].y <= 0.0:
			return "the distant land faces down at %s" % p
		if out <= half + JOIN_TOLERANCE:
			if absf(p.y - world.surface_height_at(clampf(p.x, -half, half), clampf(p.z, -half, half))) > JOIN_TOLERANCE:
				return "there is a gap at the edge at %s" % p
			if normals[i].distance_to(ground_light[Vector2(p.x, p.z).snappedf(JOIN_TOLERANCE)]) > JOIN_TOLERANCE:
				return "the light jumps at the edge at %s" % p
			joined[Vector2i(roundi(p.x * 1000.0), roundi(p.z * 1000.0))] = true
	if joined.size() != WorldGen.QUADS * 4:
		return "the edge has %d joined points instead of %d" % [joined.size(), WorldGen.QUADS * 4]
	for towards in DIRECTIONS:
		if farthest[towards] < half + REACH:
			return "the distant land ends %.0f m past the edge at %.1f degrees" % [farthest[towards] - half, 360.0 * towards / DIRECTIONS]
	return ""


func _ground_light(world: WorldGen) -> Dictionary[Vector2, Vector3]:
	var ground := (world.get_node("Terrain") as MeshInstance3D).mesh.surface_get_arrays(0)
	var points: PackedVector3Array = ground[Mesh.ARRAY_VERTEX]
	var light: Dictionary[Vector2, Vector3] = {}
	for i in points.size():
		light[Vector2(points[i].x, points[i].z).snappedf(JOIN_TOLERANCE)] = (ground[Mesh.ARRAY_NORMAL] as PackedVector3Array)[i]
	return light
