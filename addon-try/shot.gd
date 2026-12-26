extends Node
const LOOKS := [["skin_male_light", {}], ["skin_female_mid", {"body_female": 1.0, "hips_wide": 0.5, "buttocks_full": 0.5, "torso_muscle": 0.0, "shoulders_broad": 0.0, "jaw_wide": 0.0}], ["skin_male_deep", {"torso_muscle": 1.0, "shoulders_broad": 1.0}], ["skin_female_aged", {"body_female": 1.0, "body_aged": 1.0, "body_heavy": 0.7, "hips_wide": 0.6, "belly": 0.5, "torso_muscle": 0.0, "shoulders_broad": 0.0, "jaw_wide": 0.0}]]
func _ready() -> void:
	var scene: Node = load("res://example/example.tscn").instantiate()
	add_child(scene)
	var sheet := Image.create(1280, 1440, false, Image.FORMAT_RGB8)
	for i in LOOKS.size():
		scene._skin = LOOKS[i][0]
		scene._shapes = scene.SLIDERS.duplicate()
		scene._shapes.merge(LOOKS[i][1], true)
		scene._rebuild()
		for k in 10: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var shot := get_viewport().get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		shot.resize(1280, 720)
		if i == 0: shot.save_jpg(OS.get_environment("OUT") + "/window.jpg", 0.9)
		sheet.blit_rect(shot, Rect2i(420, 0, 640, 720), Vector2i((i % 2) * 640, (i / 2) * 720))
	sheet.save_jpg(OS.get_environment("OUT") + "/four.jpg", 0.9)
	print("DONE")
	get_tree().quit()
