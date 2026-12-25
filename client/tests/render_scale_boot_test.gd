extends DelayedBootScenario
## The 3D world has a pixel limit on large windows, and the running game follows a resize.


func _ready() -> void:
	var expected := {
		Vector2i(1280, 720): 1.0,
		Vector2i(1600, 900): 1.0,
		Vector2i(1920, 1080): 1.0,
		Vector2i(2560, 1440): 0.75,
		Vector2i(3840, 2160): 0.5,
	}
	for size: Vector2i in expected:
		if not is_equal_approx(RenderScale.for_size(size), expected[size]):
			_fail("%s is drawn at %.3f, not %.3f" % [size, RenderScale.for_size(size), expected[size]])
			return
	get_tree().root.size = Vector2i(2560, 1440)
	_boot("render_scale_boot_test")


func _physics_process(_delta: float) -> void:
	if not _advance() or _ticks < 3:
		return
	set_physics_process(false)
	if not _scale_is(0.75, "at 2560×1440"):
		return
	get_tree().root.size = Vector2i(1280, 720)
	await get_tree().process_frame
	if not _scale_is(1.0, "after shrinking to 1280×720"):
		return
	_finish("the 3D world is drawn with at most 1920×1080 pixels and follows a resize")


func _scale_is(expected: float, moment: String) -> bool:
	var actual := get_tree().root.scaling_3d_scale
	if is_equal_approx(actual, expected):
		return true
	_fail("the 3D world is drawn at %.3f %s, not %.3f" % [actual, moment, expected])
	return false
