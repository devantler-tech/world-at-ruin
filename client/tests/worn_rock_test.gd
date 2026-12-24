extends Node
## Worn stone (#1969): it never outgrows the box it replaced, so the way out of
## the cave keeps its width, and a standing stone keeps a full foot to stand on.
##
## Run: godot --headless --path client res://tests/worn_rock_test.tscn

const SIZES: Array[Vector3] = [
	Vector3(2.0, 4.6, 1.6), Vector3(1.3, 1.8, 1.1), Vector3(2.2, 3.2, 1.9), Vector3(0.9, 3.0, 0.5),
]
const SEEDS := 8
const EPS := 0.0001
## A box fills all of its own volume. Worn stone fills clearly less, but a rock
## worn below this no longer hides the seam it stands in front of.
const MIN_FILL := 0.35
const MAX_FILL := 0.88


func _ready() -> void:
	for size in SIZES:
		for rock_seed in SEEDS:
			for standing: bool in [false, true]:
				var problem := _check(size, rock_seed, standing)
				if problem != "":
					_fail("size %s seed %d standing %s: %s" % [size, rock_seed, standing, problem])
					return
	var shrine_problem := _check_shrine()
	if shrine_problem != "":
		_fail(shrine_problem)
		return
	print("TEST PASS: worn rock")
	get_tree().quit(0)


func _fail(problem: String) -> void:
	print("TEST FAIL: worn rock — %s" % problem)
	get_tree().quit(1)


func _build(size: Vector3, rock_seed: int, standing: bool) -> Array:
	return WornRock.build(size, rock_seed, Vector3.ZERO, 1.0, standing).surface_get_arrays(0)


func _check(size: Vector3, rock_seed: int, standing: bool) -> String:
	seed(1)
	var first := _build(size, rock_seed, standing)
	seed(2)
	var again := _build(size, rock_seed, standing)
	var verts := first[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var indices := first[Mesh.ARRAY_INDEX] as PackedInt32Array
	if verts != again[Mesh.ARRAY_VERTEX]:
		return "the same seed built a different rock"
	if verts == _build(size, rock_seed + 1, standing)[Mesh.ARRAY_VERTEX]:
		return "another seed built the same rock"
	for vert in verts:
		var over := vert.abs() - size * 0.5
		if maxf(over.x, maxf(over.y, over.z)) > EPS:
			return "a point at %s leaves the box" % vert
	if not _is_closed(indices):
		return "a triangle is missing or turned the wrong way"
	var fill := _volume(verts, indices) / (size.x * size.y * size.z)
	if fill < MIN_FILL or fill > MAX_FILL:
		return "it fills %.2f of its box, outside %.2f to %.2f" % [fill, MIN_FILL, MAX_FILL]
	if standing:
		for corner: Vector3 in [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(-1, -1, 1), Vector3(1, -1, 1)]:
			if not _has_point(verts, corner * size * 0.5):
				return "its foot lost the corner %s" % corner
	return ""


## Every edge is walked once in each direction, so no triangle is missing and none
## is turned against its neighbours. With a positive volume, they all face out.
func _is_closed(indices: PackedInt32Array) -> bool:
	var edges := {}
	for i in range(0, indices.size(), 3):
		for step in 3:
			var edge := Vector2i(indices[i + step], indices[i + (step + 1) % 3])
			if edges.has(edge):
				return false
			edges[edge] = true
	for edge: Vector2i in edges:
		if not edges.has(Vector2i(edge.y, edge.x)):
			return false
	return true


## Signed volume: positive when a closed shape faces outward.
func _volume(verts: PackedVector3Array, indices: PackedInt32Array) -> float:
	var volume := 0.0
	for i in range(0, indices.size(), 3):
		volume += verts[indices[i]].dot(verts[indices[i + 2]].cross(verts[indices[i + 1]])) / 6.0
	return volume


func _has_point(verts: PackedVector3Array, at: Vector3) -> bool:
	for vert in verts:
		if vert.distance_to(at) < EPS:
			return true
	return false


## The hearth takes no more room than the plinth it replaced, both shapes face
## outward, and the fire is the same on every start.
func _check_shrine() -> String:
	var hearth := ShrineArt.hearth().surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	for vert in hearth:
		if Vector2(vert.x, vert.z).length() > 0.9 + EPS or absf(vert.y) > 0.5 + EPS:
			return "the hearth reaches %s, outside its plinth" % vert
	if _volume(hearth, PackedInt32Array(range(hearth.size()))) <= 0.0:
		return "the hearth faces inward"
	var fire := ShrineArt.fire(42).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	if fire != ShrineArt.fire(42).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		return "the same seed lit a different fire"
	if _volume(fire, PackedInt32Array(range(fire.size()))) <= 0.0:
		return "the fire faces inward"
	return ""
