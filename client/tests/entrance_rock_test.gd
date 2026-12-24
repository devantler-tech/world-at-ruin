extends Node
## The cave mouth's rocks (#1969): shaped stone that never outgrows the box it
## replaced, so the way out of the cave keeps its width.
##
## Run: godot --headless --path client res://tests/entrance_rock_test.tscn

const SIZES: Array[Vector3] = [
	Vector3(2.0, 4.6, 1.6), Vector3(1.3, 1.8, 1.1), Vector3(2.2, 3.2, 1.9),
]
const SEEDS := 24
const EPS := 0.0001
## A box fills all of its own volume. Worn stone fills clearly less, but a rock
## worn below this no longer hides the seam it stands in front of.
const MIN_FILL := 0.35
const MAX_FILL := 0.88


func _ready() -> void:
	for size in SIZES:
		for rock_seed in SEEDS:
			var problem := _check(size, rock_seed)
			if problem != "":
				print("TEST FAIL: entrance rock — size %s seed %d: %s" % [size, rock_seed, problem])
				get_tree().quit(1)
				return
	print("TEST PASS: entrance rock")
	get_tree().quit(0)


func _check(size: Vector3, rock_seed: int) -> String:
	seed(1)
	var first := EntranceRock.build(size, rock_seed).surface_get_arrays(0)
	seed(2)
	var again := EntranceRock.build(size, rock_seed).surface_get_arrays(0)
	var verts := first[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var indices := first[Mesh.ARRAY_INDEX] as PackedInt32Array
	if verts != again[Mesh.ARRAY_VERTEX]:
		return "the same seed built a different rock"
	if verts == EntranceRock.build(size, rock_seed + 1).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		return "another seed built the same rock"
	for vert in verts:
		var over := vert.abs() - size * 0.5
		if maxf(over.x, maxf(over.y, over.z)) > EPS:
			return "a point at %s leaves the box" % vert
	# Signed volume: positive only when the faces point outward, whole when closed.
	var volume := 0.0
	for i in range(0, indices.size(), 3):
		volume += verts[indices[i]].dot(verts[indices[i + 2]].cross(verts[indices[i + 1]])) / 6.0
	var fill := volume / (size.x * size.y * size.z)
	if fill < MIN_FILL or fill > MAX_FILL:
		return "it fills %.2f of its box, outside %.2f to %.2f" % [fill, MIN_FILL, MAX_FILL]
	return ""
