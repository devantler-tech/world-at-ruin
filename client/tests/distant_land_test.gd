extends Node
## The land beyond the edge (#1991) is only a picture. It must join the playable
## ground without a gap, face upward, reach far enough for the haze to hide its end,
## and give nobody anything to stand on.
##
## Run: godot --headless --path client res://tests/distant_land_test.tscn

const JOIN_TOLERANCE := 0.001
## From here on the haze hides the ground, metres past the edge.
const REACH := 300.0


func _ready() -> void:
	var world := WorldGen.new()
	add_child(world)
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
	if land.get_child_count() > 0:
		return "the distant land has something attached to it, such as a collision body"
	if world.surface_height_at(WorldGen.SIZE / 2.0 + 1.0, 0.0) != WorldGen.NO_GROUND:
		return "the world says there is ground beyond its edge"
	var half := WorldGen.SIZE / 2.0
	var arrays := land.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var joined := {}
	var farthest := 0.0
	for i in points.size():
		var p := points[i]
		var out := maxf(absf(p.x), absf(p.z))
		farthest = maxf(farthest, out)
		if out < half - JOIN_TOLERANCE:
			return "the distant land reaches into the playable ground at %s" % p
		if normals[i].y <= 0.0:
			return "the distant land faces down at %s" % p
		if out <= half + JOIN_TOLERANCE:
			if absf(p.y - world.surface_height_at(clampf(p.x, -half, half), clampf(p.z, -half, half))) > JOIN_TOLERANCE:
				return "there is a gap at the edge at %s" % p
			joined[Vector2i(roundi(p.x * 1000.0), roundi(p.z * 1000.0))] = true
	if joined.size() != WorldGen.QUADS * 4:
		return "the edge has %d joined points instead of %d" % [joined.size(), WorldGen.QUADS * 4]
	if farthest < half + REACH:
		return "the distant land ends %.0f m past the edge" % (farthest - half)
	return ""
