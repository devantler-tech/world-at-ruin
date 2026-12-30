class_name GarmentFit
extends RefCounted
## Cloth clearance for the two fitted kit pieces (#1985). The original
## binding puts the inside calf and the sleeve seam almost on the skin.
## Muscle targets and a bent knee can then carry the skin through the cloth.

static var _bindings := {}
static var _worn := {}


## Cut the ease into the garment's inverse binds, once per piece. The kit
## weights blend it out at neighbouring joints. Every target still uses its
## original deltas and the same bones, including after clothing changes.
static func wear(skeleton: Skeleton3D, id: String, garment: MeshInstance3D) -> void:
	if id != "shirt_ragged" and id != "pants_wool":
		return
	var pattern := garment.mesh as ArrayMesh
	if pattern not in _worn:
		_worn[pattern] = _mount(id, pattern)
	GarmentLayers._swap(garment, _worn[pattern])
	if id not in _bindings:
		var cut := garment.skin.duplicate() as Skin
		for i in cut.get_bind_count():
			var bone := cut.get_bind_name(i)
			if bone == &"":
				bone = skeleton.get_bone_name(cut.get_bind_bone(i))
			var ease := _allowance(id, bone)
			if ease != Transform3D.IDENTITY:
				cut.set_bind_pose(i, cut.get_bind_pose(i) * ease)
		_bindings[id] = cut
	garment.skin = _bindings[id]


static func _allowance(id: String, bone: StringName) -> Transform3D:
	var ease := Transform3D.IDENTITY
	if id == "pants_wool":
		if bone in [&"calf_l", &"calf_r"]:
			# At full muscle the inner calf breaks through by up to 3.7 mm.
			# Leave that much room around the shin, keeping the leg length.
			var axis := Vector3(0.158 if bone == &"calf_l" else -0.158, 0, 0.026)
			ease.basis = Basis.from_scale(Vector3(1.05, 1, 1.05))
			ease.origin = axis - ease.basis * axis
	elif bone in [&"upperarm_l", &"upperarm_r", &"clavicle_l", &"clavicle_r"]:
		# Open the back of each sleeve around the upper arm.
		ease.basis.z.z = 1.09
		ease.origin.z = -0.0038
	elif bone == &"spine_03":
		# Let the rear panel follow the sleeve. Taper to the neckline
		# (1.38 m) so the shoulder seam still meets the neck.
		ease.basis.x.x = 1.02
		ease.basis.z.z = 1.027
		ease.basis.y.z = 0.018
		ease.origin.z = -1.38 * ease.basis.y.z
	return ease


## The imported reductions bridge the moving sleeve, shoulder and knee
## with long chords, cutting straight through the wearer. Retain the kit
## triangles there. Godot simplifies only the rest, locking the open edges
## of the cut. The result uses one index list on the same surface.
static func distant(id: String, arrays: Array) -> Dictionary:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var fixed := PackedInt32Array()
	var rest := PackedInt32Array()
	for i in range(0, index.size(), 3):
		var keep := false
		for k in 3:
			var p := points[index[i + k]]
			if id == "shirt_ragged":
				var seam := p.y > 1.16 and absf(p.x) > 0.11 and absf(p.x) < 0.2
				var collar := p.y > 1.25 and absf(p.x) < 0.08 and p.z > 0.04
				keep = (p.z < 0.02 and (p.y > 1.31 or seam)) or collar
			else:
				# Preserve the rear calf and both sides of the knee fold.
				keep = p.y > 0.28 and p.y < 0.535 and (p.z < 0.035 or p.y > 0.42)
			if keep:
				break
		if keep:
			fixed.append_array(index.slice(i, i + 3))
		else:
			rest.append_array(index.slice(i, i + 3))
	if rest.is_empty():
		return {}
	var chart := _simplify(arrays, rest)
	if chart.get_surface_lod_count(0) == 0:
		return {}
	var reduced := chart.get_surface_lod_indices(0, 0)
	reduced.append_array(fixed)
	# Defer to at least the same projected error as the body reduction.
	return {maxf(0.008, chart.get_surface_lod_size(0, 0)): reduced}


## Only the worn copy needs the fitted levels. The original, including
## its lifted hem, remains available for garment pictures and inspection.
static func _mount(id: String, source: ArrayMesh) -> ArrayMesh:
	var arrays := source.surface_get_arrays(0)
	var levels := shirt_lods(arrays) if id == "shirt_ragged" else distant(id, arrays)
	var copy := source.duplicate() as ArrayMesh
	copy.clear_surfaces()
	copy.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays,
		source.surface_get_blend_shape_arrays(0), levels,
		source.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	copy.surface_set_material(0, source.surface_get_material(0))
	copy.surface_set_name(0, source.surface_get_name(0))
	copy.set_meta("cloth_lods", levels)
	return copy


## The follow view needs the collar and both sleeves in full. At the two
## farther distances retain the rear shoulder arch, then reduce the sleeve,
## front and folded hem together. All levels share one vertex buffer.
static func shirt_lods(arrays: Array) -> Dictionary:
	var levels := distant("shirt_ragged", arrays)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var shoulder := PackedInt32Array()
	var panel := PackedInt32Array()
	for i in range(0, index.size(), 3):
		var centre := (points[index[i]] + points[index[i + 1]] + points[index[i + 2]]) / 3.0
		if centre.y > 1.23 and absf(centre.x) > 0.105 and centre.z < -0.038:
			shoulder.append_array(index.slice(i, i + 3))
		else:
			panel.append_array(index.slice(i, i + 3))
	var chart := _simplify(arrays, panel)
	for step in range(1, mini(3, chart.get_surface_lod_count(0))):
		var reduced := chart.get_surface_lod_indices(0, step)
		reduced.append_array(shoulder)
		levels[0.021 if step == 1 else 0.05] = reduced
	return levels


static func _simplify(arrays: Array, rest: PackedInt32Array) -> ImporterMesh:
	var panel := arrays.duplicate()
	panel[Mesh.ARRAY_INDEX] = rest
	panel[Mesh.ARRAY_BONES] = null
	panel[Mesh.ARRAY_WEIGHTS] = null
	var chart := ImporterMesh.new()
	chart.add_surface(Mesh.PRIMITIVE_TRIANGLES, panel)
	chart.generate_lods(25.0, 180.0, [])
	if chart.get_surface_arrays(0)[Mesh.ARRAY_VERTEX] != arrays[Mesh.ARRAY_VERTEX]:
		# A split at a seam would point outside the shared buffer.
		chart.clear()
		chart.add_surface(Mesh.PRIMITIVE_TRIANGLES, panel)
	return chart
