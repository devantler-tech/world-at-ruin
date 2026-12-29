class_name JewelBand
extends RefCounted
## A closed band wound directly around one section of the kit's skin. Each
## station copies the morph displacements and skin weights at its contact with
## the body. Ornaments keep a single station so their facets don't stretch.
## Profiles and offsets in the workshop below are in millimetres.

const STATIONS := 40
const MM := 0.001
static var _sections := {}

class Contact:
	var frame: Transform3D
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var shifts := PackedVector3Array()

var _skin: Skin
var _contacts: Array[Contact] = []
var _shapes := PackedStringArray()
var _stations := PackedInt32Array()
var _positions := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


func _init(center: Vector3, up: Vector3, front: Vector3, reach: float) -> void:
	var key := [center, up, front, reach]
	if key in _sections:
		_contacts = _sections[key].contacts
		_skin = _sections[key].skin
		_shapes = _sections[key].shapes
		return
	var scene := (load(CharacterFactory.KIT_SCENE_PATH) as PackedScene).instantiate()
	var body := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(scene))
	_skin = body.skin
	var source := body.mesh as ArrayMesh
	var data := source.surface_get_arrays(0)
	var blends := source.surface_get_blend_shape_arrays(0)
	var shapes: Array[PackedVector3Array] = []
	for i in blends.size():
		var shape_key := String(source.get_blend_shape_name(i))
		if not shape_key.begins_with(CharacterFactory.HIDE_SHAPE_PREFIX):
			_shapes.append(shape_key)
			shapes.append(blends[i][Mesh.ARRAY_VERTEX])
	scene.free()
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var triangles: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	# Only triangles that cross this plane can contribute to the section.
	var nearby := PackedInt32Array()
	for i in range(0, triangles.size(), 3):
		var a := vertices[triangles[i]] - center
		if a.length_squared() >= reach * reach:
			continue
		var b := vertices[triangles[i + 1]] - center
		var c := vertices[triangles[i + 2]] - center
		if up.dot(a) * up.dot(b) <= 0 or up.dot(a) * up.dot(c) <= 0:
			nearby.append(i)
	up = up.normalized()
	var right := up.cross(front).normalized()
	var axes := Basis(right, up, right.cross(up))
	for station in STATIONS:
		var frame := axes.rotated(up, station * TAU / STATIONS)
		var distance := INF
		var face := -1
		for i in nearby:
			# Work in millimetres so finger triangles clear Geometry3D's epsilon.
			var hit: Variant = Geometry3D.ray_intersects_triangle(center / MM, frame.z,
				vertices[triangles[i]] / MM, vertices[triangles[i + 1]] / MM, vertices[triangles[i + 2]] / MM)
			if hit != null and center.distance_to(hit * MM) < distance:
				distance = center.distance_to(hit * MM)
				face = i
		assert(face >= 0, "Band axis must lie inside a closed section of the kit")
		var pose := Transform3D(frame, center + frame.z * distance)
		var corners := triangles.slice(face, face + 3)
		_contacts.append(_contact(pose, corners, data, shapes,
			source.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED))
	_sections[key] = {"contacts": _contacts, "skin": _skin, "shapes": _shapes}


static func _contact(pose: Transform3D, corners: PackedInt32Array, data: Array,
		shapes: Array[PackedVector3Array], absolute: bool) -> Contact:
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var mix := Geometry3D.get_triangle_barycentric_coords(pose.origin / MM,
		points[corners[0]] / MM, points[corners[1]] / MM, points[corners[2]] / MM)
	var sample := Contact.new()
	sample.frame = pose
	var influences := {}
	var stride := (data[Mesh.ARRAY_BONES] as PackedInt32Array).size() / points.size()
	for j in 3:
		for k in stride:
			var offset := corners[j] * stride + k
			var bone: int = data[Mesh.ARRAY_BONES][offset]
			influences[bone] = float(influences.get(bone, 0.0)) + data[Mesh.ARRAY_WEIGHTS][offset] * mix[j]
	var keys := influences.keys()
	keys.sort_custom(func(a: int, b: int) -> bool: return influences[a] > influences[b])
	var total := 0.0
	for k in 4:
		var bone := int(keys[k]) if k < keys.size() else 0
		var weight := float(influences[bone]) if k < keys.size() else 0.0
		sample.bones.append(bone)
		sample.weights.append(weight)
		total += weight
	for k in 4:
		sample.weights[k] /= total
	for shape in shapes:
		var shift := Vector3.ZERO
		for j in 3:
			var corner := corners[j]
			shift += (shape[corner] - points[corner] if absolute else shape[corner]) * mix[j]
		sample.shifts.append(shift)
	return sample


func instance(metal: Material) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	for key in _shapes:
		mesh.add_blend_shape(key)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _positions
	arrays[Mesh.ARRAY_INDEX] = _indices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for station in _stations:
		bones.append_array(_contacts[station].bones)
		weights.append_array(_contacts[station].weights)
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var targets: Array[Array] = []
	var still := PackedVector3Array()
	still.resize(_positions.size())
	for i in _shapes.size():
		var shifts := PackedVector3Array()
		for station in _stations:
			shifts.append(_contacts[station].shifts[i])
		var target := []
		target.resize(Mesh.ARRAY_MAX)
		target[Mesh.ARRAY_VERTEX] = shifts
		target[Mesh.ARRAY_NORMAL] = still
		targets.append(target)
	WardrobeGear.surface_coordinates(arrays)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, targets)
	mesh.surface_set_material(0, metal)
	var jewel := MeshInstance3D.new()
	jewel.mesh = mesh
	jewel.skin = _skin
	jewel.skeleton = NodePath("..")
	return jewel


## Sweep an oval wire around the skin. A broad profile gives a hammered cuff.
func band(color: Color, lift: float, height: float, width: float, depth: float,
		start := 0, end := STATIONS, twist := 0.0) -> void:
	var first := _positions.size()
	for station in range(start, end):
		var wave := twist * sin(station * TAU / STATIONS * 5.0)
		for edge in 8:
			var angle := edge * TAU / 8.0
			var point := Vector3(0, height + wave + width * sin(angle), lift + depth * cos(angle))
			var normal := Vector3(0, sin(angle) / width, cos(angle) / depth)
			_point(station, point, normal, color)
	_join(first, end - start, 8, end - start == STATIONS)


## Hammer a pin, a lens or a bell around the local z axis. Each knot in
## profile gives the radius and depth. Leave the axis clear to punch an eye.
func turn(station: int, color: Color, center: Vector3, profile: Array[Vector2],
		sides := 12, axes := Basis.IDENTITY, stretch := Vector2.ONE) -> void:
	var first := _positions.size()
	var count := profile.size()
	for side in sides:
		var angle := side * TAU / sides
		var radial := Vector3(cos(angle) * stretch.x, sin(angle) * stretch.y, 0)
		var outward := Vector3(cos(angle) / stretch.x, sin(angle) / stretch.y, 0)
		for k in count:
			var knot := profile[k]
			var slope := profile[(k + 1) % count] - profile[k - 1]
			if knot.x == 0:
				slope.y = 0
			var point := center + axes * (radial * knot.x + Vector3.BACK * knot.y)
			var normal := axes * (outward * slope.y - Vector3.BACK * slope.x)
			_point(station, point, normal, color)
	_join(first, sides, count, true)


func boss(station: int, color: Color, center: Vector3, size: Vector3,
		sides := 8, tilt := 0.0, pitch := 0.0) -> void:
	turn(station, color, center, [
		Vector2(0, -size.z), Vector2(0.82, -size.z * 0.75), Vector2(1, -size.z * 0.5),
		Vector2(1, size.z * 0.35), Vector2(0.70, size.z * 0.8), Vector2(0, size.z),
	], sides, Basis(Vector3.BACK, tilt) * Basis(Vector3.RIGHT, pitch), Vector2(size.x, size.y))


func _point(station: int, offset: Vector3, normal: Vector3, color: Color) -> void:
	var i := posmod(station, STATIONS)
	var frame := _contacts[i].frame
	_stations.append(i)
	_positions.append(frame * (offset * MM))
	_normals.append((frame.basis * normal).normalized())
	_colors.append(color.srgb_to_linear())


func _join(first: int, rows: int, cols: int, closed: bool) -> void:
	for row in (rows if closed else rows - 1):
		var a := first + row * cols
		var b := first + (row + 1) % rows * cols
		for k in cols:
			var next := (k + 1) % cols
			_indices.append_array([a + k, a + next, b + k, a + next, b + next, b + k])
