class_name ShrineArt
extends RefCounted
## The generated shapes of the Wardens' shrine: a stepped stone hearth and the
## fire that burns in it. The standing stones around them are [EntranceRock]s.

## The hearth's silhouette, bottom to top, as (radius, height) in metres: a broad
## foot, a narrower stem, a flared bowl, then the lip turning down inside it.
## Its widest and highest points match the plain plinth it replaced.
const HEARTH: Array[Vector2] = [
	Vector2(0.90, 0.0), Vector2(0.90, 0.14), Vector2(0.80, 0.17), Vector2(0.78, 0.30),
	Vector2(0.60, 0.36), Vector2(0.56, 0.62), Vector2(0.66, 0.72), Vector2(0.84, 0.84),
	Vector2(0.86, 1.0), Vector2(0.70, 1.0), Vector2(0.62, 0.86), Vector2(0.0, 0.82),
]
const SIDES := 10
const TONGUES := 9
const TONGUE_RINGS := 6
const TONGUE_SIDES := 6


## Hard-edged: every face keeps its own normal, so the tool-cut steps read.
static func hearth() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in SIDES:
		for ring in HEARTH.size() - 1:
			var a := _around(HEARTH[ring], i, SIDES)
			var b := _around(HEARTH[ring], i + 1, SIDES)
			var c := _around(HEARTH[ring + 1], i + 1, SIDES)
			var d := _around(HEARTH[ring + 1], i, SIDES)
			_quad(st, a, b, c, d)
		var foot := Vector3(0.0, -0.5, 0.0)
		for corner in [foot, _around(HEARTH[0], i + 1, SIDES), _around(HEARTH[0], i, SIDES)]:
			st.add_vertex(corner)
	st.generate_normals()
	return st.commit()


## One mesh of tapering tongues, tallest in the middle, rooted at the origin.
static func fire(fire_seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = fire_seed
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tongue in TONGUES:
		var angle := TAU * tongue / float(TONGUES - 1) + rng.randf_range(-0.25, 0.25)
		var out := 0.0 if tongue == 0 else rng.randf_range(0.16, 0.36)
		var root := Vector3(cos(angle), 0.0, sin(angle)) * out
		var height := 0.95 if tongue == 0 else rng.randf_range(0.34, 0.70)
		var girth := 0.20 if tongue == 0 else rng.randf_range(0.09, 0.14)
		var curl := rng.randf_range(0.0, TAU)
		for ring in TONGUE_RINGS:
			for side in TONGUE_SIDES:
				_quad(st,
					_tongue(root, height, girth, curl, ring, side),
					_tongue(root, height, girth, curl, ring, side + 1),
					_tongue(root, height, girth, curl, ring + 1, side + 1),
					_tongue(root, height, girth, curl, ring + 1, side))
	st.generate_normals()
	return st.commit()


## A tongue swells just above its root, narrows to a point and sways as it rises.
static func _tongue(root: Vector3, height: float, girth: float, curl: float, ring: int,
		side: int) -> Vector3:
	var up := float(ring) / TONGUE_RINGS
	var radius := girth * (1.0 - up) * (0.75 + 1.5 * up)
	var sway := Vector3(cos(curl + up * 4.0), 0.0, sin(curl + up * 4.0)) * 0.10 * up * height
	var around := TAU * side / TONGUE_SIDES
	return root * (1.0 - 0.45 * up) + sway + Vector3(cos(around) * radius, up * height, sin(around) * radius)


## A profile point turned to side `i`, centred on half height like a cylinder.
static func _around(at: Vector2, i: int, sides: int) -> Vector3:
	var angle := TAU * i / sides
	return Vector3(cos(angle) * at.x, at.y - 0.5, sin(angle) * at.x)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for corner in [a, b, c, a, c, d]:
		st.add_vertex(corner)
