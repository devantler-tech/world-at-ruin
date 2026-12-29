class_name ViewOptions
extends Node
## Opt-in tuning for the existing spring arm. Keep collision, locomotion and
## the creator's separate portrait camera under their original owners.

var _player: Player
var _speed := 1.0
var _vertical := 1.0
var _fov := 70.0
var _current := 70.0
var _quiet := false
var _eye_height := 0.0
var _eye_y := 0.0


func attach(player: Player) -> void:
	_player = player
	_eye_height = _player._cam_yaw.position.y
	player.add_child(self)
	player.respawned.connect(_recenter)
	# Follow the player's physics step, including its predicted movement path.
	process_physics_priority = player.process_physics_priority + 1
	set_physics_process(false)
	set_process(false)


func apply(speed: int, invert: bool, fov: int, quiet: bool) -> void:
	_speed = speed / 100.0
	_vertical = -1.0 if invert else 1.0
	# Player._process only handles the right stick. Never poll it twice.
	var custom := invert or speed != 100
	_player.set_process(not custom)
	set_process(custom)
	set_process_unhandled_input(custom)
	_quiet = quiet
	_fov = fov
	_current = _fov
	_player._camera.fov = _fov
	_recenter()
	set_physics_process(quiet or fov != 70)


func _recenter() -> void:
	_player._cam_yaw.position.y = _eye_height
	_eye_y = _player.global_position.y


func _process(delta: float) -> void:
	if _player.control_enabled:
		var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
		_turn(stick * Vector2(Player.STICK_LOOK_SPEED_YAW, Player.STICK_LOOK_SPEED_PITCH) * delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _player.control_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn(event.relative * Player.MOUSE_SENS)
		get_viewport().set_input_as_handled()


func _turn(offset: Vector2) -> void:
	_player._cam_yaw.rotation.y -= offset.x * _speed
	var pitch := _player._spring.rotation.x - offset.y * _vertical * _speed
	_player._spring.rotation.x = clampf(pitch, Player.PITCH_MIN, Player.PITCH_MAX)


func _physics_process(delta: float) -> void:
	if _quiet:
		# Ease short vertical steps. A teleport or a respawn must snap immediately.
		var y := _player.global_position.y
		_eye_y = y if absf(_eye_y - y) > 0.8 else lerpf(_eye_y, y, 1.0 - exp(-10.0 * delta))
		_player._cam_yaw.position.y = _eye_height + clampf(_eye_y - y, -0.2, 0.2)
	elif _player.control_enabled:
		var running := _player.sprint_intent() and _player.planar_intent().length() > 0.1
		_current = lerpf(_current, _fov + (8.0 if running else 0.0), minf(6.0 * delta, 1.0))
	_player._camera.fov = _current
