class_name Tailoring
extends RefCounted
## Close-up geometry. The seams are cut once and each vertex inherits
## its garment anchor's weights and every shape delta. The full garment
## underneath remains the distant silhouette.

# Millimetres across the neck opening, then out from the cloth.
const LIP := [Vector2(-5, -2), Vector2(-4, 3), Vector2(-2, 6), Vector2(1, 6), Vector2(2, 3), Vector2(2, -3)]
# Cross sections over the ball of the foot. Each row gives the distance
# forward, inside and outside limits and height of the arch, in mm.
const LAST := [
	Vector4(151, 148, 233, 45), Vector4(156, 141, 242, 56),
	Vector4(160, 140, 242, 56), Vector4(173, 140, 238, 52),
	Vector4(188, 142, 234, 47), Vector4(200, 145, 227, 42),
	Vector4(209, 149, 220, 37), Vector4(215, 155, 213, 32),
	Vector4(220, 162, 206, 26), Vector4(222, 169, 196, 20),
	Vector4(216, 172, 193, 10),
]
const STRIPS := 12
const FIT_COUNT := &"kit_vertex_count"

static var _cuts := {}

var _points := PackedVector3Array()
var _anchors := PackedInt32Array()
var _uv := PackedVector2Array()
var _faces := PackedInt32Array()
var _normals := PackedVector3Array()
var _tangents := PackedFloat32Array()


## The wearer now has the right garment layers. A boot with a shortened
## shaft and a full boot have different triangle lists. Share each cut
## among wearers, letting the heavy boots go when the last one leaves.
static func wear(id: String, garment: MeshInstance3D) -> void:
	var source := garment.mesh as ArrayMesh
	var key := [id, source.surface_get_array_index_len(0)]
	var mesh: ArrayMesh = _cuts[key].get_ref() if key in _cuts else null
	if mesh == null:
		mesh = Tailoring.new()._cut(source, id)
		_cuts[key] = weakref(mesh)
	GarmentLayers._swap(garment, mesh)


func _cut(source: ArrayMesh, id: String) -> ArrayMesh:
	var data := source.surface_get_arrays(0)
	var base: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	# Reuse the fitted shirt reduction. If the kit has no reduction,
	# drop just the new strips once 6 mm projects to less than a pixel.
	var lods: Dictionary = source.get_meta("cloth_lods", {})
	if id == "shirt_ragged":
		_collar(data)
	else:
		_toes(base)
	if lods.is_empty():
		lods = {0.006: data[Mesh.ARRAY_INDEX].duplicate()}
	# The original kit stays intact at the start of every channel. In
	# particular the distant index list refers only to the fitted kit.
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = source.blend_shape_mode
	var first := base.size()
	mesh.set_meta(FIT_COUNT, source.get_meta(FIT_COUNT, first))
	var shapes := source.surface_get_blend_shape_arrays(0)
	for i in shapes.size():
		mesh.add_blend_shape(source.get_blend_shape_name(i))
		var shape: Array = shapes[i]
		var points: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
		for j in _anchors.size():
			var index := _anchors[j]
			points.append(_points[j] + (points[index] - base[index]))
		shape[Mesh.ARRAY_VERTEX] = points
		shape[Mesh.ARRAY_NORMAL].append_array(_normals)
		shape[Mesh.ARRAY_TANGENT].append_array(_tangents)
	for slot: int in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		var original = data[slot]
		var compact = original.slice(0, 0)
		for index in _anchors:
			compact.append_array(original.slice(index * 4, index * 4 + 4))
		data[slot].append_array(compact)
	data[Mesh.ARRAY_VERTEX].append_array(_points)
	data[Mesh.ARRAY_NORMAL].append_array(_normals)
	data[Mesh.ARRAY_TANGENT].append_array(_tangents)
	data[Mesh.ARRAY_TEX_UV].append_array(_uv)
	for i in _faces.size():
		_faces[i] += first
	data[Mesh.ARRAY_INDEX].append_array(_faces)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data, shapes, lods)
	mesh.surface_set_name(0, source.surface_get_name(0))
	mesh.surface_set_material(0, source.surface_get_material(0))
	return mesh


## Walk only the open rim nearest the neck. Use rest positions to weld
## the front and back at the texture seams on the shoulders.
func _collar(data: Array) -> void:
	var base: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var edges := {}
	for i in range(0, index.size(), 3):
		for corner in 3:
			var a := index[i + corner]
			var b := index[i + (corner + 1) % 3]
			if base[a].y <= 1.21 or absf(base[a].x) >= 0.20:
				continue
			if not edges.erase([base[b], base[a]]):
				edges[[base[a], base[b]]] = a
	var next := {}
	for edge: Array in edges:
		if edge[1].y > 1.21 and absf(edge[1].x) < 0.20:
			next[edge[0]] = edge[1]
	var ring := PackedInt32Array()
	var p: Vector3 = next.keys()[0]
	for step in next.size():
		ring.append(edges[[p, next[p]]])
		p = next[p]
	for i in ring.size():
		var vertex := ring[i]
		var along := (base[ring[(i + 1) % ring.size()]] - base[ring[i - 1]]).normalized()
		var outward: Vector3 = data[Mesh.ARRAY_NORMAL][vertex]
		var inside := outward.cross(along).normalized()
		for at: Vector2 in LIP:
			_points.append(base[vertex] + (inside * at.x + outward * at.y) * 0.001)
			_anchors.append(vertex)
			_uv.append(data[Mesh.ARRAY_TEX_UV][vertex] + Vector2(0, at.x * 0.0007))
	_grid(ring.size(), LIP.size(), 1, true)


## Stretch both leather panels over the same last. The rear and bottom
## edges tuck into the old toe. Lay the cuff stitch across the vamp.
func _toes(base: PackedVector3Array) -> void:
	for side: int in [-1, 1]:
		var candidates := PackedInt32Array()
		for i in base.size():
			if base[i].x * side > 0.0 and base[i].z > 0.14 and base[i].y > 0.005:
				candidates.append(i)
		for row: Vector4 in LAST:
			for j in STRIPS + 1:
				var angle := (float(j) / STRIPS - 0.5) * PI
				var x := lerpf(row.y, row.z, 0.5 + 0.5 * sin(angle))
				if j == 0 or j == STRIPS:
					x -= 8.0 * sin(angle)
				x -= 7.0 * cos(angle) * (1.0 - smoothstep(178.0, 217.0, row.x))
				var y := 16.0 + (row.w - 16.0) * cos(angle)
				var z := row.x - 8.0 * pow(sin(angle), 4.0) * smoothstep(196.0, 221.0, row.x)
				var point := Vector3(side * x, y, z) * 0.001
				var nearest := -1
				var best := INF
				for i in candidates:
					var d := point.distance_squared_to(base[i])
					if d < best:
						nearest = i
						best = d
				_anchors.append(nearest)
				_points.append(point)
				_uv.append(Vector2(0.46 - 0.004 * (row.x - 161), 0.79 + angle * 0.063))
		_grid(LAST.size(), STRIPS + 1, side, false)


func _grid(rows: int, columns: int, side: int, closed: bool) -> void:
	var first := _points.size() - rows * columns
	for row in rows:
		var after := (row + 1) % rows if closed else mini(row + 1, rows - 1)
		var before := posmod(row - 1, rows) if closed else maxi(row - 1, 0)
		for col in columns:
			var a := first + row * columns + col
			var b := first + after * columns + col
			if b != a and col < columns - 1:
				if side > 0:
					_faces.append_array([a, a + 1, b, b, a + 1, b + 1])
				else:
					_faces.append_array([a, b, a + 1, b, b + 1, a + 1])
			var step := _points[b] - _points[first + before * columns + col]
			var across := _points[mini(a + 1, first + (row + 1) * columns - 1)] - _points[maxi(a - 1, first + row * columns)]
			_normals.append(step.cross(across).normalized() * side)
			var tangent := step.normalized() * (1 if closed else -1)
			_tangents.append_array([tangent.x, tangent.y, tangent.z, -side])
