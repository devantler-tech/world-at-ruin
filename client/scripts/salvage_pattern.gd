class_name SalvagePattern
extends RefCounted
## Cut new panels against the kit's rest pose. A panel carries the same skin
## and the same absolute morph targets as the local garment or skin. The
## cut stays fixed when the body changes, including while editing a slider.

const CELL := Vector3.ONE * 0.125

var mesh := ArrayMesh.new()
var skin: Skin
var drape := false
var _source: Array
var _targets: Array
var _samples: Dictionary[Vector3, PackedInt32Array] = {}
var _surfaces := {}


class CutSurface:
	var points := PackedVector3Array()
	var anchors := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()


func _init(template: MeshInstance3D, include: Callable = Callable()) -> void:
	var source := template.mesh as ArrayMesh
	skin = template.skin
	mesh.blend_shape_mode = source.blend_shape_mode
	_source = source.surface_get_arrays(0)
	var targets := source.surface_get_blend_shape_arrays(0)
	for shape in source.get_blend_shape_count():
		var key := source.get_blend_shape_name(shape)
		if not key.begins_with(CharacterFactory.HIDE_SHAPE_PREFIX):
			mesh.add_blend_shape(key)
			_targets.append(targets[shape])
	# Do not sample coincident UV seams twice. Only the anchors are thinned,
	# never the actual geometry, weights or morphs of the lining.
	var occupied := {}
	var points: PackedVector3Array = _source[Mesh.ARRAY_VERTEX]
	for index in points.size():
		var p := points[index]
		if include.is_valid() and not include.call(p):
			continue
		var cell := Vector3i((p * 60.0).round())
		if cell not in occupied:
			occupied[cell] = true
			var corner := (p / CELL).floor() * CELL
			if corner not in _samples:
				_samples[corner] = PackedInt32Array()
			_samples[corner].append(index)


## Keep the manufacturer's armholes, shoulder weights and crotch bends.
## Reshape the cut in base space and apply the same offset to every target.
func lining(material: Material, cut: Callable = Callable(), hem := -1.0, top := INF) -> void:
	var points: PackedVector3Array = _source[Mesh.ARRAY_VERTEX]
	var arrays := _source.duplicate()
	var targets := _targets.duplicate()
	var tailored := PackedVector3Array()
	if cut.is_valid():
		for p in points:
			tailored.append(cut.call(p))
		arrays[Mesh.ARRAY_VERTEX] = tailored
		for shape in targets.size():
			var blend: Array = targets[shape].duplicate()
			# The outer panels still need the original, uncropped morph.
			var morphed: PackedVector3Array = blend[Mesh.ARRAY_VERTEX].duplicate()
			for i in points.size():
				morphed[i] += tailored[i] - points[i]
			blend[Mesh.ARRAY_VERTEX] = morphed
			targets[shape] = blend
	if hem > 0.0 or is_finite(top):
		var indices: PackedInt32Array = _source[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			var highest := maxf(points[indices[i]].y, maxf(points[indices[i + 1]].y, points[indices[i + 2]].y))
			if highest >= hem and highest <= top:
				kept.append_array(indices.slice(i, i + 3))
		arrays[Mesh.ARRAY_INDEX] = kept
	WardrobeGear.surface_coordinates(arrays)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, targets)
	mesh.surface_set_material(0, material)


## A two-sided curved panel. Reuse shared rows for smooth normals. An
## optional anchor locates the attachment of unsupported points (hat brim,
## lifted hems, hanging straps) independently of the visible outline.
func panel(material: Material, columns: int, rows: int, cut: Callable, anchor: Callable = Callable()) -> void:
	if material not in _surfaces:
		_surfaces[material] = CutSurface.new()
	var surface: CutSurface = _surfaces[material]
	var start := surface.points.size()
	var stride := columns + 1
	for row in rows + 1:
		for col in columns + 1:
			var p: Vector3 = cut.call(float(col) / columns, float(row) / rows)
			surface.points.append(p)
			surface.anchors.append(anchor.call(p) if anchor.is_valid() else p)
	for row in rows + 1:
		for col in columns + 1:
			var i := start + row * stride + col
			var across := surface.points[i + int(col < columns)] - surface.points[i - int(col > 0)]
			var along := surface.points[i + stride * int(row < rows)] - surface.points[i - stride * int(row > 0)]
			var n := across.cross(along).normalized()
			surface.normals.append(n if not n.is_zero_approx() else Vector3.UP)
			if col < columns and row < rows:
				surface.indices.append_array([i, i + stride, i + 1, i + 1, i + stride, i + stride + 1])


func finish() -> MeshInstance3D:
	for material: Material in _surfaces:
		var surface: CutSurface = _surfaces[material]
		var arrays := _arrays(surface.points, surface.normals)
		arrays[Mesh.ARRAY_INDEX] = surface.indices
		var near := PackedInt32Array()
		var second := PackedInt32Array()
		var ratios := PackedFloat32Array()
		_fit(surface.anchors, arrays, near, second, ratios)
		var base: PackedVector3Array = _source[Mesh.ARRAY_VERTEX]
		var shapes := []
		for shape: Array in _targets:
			var target: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
			var points := PackedVector3Array()
			for i in surface.points.size():
				var a := near[i]
				var b := second[i]
				points.append(surface.points[i] + (target[a] - base[a]).lerp(target[b] - base[b], ratios[i]))
			shapes.append(_arrays(points, surface.normals))
		WardrobeGear.surface_coordinates(arrays)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	var garment := MeshInstance3D.new()
	garment.mesh = mesh
	garment.skin = skin
	garment.skeleton = NodePath("..")
	return garment


## Keep all four original bone influences at the nearest attachment. Blend
## two local displacements to carry soft tissue edits across anchor seams.
func _fit(anchors: PackedVector3Array, arrays: Array, near: PackedInt32Array,
		second: PackedInt32Array, ratios: PackedFloat32Array) -> void:
	var base: PackedVector3Array = _source[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = _source[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = _source[Mesh.ARRAY_WEIGHTS]
	var binds := PackedInt32Array()
	var blend := PackedFloat32Array()
	var cache := {}
	var apron := PackedInt32Array()
	if drape:
		for bone in ["pelvis", "thigh_l", "thigh_r", "Root"]:
			for i in skin.get_bind_count():
				if skin.get_bind_name(i) == bone:
					apron.append(i)
	var previous := Vector2i.ZERO
	for p in anchors:
		var cell := Vector3i((p * 300.0).round())
		if cell not in cache:
			var a := 0
			var b := 0
			var d1 := INF
			var d2 := INF
			# The last anchor's pair bounds our first search radius.
			var limit := INF
			if previous.x != previous.y:
				limit = maxf(p.distance_squared_to(base[previous.x]), p.distance_squared_to(base[previous.y]))
			# Reject a whole cell only when even the nearest point of
			# its box cannot improve the pair. Break ties in mesh order.
			for corner: Vector3 in _samples:
				if p.distance_squared_to(p.clamp(corner, corner + CELL)) > minf(limit, d2):
					continue
				var candidates: PackedInt32Array = _samples[corner]
				for i: int in candidates:
					var distance := p.distance_squared_to(base[i])
					if distance < d1 or (distance == d1 and i < a):
						b = a
						d2 = d1
						a = i
						d1 = distance
					elif distance < d2 or (distance == d2 and i < b):
						b = i
						d2 = distance
			cache[cell] = [a, b, d1 / (d1 + d2)]
			previous = Vector2i(a, b)
		var match_point: Array = cache[cell]
		var index := int(match_point[0])
		near.append(index)
		second.append(match_point[1])
		ratios.append(match_point[2])
		if drape:
			# As in the kit wrap, keep belts pinned to the pelvis, blend
			# gradually into each thigh and bridge both sides at the centre.
			var swing := 0.84 * (1.0 - smoothstep(0.731, 0.89, p.y))
			var left := smoothstep(-0.076, 0.076, p.x)
			binds.append_array(apron)
			blend.append_array([1.0 - swing, left * swing, (1.0 - left) * swing, 0.0])
		else:
			binds.append_array(bones.slice(4 * index, 4 * index + 4))
			blend.append_array(weights.slice(4 * index, 4 * index + 4))
	arrays[Mesh.ARRAY_BONES] = binds
	arrays[Mesh.ARRAY_WEIGHTS] = blend


func _arrays(points: PackedVector3Array, normals: PackedVector3Array) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	return arrays
