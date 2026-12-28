extends Node3D
## Disposable evidence scene for issue 2027. The shipped recipe is on the right.


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.2, 0.22, 0.26)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.6, 0.62, 0.7)
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-25, 30, 0)
	add_child(sun)

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.12
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.position = Vector3(0, 0.94, 5)
	add_child(camera)
	camera.make_current()
	get_viewport().msaa_3d = Viewport.MSAA_4X

	var original := CharacterFactory.build(CharacterFactory.load_recipe("res://measure/original_elder.json"))
	var corrected := CharacterFactory.build(CharacterFactory.load_recipe("res://recipes/elder.json"))
	if original == null or corrected == null:
		push_error("Both elder recipes must build")
		get_tree().quit(1)
		return
	original.position.x = -0.58
	corrected.position.x = 0.58
	add_child(original)
	add_child(corrected)

	for frame in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var shot := get_viewport().get_texture().get_image()
	if shot.is_empty() or shot.save_jpg(OS.get_environment("ELDER_CAPTURE_PATH"), 0.9) != OK:
		push_error("Elder comparison could not be saved")
		get_tree().quit(1)
		return
	print("ELDER_CAPTURE_OK")
	get_tree().quit()
