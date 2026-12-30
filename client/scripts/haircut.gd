class_name Haircut
extends Timer
## A shared cut in millimetres around the bare skull. The kit has no saved
## hair choice. Extend the hair already painted on each named skin. Changing
## clothes, stature or face proportions must never select a different cut.

enum Cut { SWEEP, COILS, KNOT, RIDGE }

const FINISH := preload("res://shaders/locks.gdshader")
const CENTRE := Vector3(0, 1.56, 0.048)
const CUTS := {
	"skin_male_light": Cut.SWEEP, "skin_male_deep": Cut.COILS,
	"skin_female_aged": Cut.KNOT, "skin_male_aged": Cut.RIDGE,
	"skin_female_light": Cut.SWEEP, "skin_female_mid": Cut.KNOT,
}
const DYES := [Color("503327"), Color("291e1a"), Color("888078"), Color("493934")]
const ANCHORS := [Vector3(0, 99, 2), Vector3(71, 11, -10), Vector3(0, 27, -96), Vector3(0, 34, 92)]
static var _cuts := {}
static var _shifts := {}
static var _rest := PackedVector3Array()

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _uv := PackedVector2Array()
var _colours := PackedColorArray()
var _triangles := PackedInt32Array()
var _random := RandomNumberGenerator.new()


static var _material: ShaderMaterial
static var _derived := {}


## The socket mesh remains the fitting reference. Only the displayed
## character needs hair. The helper also survives PackedScene.pack()
## when a group of visitors is dressed once and instanced many times.
var _full: Mesh
var _wearer: MeshInstance3D
var _nearby: ArrayMesh


func _ready() -> void:
	# The body finishes fitting the legs in its own ready callbacks.
	# Dress that shared fit once the parent has selected it.
	get_parent().ready.connect(_mounted, CONNECT_ONE_SHOT)


func _mounted() -> void:
	if owner != null and not get_viewport() is SubViewport:
		# The packed visitor builds shared distance cuts on its first
		# sync. Leave the low-detail eyes alone. Dress only the original
		# full mesh whenever it returns to view.
		_wearer = CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(get_parent()))
		_full = _wearer.mesh
		wait_time = 0.2
		timeout.connect(_check_cut)
		start()
		return
	_dress()


func _check_cut() -> void:
	if _wearer.mesh != _full:
		return
	if _nearby != null:
		_wearer.mesh = _nearby
		return
	_dress()
	if _wearer.mesh != _full and _wearer.get_blend_shape_count() == 0:
		_nearby = _wearer.mesh


func _dress() -> void:
	var rig := CharacterFactory.find_skeleton(get_parent())
	var skin_name: String = get_parent().get_meta("skin", "")
	if not CUTS.has(skin_name) or rig.has_node("Equip_ruin_drake_helm") or rig.has_node("Equip_reed_hat"):
		return
	var face := CharacterFactory.find_skinned_mesh(rig)
	var source := face.mesh as ArrayMesh
	# The unassembled kit has bare sockets and only a skin surface.
	if source.get_surface_count() < 2:
		return
	if _rest.is_empty():
		_measure(face)
	var style: Cut = CUTS[skin_name]
	var studio := get_viewport() is SubViewport
	var weights := PackedFloat32Array()
	for i in face.get_blend_shape_count():
		weights.append(face.get_blend_shape_value(i))
	var visitor := _full != null and _can_fit_once(face)
	var key := [source, style, studio, weights if visitor else null]
	var cached := _derived[key].get_ref() as ArrayMesh if key in _derived else null
	if cached == null:
		var cut := [style, studio]
		if not _cuts.has(cut):
			_cuts[cut] = _make(style, studio)
		var fixed := face.bake_mesh_from_current_blend_shape_mix() if visitor else null
		cached = _combine(source, _cuts[cut], style, fixed)
		_derived[key] = weakref(cached)
	face.mesh = cached
	for i in cached.get_blend_shape_count():
		face.set_blend_shape_value(i, weights[i])


## A network visitor wears a fixed recipe. As at lower detail, keep the
## mixed vertices and bone weights. The skeleton still walks and breathes.
## A live slider or a non-standard recipe must retain every shape target.
static func _can_fit_once(face: MeshInstance3D) -> bool:
	for i in face.get_blend_shape_count():
		if face.get_blend_shape_value(i) != 0.0 and not face.mesh.get_blend_shape_name(i).begins_with("equip_hide_"):
			return false
	return true


## The eyes on a nearby visitor span about ten pixels. Reduce their tessellation
## before adding the locks. Use the original points, skin indices and UVs.
static func _small_eyes(detail: Array) -> Array:
	var chart := ImporterMesh.new()
	chart.add_surface(Mesh.PRIMITIVE_TRIANGLES, detail)
	chart.generate_lods(60.0, 25.0, [])
	if chart.get_surface_lod_count(0) < 2:
		return detail
	var arrays := chart.get_surface_arrays(0)
	arrays[Mesh.ARRAY_INDEX] = chart.get_surface_lod_indices(0, 1)
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays)
	tool.deindex()
	tool.index()
	return tool.commit_to_arrays()


## Keep the first surface and each fitted eye. The new points inherit
## the eyes' rigid head weights. All locks share one pass with both eyes.
static func _combine(source: ArrayMesh, cut: Array, style: Cut, fixed: ArrayMesh) -> ArrayMesh:
	var original := source
	if fixed != null:
		source = fixed
	var result := ArrayMesh.new()
	result.blend_shape_mode = source.blend_shape_mode
	for i in source.get_blend_shape_count():
		result.add_blend_shape(source.get_blend_shape_name(i))
	# The locks add no skin points. Retain the kit distance indices and
	# their exact screen thresholds even when the shape mix is baked.
	var body := source.surface_get_arrays(0)
	var flags := source.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, body,
		source.surface_get_blend_shape_arrays(0), WardrobeGear.WORK_CLOTH.distance_indices(original), flags)
	result.surface_set_material(0, original.surface_get_material(0))
	result.surface_set_name(0, original.surface_get_name(0))
	var eye := source.surface_get_arrays(1)
	if fixed != null:
		eye = _small_eyes(eye)
	# The generated eye tangent is implicit. Let Godot remake the full stream.
	eye[Mesh.ARRAY_TANGENT] = null
	var targets := source.surface_get_blend_shape_arrays(1)
	var count: int = eye[Mesh.ARRAY_VERTEX].size()
	var points: PackedVector3Array = cut[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = cut[Mesh.ARRAY_NORMAL]
	var code: PackedVector2Array = eye[Mesh.ARRAY_TEX_UV2]
	var shade := PackedColorArray()
	shade.resize(count)
	var stride := int(eye[Mesh.ARRAY_BONES].size() / count)
	var bones := eye[Mesh.ARRAY_BONES].slice(0, stride) as PackedInt32Array
	var weights := eye[Mesh.ARRAY_WEIGHTS].slice(0, stride) as PackedFloat32Array
	var hair_points := points.duplicate()
	var slots := PackedInt32Array()
	var shares := PackedFloat32Array()
	for i in points.size():
		code.append(Vector2(float(style), 2.0))
		shade.append(cut[Mesh.ARRAY_COLOR][i])
		hair_points[i] += CENTRE
		slots.append_array(bones)
		shares.append_array(weights)
	eye[Mesh.ARRAY_VERTEX].append_array(hair_points)
	eye[Mesh.ARRAY_BONES].append_array(slots)
	eye[Mesh.ARRAY_WEIGHTS].append_array(shares)
	eye[Mesh.ARRAY_NORMAL].append_array(normals)
	eye[Mesh.ARRAY_TEX_UV].append_array(cut[Mesh.ARRAY_TEX_UV])
	eye[Mesh.ARRAY_TEX_UV2] = code
	eye[Mesh.ARRAY_COLOR] = shade
	# Trade unseen back-of-eye triangles for the world silhouette. Keep
	# every vertex in the fitting chart, including both socket poles.
	var kept := PackedInt32Array()
	var index: PackedInt32Array = eye[Mesh.ARRAY_INDEX]
	var directions: PackedVector3Array = eye[Mesh.ARRAY_NORMAL]
	for i in range(0, index.size(), 3):
		if directions[index[i]].z > 0.0 or directions[index[i + 1]].z > 0.0 or directions[index[i + 2]].z > 0.0:
			kept.append_array(index.slice(i, i + 3))
	for corner in cut[Mesh.ARRAY_INDEX]:
		kept.append(count + corner)
	eye[Mesh.ARRAY_INDEX] = kept
	var absolute := source.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for i in targets.size():
		var matrix := _fit(source.get_blend_shape_name(i))
		targets[i][Mesh.ARRAY_TANGENT] = null
		var moved: PackedVector3Array = targets[i][Mesh.ARRAY_VERTEX]
		var shifted_normals: PackedVector3Array = targets[i][Mesh.ARRAY_NORMAL]
		for k in points.size():
			var p := matrix * points[k]
			moved.append(p if absolute else p - (points[k] + CENTRE))
			shifted_normals.append(normals[k] if absolute else Vector3.ZERO)
		targets[i][Mesh.ARRAY_VERTEX] = moved
		targets[i][Mesh.ARRAY_NORMAL] = shifted_normals
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, eye, targets, {}, flags)
	result.surface_set_name(1, "eyes")
	result.surface_set_material(1, finish(original.surface_get_material(1)))
	result.set_meta("sockets", original)
	return result


static func finish(iris: StandardMaterial3D) -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = FINISH
		_material.set_shader_parameter("iris", iris.albedo_texture)
		_material.set_shader_parameter("lashes", Eyes.lashes())
		for i in DYES.size():
			_material.set_shader_parameter("cut_%d" % i, DYES[i])
	return _material


## Cache the crown, temple, occiput and forehead deltas once. The original
## head bind already accounts for the head's scale and orientation.
static func _measure(body: MeshInstance3D) -> void:
	var mesh := body.mesh as ArrayMesh
	var points: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var ids := PackedInt32Array()
	for target: Vector3 in ANCHORS:
		var nearest := 0
		var goal := CENTRE + target * 0.001
		for i in points.size():
			if points[i].distance_squared_to(goal) < points[nearest].distance_squared_to(goal):
				nearest = i
		ids.append(nearest)
		_rest.append(points[nearest])
	var targets := mesh.surface_get_blend_shape_arrays(0)
	for i in targets.size():
		var delta := PackedVector3Array()
		var amount := 0.0
		for id in ids:
			var change: Vector3 = targets[i][Mesh.ARRAY_VERTEX][id]
			if mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
				change -= points[id]
			delta.append(change)
			amount += change.length_squared()
		if amount > 0.00000001:
			_shifts[mesh.get_blend_shape_name(i)] = delta


static func _fit(key: StringName) -> Transform3D:
	var fit := _rest.duplicate()
	if key in _shifts:
		for k in fit.size():
			fit[k] += _shifts[key][k]
	var size := Vector3(fit[1].x / _rest[1].x, (fit[0].y - fit[1].y) / (_rest[0].y - _rest[1].y),
		(fit[3].z - fit[2].z) / (_rest[3].z - _rest[2].z))
	var centre := CENTRE
	centre.y = fit[0].y - (_rest[0].y - CENTRE.y) * size.y
	centre.z = fit[2].z + (CENTRE.z - _rest[2].z) * size.z
	return Transform3D(Basis.from_scale(size), centre)


func _make(style: Cut, studio: bool) -> Array:
	_random.seed = 1985 + style
	if studio:
		if style != Cut.RIDGE:
			_cap(style)
		match style:
			Cut.SWEEP:
				_sweep()
			Cut.COILS:
				_coils()
			Cut.KNOT:
				_knot()
			Cut.RIDGE:
				_ridge()
	else:
		_outline(style)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_COLOR] = _colours
	arrays[Mesh.ARRAY_INDEX] = _triangles
	return arrays


## A compact version for the world. The model is only a few dozen
## pixels high at follow distance. Keep the outline and comb direction.
func _outline(style: Cut) -> void:
	if style == Cut.RIDGE:
		for i in 12:
			var b := 0.88 - 2.79 * i / 11.0
			var point := _scalp(0, b)
			var n := point.normalized()
			var end := point + n * (40 - 22 * smoothstep(0.0, 1.94, -b))
			_lock(point * 0.86, end, end + Vector3(0, sin(b), -cos(b)) * 37, 15, 17, Vector3.RIGHT, 3, 4)
		return
	for row in 7:
		var t := row / 6.0
		for col in 21:
			var a := -TAU * col / 20
			var p := _scalp(a, _edge(a) * t)
			var n := p.normalized()
			var lift := 12.0 + 1.7 * cos(a * 11.0) * t
			if style == Cut.SWEEP:
				p.x += (1.0 - t) * 11
				lift += 15 * (1.0 - t) + 10 * smoothstep(-0.2, 0.9, n.z)
			if style == Cut.COILS:
				lift += _random.randf_range(14, 25) * (1.0 - 0.22 * t)
			# The fine fibres fade out at this size. Blue asks the shader for
			# broader locks. Lightest on the crown, darkest at the neck.
			_vertex(p + n * lerpf(lift, -7, smoothstep(0.81, 1.0, t)), n, Vector2(a * 2.0, t),
				Color(0.76 - 0.56 * smoothstep(0.3, 0.95, t), 0.5, 1.0), 21, row > 0 and col > 0)
	match style:
		Cut.SWEEP:
			for i in 8:
				var p := Vector3(45 + i * 5, 17 + 7 * i, 101 - 10 * i)
				_lock(Vector3(-42, 59, 39), Vector3(-28, 145, 110 - 4 * i), p, 16, 11, Vector3.BACK, 3, 4)
		Cut.KNOT:
			_lock(Vector3(0, 65, -44), Vector3(0, 120, -73), Vector3(0, 139, -65), 43, 41, Vector3.RIGHT, 5, 10)
		Cut.COILS:
			for i in 14:
				var a := i * TAU / 14
				var p := _scalp(a, 0.77 * _edge(a))
				var roll := p * _random.randf_range(1.37, 1.50)
				_lock(p, roll, p * 1.11 + Vector3.UP * 21, 24, 21, Vector3.UP, 3, 4)


func _vertex(p: Vector3, n: Vector3, tex: Vector2, variation: Color, stride: int, link: bool) -> void:
	var i := _points.size()
	_points.append(p * 0.001)
	_normals.append(n.normalized())
	_uv.append(tex)
	_colours.append(variation)
	if link:
		_triangles.append_array(PackedInt32Array([i - stride - 1, i - 1, i, i - stride - 1, i, i - stride]))


func _scalp(a: float, b: float) -> Vector3:
	return Vector3(73 * sin(a) * sin(b), 102 * cos(b), 98 * cos(a) * sin(b))


func _edge(a: float) -> float:
	var rear := smoothstep(0.65, -0.83, cos(a))
	return 1.02 + 1.01 * rear + 0.048 * sin(a * 7.0) + 0.018 * sin(a * 17.0)


func _cap(style: Cut) -> void:
	# Sink the edge into the scalp. Keep volume at the occiput, where
	# the skull is flatter than the sweep from brow to crown.
	for row in 9:
		var t := row / 8.0
		for col in 33:
			var a := -TAU * col / 32.0
			var b := t * _edge(a)
			var p := _scalp(a, b)
			var n := (p / Vector3(0.67, 1.0, 1.0)).normalized()
			var volume := 17.0 if style == Cut.COILS else 5.0
			var lift := lerpf(volume + 2.0 * sin(a * 10 + b * 3), -12.0, smoothstep(0.73, 1.0, t))
			if style == Cut.SWEEP:
				p.x += 10.0 * (1.0 - t)
			_vertex(p + n * lift, n, Vector2(a * 2.0 + 1.1 * (1.0 - t), t),
				Color(0.62, 0.5, 0.0), 33, col > 0 and row > 0)


## A gently twisted, tapered lock around a quadratic spine. The two
## cross-section axes give flattened wisps and rounded coils. UV runs
## along each lock so the fine fibres follow the bend through the tips.
func _lock(start: Vector3, guide: Vector3, tip: Vector3, width: float, depth: float, axis: Vector3,
		steps := 4, sides := 5, end := 0.04) -> void:
	var shade := Color(_random.randf_range(0.4, 0.91), _random.randf(), 0.0)
	for row in steps + 1:
		var t := float(row) / steps
		var a := start.lerp(guide, t)
		var b := guide.lerp(tip, t)
		var dir := (b - a).normalized()
		var u := dir.cross(axis).normalized()
		var v := u.cross(dir)
		var scale := lerpf(0.57, end, t) + 0.75 * sin(PI * pow(t, 0.83))
		for side in sides + 1:
			var angle := TAU * side / sides + (shade.g - 0.5) * t
			var x := u * sin(angle)
			var y := v * cos(angle)
			var p := a.lerp(b, t) + (x * width + y * depth) * scale
			_vertex(p, x / width + y / depth, Vector2(float(side) / sides, t),
				shade, sides + 1, row > 0 and side > 0)


## Lay a lock over the skull. The combing direction and the local skull
## normal define the flattened cross-section, even around the occiput.
func _comb(root: Vector3, end: Vector3, width: float, lift: float, tail: float) -> void:
	var shade := Color(_random.randf_range(0.35, 0.90), _random.randf(), 0.0)
	var origin := root.normalized()
	var tip := end.normalized()
	var across := tip.cross(origin).normalized()
	var curve := _random.randf_range(-6.0, 6.0)
	for row in 9:
		var t := row / 8.0
		var b := sin(PI * t)
		var n := origin.slerp(tip, t)
		var point := n * Vector3(73, 102, 98) + across * curve * b
		var extent := b * lift + lerpf(-7.0, tail, t)
		var scale := (0.63 * (1.0 - t) + 0.8 * b) * width
		for side in 7:
			var a := TAU * side / 6.0
			var axis := across * sin(a)
			var radial := n * cos(a)
			_vertex(point + n * extent + (axis + radial * 0.52) * scale, axis * 0.52 + radial,
				Vector2(float(side) / 6, t), shade, 7, row > 0 and side > 0)


func _sweep() -> void:
	for i in 33:
		var a := 0.65 + 5.04 * i / 32.0
		var t := _edge(a) + _random.randf_range(-0.16, 0.14)
		var root := Vector3(-28, 79, -21) + _scalp(a, 0.37) * 0.38
		_comb(root, _scalp(a - 0.16, t), 13, _random.randf_range(13, 19), _random.randf_range(1, 8))
	for i in 21:
		var f := i / 20.0
		var z := 85 - 152 * f
		var root := Vector3(-42, 62, z * 0.73)
		var end := Vector3(83 + 13 * sin(i), _random.randf_range(9, 58), z - 28)
		_comb(root, end, 13, 24 + 6 * sin(i * 3.7), 12)
	for i in 16:
		var t := i / 15.0
		var root := Vector3(-50, 39 + t * 38, 48)
		var end := Vector3(7 + t * 63, 23 + t * 20 + 10 * sin(i * 2.3), 91 - t * 32)
		_comb(root, end, 8, 24 + 14 * t, 3 + t * 9)
	for i in 9:
		var f := i / 8.0
		_lock(Vector3(-49, 45, 59), Vector3(-28, 117, 129 - f * 43),
			Vector3(13 + f * 57, 14 + f * 35 + 9 * sin(i * 4.0), 104 - 43 * f), 2.3, 1.8, Vector3.BACK, 6)


func _coils() -> void:
	# Break the spacing with a golden-angle spiral. Small overlapping
	# curls roughen the larger rounded mass instead of a ring of beads.
	for i in 165:
		var a := i * 2.39996
		var b := sqrt((i + 0.5) / 165.0) * _edge(a)
		var p := _scalp(a, b)
		var n := p.normalized()
		var tangent := Vector3(cos(a), 0.0, -sin(a))
		var height := _random.randf_range(25, 38) * (1.0 - 0.26 * smoothstep(0.6, 1.7, b))
		var r := _random.randf_range(14, 21)
		_lock(p * 0.99, p + n * height * 1.44 + tangent * r,
			p + n * height * 0.45 - tangent * r * 0.54, r, r, n.cross(tangent), 5, 6)


func _knot() -> void:
	var tie := Vector3(0, 93, -60)
	for i in 47:
		var a := TAU * i / 47.0
		var p := _scalp(a, _edge(a) + 0.03 * sin(a * 31))
		_comb(p, tie + Vector3(11 * sin(a), 0, 12 * cos(a)), 11,
			_random.randf_range(11, 16), 11)
	for i in 20:
		var a := TAU * i / 20.0
		var axis := Vector3(sin(a), 0.22 * cos(a), cos(a))
		var next := Vector3(sin(a + 0.84), 0.0, cos(a + 0.84))
		_lock(tie - Vector3.UP * 21, tie + axis * 72 + Vector3.UP * 43,
			tie + next * 7 + Vector3.UP * 47, 13, 12, axis.cross(Vector3.UP), 7, 6)
	for side in [-1, 1]:
		for i in 5:
			_lock(Vector3(48 * side, 69, 37), Vector3(96 * side, 42, 42),
				Vector3((64 + i * 2) * side, -33 + 8 * i, 26 + 3 * i), 4, 3, Vector3.BACK)


	for i in 19:
		var a := TAU * i / 19.0
		var point := _scalp(a, _edge(a) + 0.05)
		_comb(point, tie, _random.randf_range(1.0, 3.4), _random.randf_range(18, 24), 13)


func _ridge() -> void:
	for i in 49:
		var a := _random.randf_range(-14, 14)
		var b := 0.90 - 2.77 * i / 48.0
		var p := _scalp(0.0, b) + Vector3.RIGHT * a
		var n := Vector3(0, cos(b), sin(b))
		var rake := Vector3(0, sin(b), -cos(b))
		var height := _random.randf_range(27, 47) * (1.0 - 0.78 * smoothstep(0.0, 1.9, -b))
		var end := p + n * height + rake * _random.randf_range(24, 55)
		end.x += _random.randf_range(-9, 9)
		_lock(p * 0.84, p + n * height * 0.97, end, 11, 10, Vector3.RIGHT, 6)
