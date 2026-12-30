class_name EyeMotion
extends Node
## The two eyes share a point of attention. The idle clock survives
## redressing, and already stops for Inspect. Nothing moves the head.

const BLINK_WINDOW := 4.2
const FIXATION := 0.86
const NEAR := 3.65
## Representative upper-lid colours in sRGB. Each value is the average
## of [844,852) x [492,500) on the corresponding 1024 px kit skin.
const PIGMENTS := {
	"skin_female_aged": Vector3(0.688, 0.494, 0.364),
	"skin_female_light": Vector3(0.603, 0.480, 0.414),
	"skin_female_mid": Vector3(0.569, 0.384, 0.300),
	"skin_male_aged": Vector3(0.659, 0.436, 0.290),
	"skin_male_deep": Vector3(0.358, 0.226, 0.167),
	"skin_male_light": Vector3(0.764, 0.475, 0.319),
}

@export_storage var seed: int
@export_storage var _tone: Vector3
var resting_lid := 0.0
var frame := Vector3.ZERO

var _idle: BreathingIdle
var _face: MeshInstance3D
var _observed := -INF
var _aperture := 0.0


static func install(body: Node3D, recipe: Dictionary) -> void:
	var motion := EyeMotion.new()
	motion.name = "EyeMotion"
	motion._tone = PIGMENTS.get(recipe.get("skin", ""), Vector3(0.74, 0.49, 0.35))
	var identity := recipe.duplicate()
	for field in ["comment", "equipment", "version"]:
		identity.erase(field)
	motion.seed = JSON.stringify(identity).hash()
	body.add_child(motion)


## A separate clock window for each event means a pause, skipped frame
## or seek recovers exactly the same gaze. No stateful random stream.
static func _noise(person: int, slot: int, lane: int) -> float:
	return float(hash(Vector3i(person, slot, lane)) & 2147483647) / 2147483647.0


static func _blink(t: float) -> float:
	# Leave the lids together for at least one 15 Hz portrait refresh.
	return smoothstep(0.0, 0.072, t) * (1.0 - smoothstep(0.141, 0.273, t))


static func _fixation(person: int, slot: int) -> Vector2:
	# Offsets in units of eyeball radius. Never roll the iris to the edge.
	return Vector2(_noise(person, slot, 4) - 0.5, _noise(person, slot, 5) - 0.5) * Vector2(0.26, 0.115)


static func sample(seconds: float, person: int) -> Vector3:
	var slot := floori(seconds / BLINK_WINDOW)
	var since := seconds - slot * BLINK_WINDOW - 0.34 - 2.98 * _noise(person, slot, 0)
	var closed := _blink(since)
	if _noise(person, slot, 1) < 0.155:
		closed += _blink(since - 0.317 - 0.101 * _noise(person, slot, 2))
	var stop := floori(seconds / FIXATION)
	var elapsed := seconds - stop * FIXATION - 0.08 - 0.59 * _noise(person, stop, 3)
	var gaze := _fixation(person, stop - 1).lerp(_fixation(person, stop), smoothstep(0.0, 0.052, elapsed))
	return Vector3(gaze.x, gaze.y, closed)


func _ready() -> void:
	set_process(false)
	get_parent().ready.connect(_mounted, CONNECT_ONE_SHOT)


func _mounted() -> void:
	# A packed visitor has its own bones and idle. Resolve both after
	# instantiation, sharing one iris chart and one draw for both eyes.
	_idle = get_parent().get_node("BreathingIdle")
	var identity := String(get_parent().get_meta("skin", ""))
	resting_lid = FaceFinish.LIDS[FaceFinish.FACES.get(identity, 0)]
	_face = CharacterFactory.find_skinned_mesh(CharacterFactory.find_skeleton(get_parent()))
	if _face.mesh.get_surface_count() < 2:
		set_process(false)
		return
	var source := _face.mesh.surface_get_material(1) as StandardMaterial3D
	# Packed visitors keep their original, inexpensive eye material in
	# the distance mesh. The near cut carries the shader on its surface.
	if source != null and (owner == null or get_viewport() is SubViewport):
		# A helmet covers the locks, leaving the original socket mesh.
		_face.set_surface_override_material(1, Haircut.finish(source))
	set_process(false)
	# A still roster portrait should never catch someone mid-blink.
	if get_viewport().get_parent() is ArchetypePortrait:
		frame = Vector3(0, 0, resting_lid)
		_face.set_instance_shader_parameter(&"eyelid_tone", _tone)
		_face.set_instance_shader_parameter(&"eye_pose", frame)
		return
	# Dormant in the world except for five distance checks per second.
	# The turntable's orthographic camera is always nearby.
	var check := get_parent().get_node("Haircut") as Timer
	check.wait_time = 0.2
	check.timeout.connect(_check_distance)
	_check_distance()
	if not get_viewport().get_parent() is WardrobePortrait:
		check.start()


func _check_distance() -> void:
	var camera := get_viewport().get_camera_3d()
	var head := _face.global_position + Vector3.UP * 1.5
	var near := false
	if camera != null:
		near = camera.global_position.distance_squared_to(head) < NEAR * NEAR
		if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
			near = camera.size <= 3.0 or get_viewport().get_parent() is WardrobePortrait
	if near and not is_processing():
		_face.set_instance_shader_parameter(&"eyelid_tone", _tone)
		set_process(true)
		synchronize_to(_idle.current_time())
	elif not near and is_processing():
		set_process(false)
		_face.set_instance_shader_parameter(&"eye_pose", Vector3.ZERO)
		_observed = -INF
		frame = Vector3.ZERO


func _process(_delta: float) -> void:
	if _observed != _idle.current_time() or _aperture != resting_lid:
		synchronize_to(_idle.current_time())


func synchronize_to(seconds: float) -> Vector3:
	var pose := sample(seconds, seed)
	pose.z = lerpf(resting_lid, 1.0, pose.z)
	if _observed == -INF or pose != frame:
		_face.set_instance_shader_parameter(&"eye_pose", pose)
	_observed = _idle.current_time()
	_aperture = resting_lid
	frame = pose
	return pose
