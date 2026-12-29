extends Node
## Real stick events drive the existing camera. Look uses one explicit frame
## duration, as in controller_input_test. Physics runs in the scene tree.

var _player := Player.new()
var _view := ViewOptions.new()
var _errors := PackedStringArray()


func _ready() -> void:
	add_child(_player)
	_view.attach(_player)
	_look()
	await get_tree().physics_frame
	await _sprint_and_step()
	if _errors.is_empty():
		print("TEST PASS — look, sprint, quiet steps and respawn respect camera settings")
		get_tree().quit()
	else:
		print("TEST FAIL — ", ", ".join(_errors))
		get_tree().quit(1)


func _look() -> void:
	_view.apply(150, true, 80, false)
	var pitch := _player._spring.rotation.x
	_axis(JOY_AXIS_RIGHT_Y, 1.0)
	_aim_once()
	_equal(_player._spring.rotation.x - pitch, 0.24, "inverted 150% tilt")
	_axis(JOY_AXIS_RIGHT_Y, 0.0)
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	var yaw := _player._cam_yaw.rotation.y
	_player.control_enabled = false
	_aim_once()
	_equal(_player._cam_yaw.rotation.y, yaw, "stick moved while in the menu")
	_player.control_enabled = true
	_aim_once()
	_equal(_player._cam_yaw.rotation.y - yaw, -0.39, "inversion changed horizontal look")
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	_view.apply(100, false, 70, false)
	pitch = _player._spring.rotation.x
	_axis(JOY_AXIS_RIGHT_Y, 1.0)
	_aim_once()
	_equal(_player._spring.rotation.x - pitch, -0.16, "standard tilt after reset")
	_axis(JOY_AXIS_RIGHT_Y, 0.0)


func _aim_once() -> void:
	if _player.is_processing():
		_player._process(0.1)
	if _view.is_processing():
		_view._process(0.1)


func _sprint_and_step() -> void:
	_view.apply(100, false, 80, false)
	_equal(_player._camera.fov, 80.0, "immediate field of view")
	var sprint := InputEventJoypadButton.new()
	sprint.button_index = JOY_BUTTON_LEFT_STICK
	sprint.pressed = true
	Input.parse_input_event(sprint)
	# Above the deadzone, below the player's threshold for a sprint.
	_axis(JOY_AXIS_LEFT_Y, -0.25)
	await get_tree().physics_frame
	_equal(_player._camera.fov, 80.0, "slight stick movement widened the view")
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	await get_tree().physics_frame
	if _player._camera.fov <= 80.0 or _player._camera.fov > 88.0:
		_errors.append("sprint did not widen the chosen field of view")

	var height := _player._cam_yaw.position.y
	_view.apply(100, false, 80, true)
	var before := _player._cam_yaw.global_position.y
	_player.position.y += 0.15
	await get_tree().physics_frame
	_equal(_player._camera.fov, 80.0, "quiet sprint changed the view")
	if _player._cam_yaw.global_position.y <= before or _player._cam_yaw.position.y >= height:
		_errors.append("the camera must follow part of a short rise")
	var release := InputEventJoypadButton.new()
	release.button_index = JOY_BUTTON_LEFT_STICK
	Input.parse_input_event(release)
	_axis(JOY_AXIS_LEFT_Y, 0.0)

	_player.set_respawn_point(_player.position + Vector3.RIGHT)
	_player.respawn()
	_equal(_player._cam_yaw.position.y, height, "nearby respawn carried the previous step")
	_player.position.y += 2.0
	await get_tree().physics_frame
	_equal(_player._cam_yaw.position.y, height, "large teleport left the camera behind")
	_view.apply(100, false, 70, false)
	_equal(_player._camera.fov, 70.0, "field of view after reset")


func _axis(axis: JoyAxis, value: float) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.axis = axis
	motion.axis_value = value
	Input.parse_input_event(motion)
	Input.flush_buffered_events()


func _equal(actual: float, expected: float, label: String) -> void:
	if not is_equal_approx(actual, expected):
		_errors.append("%s (expected %s, got %s)" % [label, expected, actual])
