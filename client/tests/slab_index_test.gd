extends Node
## The generator must deliver the collision stream alongside one compact
## surface. A lip shares positions with a top, never the light direction.


func _ready() -> void:
	var ground := func(_x: float, _z: float) -> float: return 0.0
	var up := func(_x: float, _z: float) -> Vector3: return Vector3.UP
	var tint := func(_x: float, _z: float) -> Color: return Color.WHITE
	var built := ExposedSlabGeometry.new().build(
		ExposedSlabField.new(), 1409, 12.0, 7, ground, up, tint, Callable())
	var mesh := built[&"mesh"] as ArrayMesh
	if mesh == null or mesh.get_surface_count() != 1 or not built.has(&"faces"):
		_fail("expected one indexed surface and its collision corners from the same build")
		return
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces: PackedVector3Array = built[&"faces"]
	if indices.size() <= vertices.size() or faces.size() != indices.size():
		_fail("missing corner or no shared vertices")
		return
	var first: Dictionary[Vector3, Vector3] = {}
	var crease := false
	for i in indices.size():
		var vertex := indices[i]
		if vertices[vertex] != faces[i]:
			_fail("collision does not use draw corner %d" % i)
			return
		if first.has(faces[i]) and first[faces[i]] != normals[vertex]:
			crease = true
		first[faces[i]] = normals[vertex]
	if not crease:
		_fail("all lips lost their separate normals")
		return
	print("TEST PASS: %d indexed slab corners and their collision agree" % indices.size())
	get_tree().quit(0)


func _fail(reason: String) -> void:
	print("TEST FAIL: " + reason)
	get_tree().quit(1)
