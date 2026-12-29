extends "res://tests/boolean_verdict.gd"
## Compare the runtime finish to the imported kit, before any body shaping.

const WorkCloth := preload("res://scripts/work_cloth.gd")


func _ready() -> void:
	var total := 0
	var dyes: Array[Texture2D] = []
	for id: String in ["shirt_ragged", "pants_wool", "boots_worn", "shoes_cloth"]:
		var scene: String = CharacterFactory.equipment_registry().pieces[id].scene
		var raw := (load(CharacterFactory.EQUIPMENT_DIR + scene) as PackedScene).instantiate()
		var imported := CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(raw))
		var source := imported.mesh as ArrayMesh
		var item := CharacterFactory.garment_mesh(id)
		var mesh := item.mesh as ArrayMesh
		var other := CharacterFactory.garment_mesh(id)
		_check(mesh == other.mesh and source != mesh, true, id + " reuse without mutating kit")
		other.free()
		var original := source.surface_get_arrays(0)
		var cut := mesh.surface_get_arrays(0)
		for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
			var kept: int = original[channel].size()
			_check(cut[channel].slice(0, kept) == original[channel], true, id + " fit channel %d" % channel)
			_check(cut[channel].size() > kept, id == "shirt_ragged", id + " extra points %d" % channel)
		var morphs := mesh.surface_get_blend_shape_arrays(0)
		var targets := source.surface_get_blend_shape_arrays(0)
		_check(morphs.size() == targets.size(), true, id + " shape count")
		for index in targets.size():
			var rest: PackedVector3Array = targets[index][Mesh.ARRAY_VERTEX]
			_check(morphs[index][Mesh.ARRAY_VERTEX].slice(0, rest.size()) == rest, true, id + " body fit")
		var finish := item.get_active_material(0) as StandardMaterial3D
		_check(finish.albedo_color == imported.get_active_material(0).albedo_color, true, id + " dye")
		_check(finish.albedo_texture in dyes, false, id + " has its own cut")
		dyes.append(finish.albedo_texture)
		for map: Texture2D in [finish.albedo_texture, finish.normal_texture, finish.roughness_texture]:
			var image := map.get_image()
			_check(image.has_mipmaps(), true, id + " distance filtering")
			total += image.get_data_size()
		_check(finish.grow, false, id + " stays seated")
		_check(mesh.get_surface_count() == 1, true, id + " is drawn once")
		_check(finish.diffuse_mode == BaseMaterial3D.DIFFUSE_LAMBERT_WRAP, true, id + " shared lighting")
		if id == "shirt_ragged":
			_check_hem(source, mesh)
			var dye := finish.albedo_texture.get_image()
			var neck := 0.0
			var chest := 0.0
			for x in range(176, 194):
				for y in range(390, 398):
					neck += dye.get_pixel(x, y).get_luminance()
					chest += dye.get_pixel(x, y + 16).get_luminance()
			_check(neck < 0.85 * chest, true, "shirt binding follows the neckline")
		if id == "boots_worn":
			_check(cut[Mesh.ARRAY_TEX_UV] != original[Mesh.ARRAY_TEX_UV], true, "open up boot leather")
		raw.free()
		item.free()
	_check(total <= 3584 * 1024, true, "starter maps including mipmaps exceed 3.5 MiB")
	# A still picture never needs the 29 fitting poses. A live wearer
	# using the same gear still needs every pose, even beside a picture.
	for id: String in CharacterFactory.WORN_SURFACES.keys() + ["boots_worn"]:
		var picture := GarmentPicture.new()
		picture.setup(id)
		add_child(picture)
		var fresh := CharacterFactory.garment_mesh(id)
		_check(picture.take(), true, id + " photo")
		var icon := picture.garment()
		_check(icon.mesh.get_blend_shape_count() == 0, true, id + " icon retained poses")
		_check(fresh.mesh.get_blend_shape_count() > 0, true, id + " lost wearable poses")
		_check(icon.get_active_material(0) == fresh.get_active_material(0), true, id + " finish")
		var rest := icon.mesh.surface_get_arrays(0)
		var worn := fresh.mesh.surface_get_arrays(0)
		for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_INDEX, Mesh.ARRAY_TEX_UV]:
			_check(rest[channel] == worn[channel], true, id + " changed picture")
		picture.free()
		fresh.free()
	var pair := CharacterFactory.garment_mesh("boots_worn")
	var shafts: WeakRef = weakref(pair.mesh)
	var leather := pair.get_active_material(0)
	pair.free()
	_check(shafts.get_ref() == null, true, "unworn shafts kept after the last picture")
	pair = CharacterFactory.garment_mesh("boots_worn")
	_check(pair.get_active_material(0) == leather, true, "boots repainted after changing outfit")
	pair.free()
	if not _failed:
		print("TEST PASS — shared garment finishes respect kit fit and map budget (%d bytes)" % total)
		get_tree().quit(0)


## The fold repeats the lowest row, turned out over the trousers, near and far.
func _check_hem(source: ArrayMesh, mesh: ArrayMesh) -> void:
	var kit := source.surface_get_arrays(0)
	var points: PackedVector3Array = kit[Mesh.ARRAY_VERTEX]
	var arrays := mesh.surface_get_arrays(0)
	var shirt: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var fold: PackedInt32Array = arrays[Mesh.ARRAY_INDEX].slice(kit[Mesh.ARRAY_INDEX].size())
	var anchors := {}
	for point in fold:
		if anchors.has(point):
			continue
		_check(point >= points.size() and shirt[point].y < 1.0, true, "only waist turns outward")
		var seat := shirt[point] - normals[point] * WorkCloth.HEM_LIFT
		for i in points.size():
			if points[i].distance_to(seat) < 0.0001:
				anchors[point] = i
				break
		_check(anchors.has(point), true, "raised waist clears trousers")
	_check(anchors.size() == shirt.size() - points.size() and not anchors.is_empty(), true, "hem skins only the waist")
	if _failed:
		return
	var rest_only := mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for morph in mesh.surface_get_blend_shape_arrays(0):
		var moved: PackedVector3Array = morph[Mesh.ARRAY_VERTEX]
		for point: int in anchors:
			var lift := shirt[point] - shirt[anchors[point]] if rest_only else Vector3.ZERO
			var gap := moved[point] - moved[anchors[point]] - lift
			_check(gap.length() < 0.0001, true, "hem follows the body")
	var before: Array = RenderingServer.mesh_get_surface(source.get_rid(), 0).get("lods", [])
	var after: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", [])
	_check(after.size() == before.size(), true, "a distant shirt stays simple")
	for level in before.size():
		var added: int = after[level].index_data.size() - before[level].index_data.size()
		_check(added == fold.size() * 2 or added == fold.size() * 4, true, "a distant shirt keeps its hem")
