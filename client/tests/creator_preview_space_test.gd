extends Node
## Measure the real portrait camera in the space left by the menu, including
## after a resize. A separate viewport gives headless runs the same dimensions.


func _ready() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(640, 360)
	add_child(view)
	var player := Player.new()
	view.add_child(player)
	var creator := CharacterCreator.new()
	view.add_child(creator)
	creator.open(player, {"version": 3}, true)
	var camera := view.get_camera_3d()
	var start := camera.global_position
	for size: Vector2i in [Vector2i(640, 360), Vector2i(800, 450), Vector2i(1280, 720), Vector2i(640, 360)]:
		view.size = size
		await get_tree().process_frame
		var panel := creator.find_children("*", "PanelContainer", true, false).front() as Control
		var edge := panel.get_global_rect().end.x
		var centre := camera.unproject_position(player.global_position + Vector3.UP).x
		var expected := (size.x + edge) * 0.5 if size.x < 1280 else size.x * 0.5
		if absf(centre - expected) > 1.0 or not start.is_equal_approx(camera.global_position):
			push_error("TEST FAIL — at %s the panel ends at %s and the body is at %s, expected %s" % [
				size, edge, centre, expected])
			get_tree().quit(1)
			return
	print("TEST PASS — portrait stays clear of the menu on resize without moving the camera")
	get_tree().quit()
