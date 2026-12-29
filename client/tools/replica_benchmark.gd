extends SceneTree
## Compare the same visible crowd on both sides of #1620. Run with a real
## renderer and VSync off. Main discards the extra field in the decoded input.
## Keep a local wanderer and a hound loaded, as the game already does.

const WARMUP := 5
const SAMPLES := 20
const MIB := 1048576.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Replica timing requires a display")
		quit(1)
		return
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 23.0
	root.add_child(camera)
	camera.look_at_from_position(Vector3(0, 27, 20), Vector3.ZERO)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	root.add_child(sun)
	var player := CharacterFactory.build(CharacterFactory.load_recipe("res://recipes/wanderer.json"))
	var hound := CreatureFactory.build({"version": 1, "tint": "bone"})
	for body: Node3D in [player, hound]:
		body.hide()
		root.add_child(body)
	for count in [1, 20, 100]:
		if not await _measure(count):
			quit(1)
			return
	print("PERSPECTIVE")
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.look_at_from_position(Vector3(0, 3.8, 6.1), Vector3(0, 0.8, 0))
	for count in [20, 100]:
		if not await _measure(count, true):
			quit(1)
			return
	quit(0)


func _measure(count: int, perspective := false) -> bool:
	var view := ReplicaView.new()
	root.add_child(view)
	var store := ReplicaStore.new()
	var entities: Array[Dictionary] = []
	for i in count:
		var x := 0 if count == 1 else (i % 10) * 2600 - 11700
		var z := 0 if count == 1 else floori(i / 10.0) * 2400 - 10800
		if perspective:
			# Close group of 5 x 4, then 10 x 10 across the demo square.
			x = (i % 5) * 1800 - 4225 if count == 20 else (i % 10) * 4000 - 18625
			z = 1800 - floori(i / 5.0) * 1500 if count == 20 else floori(i / 10.0) * 4000 - 18000
		var state := StreamFixtureSupport.entity(i + 2, x, 0, z, 300)
		state.kind = 2 if i % 2 == 0 else 1
		entities.append(state)
	var snapshot := StreamFixtureSupport.snapshot_result(1, 1, entities)
	if not store.apply(snapshot).ok:
		return false
	var spawn := Time.get_ticks_usec()
	view.sync(store)
	spawn = Time.get_ticks_usec() - spawn
	if view.count() != count:
		return false
	var frame_times := PackedInt64Array()
	var sync_times := PackedInt64Array()
	await RenderingServer.frame_post_draw
	var last := Time.get_ticks_usec()
	for frame in WARMUP + SAMPLES:
		for state in entities:
			state.x += 50
		if not store.apply(StreamFixtureSupport.delta_result(frame + 2, [], entities, [])).ok:
			return false
		var start := Time.get_ticks_usec()
		view.sync(store)
		var elapsed := Time.get_ticks_usec() - start
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if frame >= WARMUP:
			frame_times.append(now - last)
			sync_times.append(elapsed)
		last = now
	frame_times.sort()
	sync_times.sort()
	var middle := floori(SAMPLES * 0.5)
	var p95 := ceili(SAMPLES * 0.95) - 1
	var draws := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	print("REPLICAS %d frame_us=%d p95_us=%d sync_us=%d spawn_us=%d static_mib=%.2f draws=%d" % [
		count, frame_times[middle], frame_times[p95], sync_times[middle], spawn,
		OS.get_static_memory_usage() / MIB, draws])
	print("WORK actors=", count, " tris=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		" descendants=", view.find_children("*", "", true, false).size())
	view.queue_free()
	await process_frame
	return draws > 0
