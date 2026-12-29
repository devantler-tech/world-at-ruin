extends Node
## Measure the real camera against the kit. Advance its tweens explicitly so
## a slow headless run can still sample the middle of an interrupted move.

const ANCHORS := {
	"head": "head", "neck": "neck_01", "torso": "clavicle_r", "hands": "hand_l",
	"waist": "spine_01", "pelvis": "pelvis", "legs": "calf_r", "feet": "foot_r",
	"ring_l": "ring_01_l", "ring_r": "ring_01_r",
	"trinket_1": "lowerarm_l", "trinket_2": "lowerarm_r",
}
const WORN := {"ring_l": "moon_loop_l", "head": "reed_hat"}

var _portrait := WardrobePortrait.new()
var _problem := ""


func _ready() -> void:
	add_child(_portrait)
	_portrait.size = Vector2(352, 390)
	_portrait.setup()
	_check(_portrait._studio.own_world_3d, "preview can be obstructed by the cave")
	var warm := false
	var cool := false
	for lamp in _portrait._camera.get_children():
		if lamp is DirectionalLight3D and lamp.light_energy > 0:
			warm = warm or lamp.light_color.r > lamp.light_color.b
			cool = cool or lamp.light_color.b > lamp.light_color.r
	_check(warm and cool, "turning loses the warm key or cool rim")
	for shape: String in ["body_slim", "body_heavy"]:
		var recipe: Dictionary = CharacterFactory.load_recipe("res://recipes/wanderer.json")
		recipe.shapes = {shape: 1.2}
		_portrait.dress(recipe, WORN)
		# Let the fresh meshes settle before checking the camera.
		await _check_settles()
		_check_travel()
		for slot: String in WORN:
			_check_inspect(slot, WORN[slot])
			await _check_settles()
		_portrait.whole(true)
		_finish()
		await _check_settles()
	_check_high_crown()
	_check_idle_redraws()
	if not _problem.is_empty():
		print("TEST FAIL — " + _problem)
		get_tree().quit(1)
		return
	print("TEST PASS — wardrobe camera travels, turns and rests on both fitting bodies")
	get_tree().quit(0)


func _check_idle_redraws() -> void:
	_portrait._detail = false
	_portrait._elapsed = 0.0
	_portrait._settling = 0
	var draws := 0
	for tick in 60:
		_portrait._process(1.0 / 60.0)
		if _portrait._studio.render_target_update_mode == SubViewport.UPDATE_ONCE:
			draws += 1
	_check(draws == 15, "expected 15 redraws per quiet second")
	_portrait.turn(1)
	_finish()
	_check(_portrait._studio.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "delayed a turn")


## A legal stack of sliders which lifts the crown nearly 30 cm while the
## head joint stays put. Test both a live change and a restored recipe.
func _check_high_crown() -> void:
	var shapes := {
		"body_aged": -0.5, "body_female": 1.2, "body_male": -0.5,
		"head_round": -0.5, "head_square": -0.5, "phenotype_african": 1.2,
		"phenotype_asian": -0.5, "phenotype_caucasian": 1.2,
	}
	var recipe := {"version": 3, "skin": "skin_male_light", "bone_scale": {"head": 1.12}}
	_portrait.dress(recipe, {})
	for key: String in shapes:
		_portrait.shape(key, shapes[key])
	var rig := _portrait._rig
	var body := CharacterFactory.find_skinned_mesh(rig)
	var crown := Vector3.ZERO
	for point in KitAssembly.mixed_vertices(body):
		if point.y > crown.y:
			crown = point
	var head := rig.find_bone("head")
	for bind in body.skin.get_bind_count():
		if body.skin.get_bind_name(bind) == &"head" or body.skin.get_bind_bone(bind) == head:
			crown = rig.global_transform * rig.get_bone_global_pose(head) * body.skin.get_bind_pose(bind) * crown
			break
	_check(crown.y > 1.90 and _inside(crown), "live sliders cropped the crown")
	recipe.shapes = shapes
	_portrait.dress(recipe, {})
	for slot: String in ["", "head", "torso"]:
		_portrait.inspect("", false, slot)
		_finish()
		for step in 8:
			_check(_inside(crown), "restored crown cropped at " + slot)
			_portrait.turn(1)
			_finish()


func _check_travel() -> void:
	var camera := _portrait._camera
	# The opening shot was fitted before the first few breaths. Refit to
	# this tick's head height so both full shots sample the same pose.
	var opening := camera.size
	_portrait.whole(true)
	_finish()
	var full := camera.size
	_check(absf(full - opening) < full / _portrait.size.y, "opening height drifted by a pixel")
	var full_pose := camera.transform
	_portrait.inspect("", false, "feet")
	var interrupted := _portrait._move
	interrupted.custom_step(WardrobePortrait.TRAVEL * 0.5)
	var midway := camera.size
	_check(midway < full, "camera never approached the feet")
	for slot: String in ANCHORS:
		var start := camera.transform
		_portrait.inspect("", false, slot)
		_check(camera.transform == start, "jump entering " + slot)
		_finish()
		_check(camera.size < full, "still showing whole body at " + slot)
		var rig := _portrait._rig
		var point := rig.global_transform * rig.get_bone_global_pose(rig.find_bone(ANCHORS[slot])).origin
		_check(_inside(point), "missed " + slot)
		if slot == "feet":
			_check(camera.size < midway, "camera snapped to the feet in one step")
	_check(not interrupted.is_valid(), "interrupted move still running")
	_portrait.whole(true)
	_finish()
	_check(is_equal_approx(camera.size, full), "full length view did not return")
	_check(camera.transform.is_equal_approx(full_pose), "return displaced the body")
	_check(absf(_portrait.ground_position.y - WardrobePortrait.FLOOR) < 0.01, "feet lost the floor")


func _check_inspect(slot: String, piece: String) -> void:
	_portrait.inspect(piece, false, slot)
	_finish()
	var group_size := _portrait._camera.size
	_portrait.inspect(piece, true, slot)
	_finish()
	_check(_portrait._camera.size < group_size, "Inspect did not move closer to " + piece)
	var rig := _portrait._rig
	var mesh := rig.get_node(CharacterFactory.EQUIP_PREFIX + piece) as MeshInstance3D
	var vertices := CharacterFactory.cpu_skin(rig, mesh)
	_check(not vertices.is_empty(), "nothing to photograph on " + piece)
	for step in 8:
		var before := _portrait._camera.transform
		_portrait.turn(1)
		_finish()
		_check(before != _portrait._camera.transform, "turn had no effect")
		for vertex in vertices:
			if not _inside(rig.global_transform * vertex):
				_check(false, "%s clipped at turn %d" % [piece, step])
				return


func _inside(point: Vector3) -> bool:
	var local := _portrait._camera.to_local(point)
	var half := _portrait._camera.size * 0.5
	return local.z < 0.0 and absf(local.y) < half and absf(local.x) < half * _portrait.size.x / _portrait.size.y


func _finish() -> void:
	_portrait._move.custom_step(WardrobePortrait.TRAVEL * 2.0)


func _check_settles() -> void:
	_check(_portrait._studio.render_target_update_mode != SubViewport.UPDATE_DISABLED, "move did not redraw")
	var clock := _portrait._idle.current_time()
	for frame in ArchetypePortrait.SETTLE_FRAMES + 3:
		await get_tree().process_frame
	var updated := clock != _portrait._idle.current_time()
	var mode := _portrait._studio.render_target_update_mode
	if _portrait._detail:
		_check(not updated and mode == SubViewport.UPDATE_DISABLED, "inspected piece drifted")
	else:
		_check(updated and mode != SubViewport.UPDATE_ALWAYS, "lost the sampled breathing idle")


func _check(ok: bool, message: String) -> void:
	if not ok and _problem.is_empty():
		_problem = message
