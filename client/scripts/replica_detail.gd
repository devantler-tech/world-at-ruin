extends RefCounted
## Only the fitted skin and trousers lost their distance levels when the
## outfit cut away covered triangles. The other meshes keep their native LODs.
## Share the fitted meshes between visitors. Each keeps its own skeleton.

const ReplicaBody := preload("res://scripts/replica_body.gd")
# Maximum simplification errors in kit metres. Switch at less than a
# projected pixel, with a little room to move back without switching again.
const ERRORS := [0.008, 0.016, 0.026, 0.05]
const PIXELS_PER_METRE := [75.0, 51.0, 31.0, 17.0]
const HYSTERESIS := 1.06

var _skin: Part
var _trousers: Part
var _camera := Transform3D.IDENTITY
var _scale := INF
var _perspective := false


## A camera can move or zoom between packets, including in a quiet zone.
## A stationary camera and an unchanged store need no traversal.
func refresh(viewport: Viewport, bodies: Dictionary, changed: bool) -> void:
	var camera := viewport.get_camera_3d()
	var eye := camera.get_camera_transform() if camera != null else Transform3D.IDENTITY
	var perspective := camera != null and camera.projection != Camera3D.PROJECTION_ORTHOGONAL
	var scale := INF
	if camera != null:
		scale = viewport.get_visible_rect().size.y * 0.5 * camera.get_camera_projection().y.y
	if not changed and eye == _camera and scale == _scale and perspective == _perspective:
		return
	_camera = eye
	_scale = scale
	_perspective = perspective
	for body: ReplicaBody in bodies.values():
		if body.kind != WireCodec.ENTITY_PLAYER or not body.visible:
			continue
		var pixels := scale
		if perspective:
			var depth := eye.basis.z.dot(eye.origin - body.chest())
			pixels /= maxf(depth, camera.near)
		var level := body.detail_level
		while level < ERRORS.size() and pixels < PIXELS_PER_METRE[level]:
			level += 1
		while level > 0 and pixels > PIXELS_PER_METRE[level - 1] * HYSTERESIS:
			level -= 1
		if level == body.detail_level and _skin != null:
			continue
		var rig := CharacterFactory.find_skeleton(body)
		var skin := CharacterFactory.find_skinned_mesh(rig)
		var trousers := rig.get_node(CharacterFactory.EQUIP_PREFIX + "pants_wool") as MeshInstance3D
		# Prepare on the first join. No mesh building as the camera moves.
		if _skin == null:
			_skin = Part.new(skin)
			_trousers = Part.new(trousers)
		_skin.apply(skin, level)
		_trousers.apply(trousers, level)
		body.detail_level = level


class Part:
	var meshes: Array[Mesh] = []
	var weights := PackedFloat32Array()

	func _init(item: MeshInstance3D) -> void:
		meshes.append(item.mesh)
		for index in item.get_blend_shape_count():
			weights.append(item.get_blend_shape_value(index))
		# Only the fixed outfit's blend weights are baked, never a pose.
		var fitted := item.bake_mesh_from_current_blend_shape_mix()
		if fitted == null:
			return
		var builder := ImporterMesh.new()
		for s in fitted.get_surface_count():
			builder.add_surface(Mesh.PRIMITIVE_TRIANGLES, fitted.surface_get_arrays(s))
		builder.generate_lods(60.0, 25.0, [])
		# A build without a simplifier can still show the original outfit.
		if builder.get_surface_lod_count(0) == 0:
			return
		var previous := PackedInt32Array()
		previous.resize(fitted.get_surface_count())
		previous.fill(-1)
		for error: float in ERRORS:
			var selected := previous.duplicate()
			for s in selected.size():
				for i in builder.get_surface_lod_count(s):
					if builder.get_surface_lod_size(s, i) > error:
						break
					selected[s] = i
			if selected == previous:
				meshes.append(meshes.back())
				continue
			previous = selected
			var mesh := ArrayMesh.new()
			for s in fitted.get_surface_count():
				var arrays := builder.get_surface_arrays(s)
				if selected[s] >= 0:
					arrays[Mesh.ARRAY_INDEX] = builder.get_surface_lod_indices(s, selected[s])
				# Index buffers alone leave the full vertex stream to skin.
				# Drop unreferenced vertices, preserving UVs and bone weights.
				var tool := SurfaceTool.new()
				tool.create_from_arrays(arrays)
				tool.deindex()
				tool.index()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tool.commit_to_arrays())
				mesh.surface_set_material(s, item.get_active_material(s))
			meshes.append(mesh)

	func apply(item: MeshInstance3D, level: int) -> void:
		if level >= meshes.size() or item.mesh == meshes[level]:
			return
		item.mesh = meshes[level]
		# Replacing a mesh resets its blend weights. Restore the exact
		# original fit when a visitor comes back into close view.
		if level == 0:
			for i in weights.size():
				item.set_blend_shape_value(i, weights[i])
