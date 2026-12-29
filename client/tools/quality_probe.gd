extends SceneTree
## One fixed, rendered view per process. See tools/measure-picture.sh.
## Measure wall time between completed draws. Keep setup, PNG readback and
## writing results outside the sample. This is a measurement, never a test gate.

const WARMUP := 5
const SAMPLES := 12
const OUTPUT := Vector2i(800, 450)
const CAPTURE := preload("res://tools/frame_capture.gd")


func _initialize() -> void:
	_measure.call_deferred()


func _measure() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] not in ["control", "0", "1", "2"] \
			or DisplayServer.get_name() == "headless" or root.size != OUTPUT:
		_fail("Run tools/measure-picture.sh with a display.")
		return
	var arm := args[0]
	var output := args[1]
	RenderScale.follow(root)
	# The control keeps the original startup path, without applying a preset.
	if arm != "control":
		PictureQuality.apply(root, int(arm))
	var scene := (load("res://scenes/cave.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var cave := scene.get_node("CaveSystem") as CaveSystemGen
	cave.freeze_flicker()
	var camera := scene.get_node("Camera3D") as Camera3D
	var view: Array = CAPTURE.cave_vantages(cave.last_layout)[0]
	camera.global_position = view[1]
	camera.look_at(view[2])
	for i in WARMUP:
		await RenderingServer.frame_post_draw

	var intervals := PackedFloat32Array()
	var last := Time.get_ticks_usec()
	for i in SAMPLES:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		intervals.append((now - last) / 1000.0)
		last = now
	var ordered := intervals.duplicate()
	ordered.sort()
	var result := {
		"level": arm, "vantage": view[0], "width": root.size.x, "height": root.size.y,
		"seed": cave.seed_value, "scale": root.scaling_3d_scale, "msaa_enum": root.msaa_3d,
		"warmup": WARMUP, "wall_ms": intervals, "median_ms": FrameMetrics.percentile(ordered, 0.5),
		"static_bytes": OS.get_static_memory_usage(),
		"render_bytes": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
	}
	var image := root.get_texture().get_image()
	if root.get_camera_3d() != camera or image == null or image.get_size() != OUTPUT or result.draw_calls < 1:
		_fail("The fixed view did not render.")
		return
	result.metrics = FrameMetrics.measure(image)
	if result.metrics.luma_range <= 0.0 or image.save_png(output + ".png") != OK:
		_fail("Cannot save the cave frame.")
		return
	var log_file := FileAccess.open(output + ".json", FileAccess.WRITE)
	if not log_file:
		_fail("Cannot save the measurements.")
		return
	log_file.store_line(JSON.stringify(result, "  "))
	log_file.close()
	print("PICTURE ", arm, " median ms ", result.median_ms)
	quit()


func _fail(reason: String) -> void:
	printerr(reason)
	quit(1)
