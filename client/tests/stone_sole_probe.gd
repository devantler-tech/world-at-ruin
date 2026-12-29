extends RefCounted
## Sample the worn shoes, not the capsule or the intended ankle targets.
## Reconstruct the deformed vertices from the original binds and current pose.
var rig: Skeleton3D
var shoes: MeshInstance3D
var vertices: PackedVector3Array
var weights: PackedFloat32Array
var binds: PackedInt32Array
var probes := [[], []]
var bones: Dictionary = {}
var ray := PhysicsRayQueryParameters3D.new()


func _init(actor: Player, world: WorldGen) -> void:
	rig = CharacterFactory.find_skeleton(actor)
	shoes = rig.get_node("Equip_shoes_cloth")
	var oracle := preload("res://tests/equipment_visibility_test.gd").new()
	vertices = oracle._mixed(shoes)
	var fitted: PackedVector3Array = oracle.drawn(rig, shoes)[0]
	oracle.free()
	var arrays := shoes.mesh.surface_get_arrays(0)
	weights = arrays[Mesh.ARRAY_WEIGHTS]
	binds = arrays[Mesh.ARRAY_BONES]
	# Visit every distinct point on the fitted cloth shoes, including
	# vertices just above the sole that can catch the far side of a lip.
	var seen := {}
	for i in fitted.size():
		if seen.has(fitted[i]):
			continue
		seen[fitted[i]] = true
		probes[0 if fitted[i].x > 0 else 1].append(i)
		for j in 4:
			var slot := i * 4 + j
			if weights[slot] > 0.0:
				var bind := binds[slot]
				var bone := shoes.skin.get_bind_bone(bind)
				if bone < 0:
					bone = rig.find_bone(shoes.skin.get_bind_name(bind))
				bones[bind] = bone
	# An additional readback layer includes only the real ground. It
	# leaves the player's collision mask and all shape geometry alone.
	ray.collision_mask = 1 << 30
	for body in [world.get_node("TerrainBody"), world.get_node(WorldGen.GROUND_PLATES_BODY)]:
		body.collision_layer |= ray.collision_mask
	print("Worn shoe vertices ", probes[0].size(), " + ", probes[1].size())


func clearances() -> Vector2:
	var transforms := {}
	for bind: int in bones:
		transforms[bind] = rig.get_bone_global_pose(bones[bind]) * shoes.skin.get_bind_pose(bind)
	var space := rig.get_world_3d().direct_space_state
	var result := Vector2(INF, INF)
	for side in 2:
		for i: int in probes[side]:
			var v := Vector3.ZERO
			for j in 4:
				var slot := i * 4 + j
				if weights[slot] > 0.0:
					var deform: Transform3D = transforms[binds[slot]]
					v += (deform * vertices[i]) * weights[slot]
			v = rig.global_transform * v
			ray.from = v + Vector3.UP
			ray.to = v + Vector3.DOWN * 300.0
			var hit := space.intersect_ray(ray)
			if hit.is_empty():
				return Vector2.INF
			result[side] = minf(result[side], v.y - hit.position.y)
	return result
