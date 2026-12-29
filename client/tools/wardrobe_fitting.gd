extends SceneTree
## Photograph actual equipped meshes without booting the world or reading a save.
## Run with a display, --script res://tools/wardrobe_fitting.gd -- OUTPUT [ids...].
## Each sheet has slim and heavy triptychs, standing / walking / guard.
## Last row shows thumbnail, whole figure, low light, close-up with a raking
## key, black silhouette and a flat clay material ablation.

const CELL := 240
const VIEWS := [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD]
const KIT := CharacterFactory.EQUIP_PREFIX
const GRID := Vector2i(6, 4)
const OUTFITS := {
	"ferryman": ["reed_hat", "cinder_jack", "bell_bracers", "knot_sash", "ferry_apron",
		"fen_breeches", "rime_greaves", "kiln_torc", "moon_loop_l", "thorn_band_r", "sun_dial_1", "rift_bell_2"],
	"keeper": ["kiln_mantle", "thorn_guards", "toll_belt", "split_kilt", "shard_chausses",
		"tide_chain", "thorn_band_l", "slag_signet_r", "fang_fan_1", "sun_dial_2"],
	"watch": ["plate_girdle", "brass_tassets", "shard_collar", "slag_signet_l", "moon_loop_r",
		"rift_bell_1", "fang_fan_2"],
	"starter": [],
}
var _studio := SubViewport.new()
var _camera := Camera3D.new()
var _key := DirectionalLight3D.new()
var _rim := DirectionalLight3D.new()
var _env := Environment.new()
var _output := ""


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless":
		printerr("A display and an output directory are required")
		quit(1)
		return
	_output = args[0]
	args.remove_at(0)
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		quit(1)
		return
	_studio.size = Vector2i(CELL, CELL)
	_studio.own_world_3d = true
	_studio.msaa_3d = Viewport.MSAA_4X
	_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(_studio)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.environment = _env
	_studio.add_child(_camera)
	_studio.add_child(_key)
	_studio.add_child(_rim)
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.61, 0.66, 0.77)
	_key.light_color = Color(1.0, 0.87, 0.72)
	_rim.light_color = Color(0.57, 0.76, 1.0)
	# The renderer uses allocation order to break ties between opaque draws.
	# Build the layered outfits in their reference order before individual
	# sheets populate the shared pattern cache or set their draw priorities.
	var catalogue := {}
	for id: String in OUTFITS:
		catalogue[id] = {"slot": "outfit"}
	catalogue.merge(CharacterFactory.equipment_registry().pieces)
	catalogue.merge(WardrobeGear.PIECES)
	for id in args:
		if id not in catalogue:
			printerr("Unknown piece %s" % id)
			quit(1)
			return
	for id: String in catalogue:
		if not args.is_empty() and id not in args:
			continue
		if not await _sheet(id, catalogue[id].slot):
			printerr("No complete sheet for %s" % id)
			quit(1)
			return
		print("FITTED ", id)
	quit(0)


func _sheet(id: String, slot: String) -> bool:
	var outfit := slot == "outfit"
	var sheet := Image.create_empty(CELL * GRID.x, CELL * (3 if outfit else GRID.y), false, Image.FORMAT_RGB8)
	var side := -1.0 if slot in ["ring_r", "trinket_2"] else 1.0
	for heavy in [false, true]:
		var recipe := _recipe(heavy)
		var looks := {}
		if outfit:
			for item: String in OUTFITS[id]:
				looks[WardrobeGear.PIECES[item].slot] = item
		elif id in WardrobeGear.PIECES:
			looks[slot] = id
		elif id != "loincloth_ragged":
			recipe.equipment[slot] = id
		if slot == "pelvis":
			recipe.equipment.erase("legs")
		if slot == "feet":
			recipe.equipment.erase("feet")
			if id not in WardrobeGear.PIECES:
				recipe.equipment[slot] = id
		var person := CharacterFactory.build(recipe, looks)
		_studio.add_child(person)
		person.get_node("BreathingIdle").freeze_at()
		var skeleton := CharacterFactory.find_skeleton(person)
		var piece := skeleton.get_node_or_null(KIT + id) as MeshInstance3D
		if not outfit and (piece == null or not piece.visible):
			return false
		# Pin the order at multisampled edges against the imported clothing.
		# The original sheets drew the kit before the procedural pieces.
		if id in WardrobeGear.PIECES:
			for i in piece.mesh.get_surface_count():
				piece.get_active_material(i).render_priority = 1
		var walk := WalkLocomotion.new()
		walk.bind(person)
		for pose in 3:
			if pose == 1:
				walk.apply_phase(PI * 0.54)
			if pose == 2:
				_guard(skeleton)
			skeleton.force_update_all_bone_transforms()
			var bounds := AABB(Vector3(-0.5, 0.05, -0.5), Vector3(1, 1.65, 1)) if outfit else _worn_box(skeleton, piece, slot)
			var span := maxf(bounds.size[bounds.get_longest_axis_index()] * 1.26, 0.085)
			var focus := bounds.get_center()
			for angle in 3:
				var direction: Vector3 = VIEWS[angle]
				direction.x *= side
				_aim(focus, span, direction)
				await _record(sheet, angle + (3 if heavy else 0), pose)
			if pose == 0 and not heavy and not outfit:
				await _details(sheet, focus, span, side, piece, id)
		walk.free()
		person.free()
	return sheet.save_jpg(_output.path_join(id + ".jpg"), 0.94) == OK


static func _recipe(heavy: bool) -> Dictionary:
	return {
		"version": 3,
		"skin": "skin_male_light",
		"shapes": {"body_heavy" if heavy else "body_slim": 1.2},
		"equipment": {"torso": "shirt_ragged", "legs": "pants_wool", "feet": "shoes_cloth"},
	}


## The client has a walk driver but no playable melee stance. Pose a staggered
## guard on those planted legs with the leading forearm high and the rear hand
## drawn towards the chest. Only the capture rig writes these rotations.
static func _guard(skeleton: Skeleton3D) -> void:
	for side: String in ["l", "r"]:
		var left := side == "l"
		_point(skeleton, "upperarm_" + side, Vector3(0.25 if left else -0.32, -0.76, 0.72 if left else 0.32))
		_point(skeleton, "lowerarm_" + side, Vector3(-0.45 if left else 0.38, 0.84, 0.64 if left else 0.41))


static func _point(skeleton: Skeleton3D, bone_name: String, direction: Vector3) -> void:
	var bone := skeleton.find_bone(bone_name)
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis
	var rotation := skeleton.get_bone_pose_rotation(bone)
	var desired := (parent.inverse() * direction).normalized()
	skeleton.set_bone_pose_rotation(bone, (Quaternion(rotation * Vector3.UP, desired) * rotation).normalized())


static func _worn_box(skeleton: Skeleton3D, piece: MeshInstance3D, slot: String) -> AABB:
	# The body is only a scale reference. Frame the dressed part itself,
	# tracking even a swinging finger, and one side of a pair of cuffs.
	var points := CharacterFactory.cpu_skin(skeleton, piece)
	var box := AABB()
	for point in points:
		if slot == "hands" and point.x < 0:
			continue
		box = AABB(point, Vector3.ONE * 0.0001) if not box.has_volume() else box.expand(point)
	return box


func _aim(focus: Vector3, span: float, direction: Vector3, energy := 1.0) -> void:
	_env.background_color = Color("292b32")
	_camera.size = span
	_camera.look_at_from_position(focus + direction.normalized() * 3.0, focus)
	_key.basis = _camera.basis * Basis.from_euler(Vector3(-0.53, 0.63, 0.0))
	_rim.basis = _camera.basis * Basis.from_euler(Vector3(-0.25, -2.04, 0.0))
	_key.light_energy = energy * 2.1
	_rim.light_energy = energy * 1.7
	_env.ambient_light_energy = energy * 0.66


func _details(sheet: Image, focus: Vector3, span: float, side: float, piece: MeshInstance3D, id: String) -> void:
	var picture := GarmentPicture.new()
	picture.setup(id)
	root.add_child(picture)
	picture.take()
	await RenderingServer.frame_post_draw
	var icon := picture.get_texture().get_image()
	icon.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
	var bg := Image.create_empty(CELL, CELL, false, Image.FORMAT_RGBA8)
	bg.fill(Color("231b17"))
	bg.blend_rect(icon, Rect2i(Vector2i.ZERO, icon.get_size()), Vector2i.ZERO)
	bg.convert(Image.FORMAT_RGB8)
	sheet.blit_rect(bg, Rect2i(Vector2i.ZERO, bg.get_size()), Vector2i(0, CELL * 3))
	picture.free()
	var direction := Vector3(0.65 * side, 0.19, 1.0)
	_aim(Vector3(0, 0.90, 0), 2.1, direction)
	await _record(sheet, 1, 3)
	_aim(focus, span, direction, 0.17)
	await _record(sheet, 2, 3)
	_aim(focus, span, direction)
	_key.rotate_y(-1.6)
	await _record(sheet, 3, 3)
	_aim(focus, span, direction, 0.0)
	_env.background_color = Color.WHITE
	piece.layers = 2
	_camera.cull_mask = 2
	await _record(sheet, 4, 3)
	_camera.cull_mask = 1
	piece.layers = 1
	var flat := StandardMaterial3D.new()
	# The original matte waist layers drew before the shirt hem.
	if WardrobeGear.PIECES.get(id, {}).get("slot") in ["legs", "pelvis", "waist"]:
		flat.render_priority = -1
	flat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flat.albedo_color = Color("806e58")
	piece.material_override = flat
	_aim(focus, span, direction)
	_key.rotate_y(-1.6)
	await _record(sheet, 5, 3)
	piece.material_override = null


func _record(sheet: Image, column: int, row: int) -> void:
	_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var frame := _studio.get_texture().get_image()
	frame.convert(Image.FORMAT_RGB8)
	sheet.blit_rect(frame, Rect2i(Vector2i.ZERO, frame.get_size()), Vector2i(column, row) * CELL)
