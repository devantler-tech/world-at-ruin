class_name WardrobePortrait
extends SubViewportContainer
## One turntable shared by the body and clothing screens. A separate world
## keeps cave walls out of the way, even as the view turns.

## Project the contact shadow onto the stage as the camera moves.
signal framing(floor_weight: float)

const TRAVEL := 0.18
const IDLE_INTERVAL := 1.0 / 15.0
const FLOOR := 0.945
const SOLE := Vector3(0, -0.05, 0)

static var _eye_shifts: Dictionary[StringName, Vector3] = {}
static var _head_bind := Basis.IDENTITY

var ground_position := Vector2(0.5, FLOOR)
var ground_scale := 1.0

var _studio := SubViewport.new()
var _camera := Camera3D.new()
var _body: Node3D
var _rig: Skeleton3D
var _idle: BreathingIdle
var _elapsed := 0.0
var _angle := 0.0
var _piece := ""
var _detail := false
var _slot := ""
var _target := Vector3.ZERO
var _yaw := 0.0
var _full_size := 2.0
var _move: Tween
var _settling := 0


func setup() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_studio.transparent_bg = true
	_studio.own_world_3d = true
	_studio.msaa_3d = Viewport.MSAA_2X
	add_child(_studio)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_studio.add_child(_camera)
	_camera.make_current()
	# Keep the key and rim camera-relative. Turning to see a cuff from
	# behind should never leave the surface entirely in shadow.
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("7c90ad")
	env.ambient_light_energy = 0.65
	world.environment = env
	_studio.add_child(world)
	_light(Vector3(-29, -54, 0), Color("ffe5cc"), 1.62)
	_light(Vector3(-16, 130, 0), Color("8bd8ff"), 2.2)
	resized.connect(_resize)
	set_process(false)


func _light(tilt: Vector3, tint: Color, strength: float) -> void:
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = tilt
	lamp.light_color = tint
	lamp.light_energy = strength
	_camera.add_child(lamp)


func dress(recipe: Dictionary, session: Dictionary) -> void:
	var clock := _idle.current_time() if _idle != null else -1.0
	if _body != null:
		_body.free()
	_body = CharacterFactory.build(recipe, session)
	_studio.add_child(_body)
	_rig = CharacterFactory.find_skeleton(_body)
	_idle = _body.get_node("BreathingIdle")
	if clock >= 0:
		_idle.synchronize_to(clock)
	_idle.set_process(not _detail)
	_redraw(ArchetypePortrait.SETTLE_FRAMES)
	if _slot.is_empty() and not _detail:
		_aim(false)


func shape(shape_name: String, value: float) -> void:
	CharacterFactory.set_shape_weight(_body, shape_name, value)
	if _eye_shifts.has(shape_name) and _slot.is_empty():
		_aim(false)
	_redraw(2)


func turn(direction: int) -> void:
	_angle += direction * PI / 4.0
	_aim()


func whole(reset_angle := false) -> void:
	if reset_angle:
		_angle = 0.0
	inspect("", false)


func inspect(piece: String, detail: bool, slot := "") -> void:
	_slot = slot
	_piece = piece
	_detail = detail and not piece.is_empty()
	# Only a deliberate inspection should hold the finger or cuff still.
	_idle.set_process(not _detail)
	_aim()


func _resize() -> void:
	# At UHD the model alone would occupy a 1690 × 1872 multisampled
	# render target. Keep a 1080p-equivalent portrait there, while every
	# letter, icon, focus edge and control still draws at native resolution.
	stretch_shrink = 2 if size.y >= 1600 and size.x >= 1400 else 1
	if _rig != null:
		_aim(false)


func _joint(bone: String) -> Vector3:
	return _rig.global_transform * _rig.get_bone_global_pose(_rig.find_bone(bone)).origin


## Age, build and heritage move the sockets without moving the head joint.
## Read the small eye surface once for the shared kit. Its two symmetric
## spheres give the midpoint of both sockets, even as their radii change.
static func _remember_sockets(body: MeshInstance3D, head: int) -> void:
	var mesh := body.mesh as ArrayMesh
	if mesh.has_meta("sockets"):
		mesh = mesh.get_meta("sockets")
	var origin := _midpoint(mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX])
	var shapes := mesh.surface_get_blend_shape_arrays(1)
	for i in shapes.size():
		var shift := _midpoint(shapes[i][Mesh.ARRAY_VERTEX])
		if mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
			shift -= origin
		if not shift.is_zero_approx():
			_eye_shifts[mesh.get_blend_shape_name(i)] = shift
	for bind in body.skin.get_bind_count():
		if body.skin.get_bind_name(bind) == &"head" or body.skin.get_bind_bone(bind) == head:
			_head_bind = body.skin.get_bind_pose(bind).basis
			break


static func _midpoint(points: PackedVector3Array) -> Vector3:
	var bounds := AABB(points[0], Vector3.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	return bounds.get_center()


func _face_shift() -> Vector3:
	var body := CharacterFactory.find_skinned_mesh(_rig)
	var head := _rig.find_bone("head")
	if _eye_shifts.is_empty():
		_remember_sockets(body, head)
	var shift := Vector3.ZERO
	for key in _eye_shifts:
		shift += _eye_shifts[key] * body.get_blend_shape_value(body.find_blend_shape_by_name(key))
	return _rig.global_transform.basis * _rig.get_bone_global_pose(head).basis * _head_bind * shift


func _aim(animate := true) -> void:
	# Measure the posed body, not the bind pose. Ankle height is fixed by
	# CharacterFactory even when the recipe changes the length of the legs.
	var head := _joint("head")
	var shift := _face_shift()
	var rise := maxf(shift.y, 0.0)
	# Crown clearance includes the tallest crest at maximum head scale.
	var crown := head.y + rise + 0.22
	_full_size = (crown - SOLE.y) / (2.0 * FLOOR - 1.0)
	var height := _full_size
	var point := Vector3(0, (crown + SOLE.y) * 0.5, 0)
	var yaw := 0.18
	var fit_width := maxf(1.0, size.y / maxf(size.x, 1.0))
	match _slot:
		"head":
			point = head + shift
			height = 0.66 * fit_width
		"neck":
			point = _joint("neck_01")
			height = 0.62 * fit_width
		"torso":
			point = (head + Vector3.UP * rise).lerp(_joint("pelvis"), 0.445)
			height = 1.085 * fit_width + rise
		"hands":
			point = _joint("hand_l").lerp(_joint("hand_r"), 0.5)
			height = 0.88 * fit_width
		"waist":
			point = _joint("spine_01")
			height = 0.62 * fit_width
		"pelvis":
			point = _joint("pelvis") - Vector3.UP * 0.13
			height = 0.93 * fit_width
		"legs":
			point = _joint("pelvis") * 0.59
			height = maxf(0.82 * fit_width, point.y * 2.45)
		"feet":
			point = Vector3(0, 0.19, 0.03)
			height = 0.78 * fit_width
		"ring_l", "ring_r":
			var side := _slot.right(1)
			point = _joint("ring_01_" + side).lerp(_joint("ring_02_" + side), 0.5)
			height = 0.30 * fit_width
			yaw = 1.05 if side == "l" else -1.05
		"trinket_1", "trinket_2":
			var side := "l" if _slot == "trinket_1" else "r"
			point = _joint("upperarm_" + side).lerp(_joint("lowerarm_" + side), 0.65)
			height = 0.48 * fit_width
			yaw = 0.75 if side == "l" else -0.75
	if _detail and _inspect_mesh(yaw + _angle, fit_width, animate):
		return
	_travel(point, height, yaw + _angle, animate)


func _inspect_mesh(yaw: float, fit_width: float, animate: bool) -> bool:
	var worn := _rig.get_node_or_null(CharacterFactory.EQUIP_PREFIX + _piece) as MeshInstance3D
	if worn == null:
		return false
	var points := CharacterFactory.cpu_skin(_rig, worn)
	if points.is_empty():
		return false
	var bounds := AABB(points[0], Vector3.ZERO)
	for vertex in points:
		bounds = bounds.expand(vertex)
	# A swept circle keeps the silhouette inside the frame through a full
	# turn, without zooming out to fit the empty corners of a round brim.
	var centre := bounds.get_center()
	var radius := 0.0
	for vertex in points:
		var offset := vertex - centre
		radius = maxf(radius, Vector2(offset.x, offset.z).length())
	var extent := maxf(radius * 2.0 * fit_width, bounds.size.y)
	_travel(_rig.global_transform * centre, maxf(0.13, extent * 1.15), yaw, animate)
	return true


func _travel(point: Vector3, height: float, yaw: float, animate: bool) -> void:
	# Interrupt at the displayed pose if the player scrolls through several
	# groups. Never queue trips through every intervening body part.
	if _move != null:
		_move.kill()
	if not animate:
		_pose(point, height, yaw)
		return
	var from_point := _target
	var from_height := _camera.size
	var from_yaw := _yaw
	_move = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_move.tween_method(func(t: float) -> void:
		_pose(from_point.lerp(point, t), lerpf(from_height, height, t),
			lerp_angle(from_yaw, yaw, t)), 0.0, 1.0, TRAVEL)


func _pose(point: Vector3, height: float, yaw: float) -> void:
	_target = point
	_yaw = yaw
	_camera.size = height
	_camera.position = point + Vector3(0, 0.22, 3.0).rotated(Vector3.UP, yaw)
	_camera.look_at(point, Vector3.UP)
	ground_position = _projection(SOLE)
	ground_scale = _full_size / height
	framing.emit(1.0 - smoothstep(0.96, 1.08, ground_position.y))
	_redraw(1)


func sole(side: String) -> Vector2:
	var mid := _joint("foot_" + side).lerp(_joint("ball_" + side), 0.5)
	mid.y = SOLE.y
	return _projection(mid)


func _projection(point: Vector3) -> Vector2:
	var local := _camera.to_local(point)
	return Vector2(0.5, 0.5) + Vector2(local.x * size.y / maxf(size.x, 1.0), -local.y) / _camera.size


func _redraw(frames: int) -> void:
	_studio.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_settling = maxi(_settling, frames)
	set_process(true)


func _process(delta: float) -> void:
	if _settling > 0:
		_settling -= 1
		return
	# Travel and edits still draw every frame. The idle clock keeps running
	# at full speed. About 64 portraits cover each quiet 4.3 second breath.
	_elapsed += delta
	_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _detail:
		set_process(false)
	elif _elapsed >= IDLE_INTERVAL:
		_elapsed = fmod(_elapsed, IDLE_INTERVAL)
		_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
