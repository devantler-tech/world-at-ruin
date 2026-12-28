extends Node
## Windowed proof that the graphics card and ExposedSlabField lay out the same
## stone. The raised edges are built on the CPU and the slabs are drawn on the
## GPU, so any disagreement shows as edges beside the slab they belong to.
##
## Runs the shipping shader functions over the whole 220 m world and over the
## points `exposed_slab_field_test` pins, reads the pixels back and compares.
## `SLAB_LAYOUT_POINTS` lines are the card's own answers for those points: they
## are where the test's expected values come from.

const SIDE := 220
const MAX_DRIFT_ERROR := 0.000002
const KINDS := [&"rock", &"basalt", &"ferric", &"pale"]
const POINTS: Array[Vector2] = [Vector2(-18.0, -54.0), Vector2(0.939652, 0.905279), Vector2(0.962708, 0.910316),
	Vector2(7.074132, 18.511341), Vector2(7.097732, 18.511341), Vector2(7.085932, 18.499540),
	Vector2(7.085932, 18.523142), Vector2(-96.0, -71.0), Vector2(6.0, 16.0),
	Vector2(-97.0, 55.0), Vector2(-95.0, -30.0)]
const SHADER := """shader_type canvas_item;
render_mode unshaded;
#include "res://shaders/terrain_surface.gdshaderinc"
uniform int mode;
uniform vec2 points[16];
uniform float side;

vec3 packed(float v) {
	uint n = uint(clamp(v, 0.0, 1.0) * 16777215.0 + 0.5);
	return vec3(float(n >> 16u), float((n >> 8u) & 255u), float(n & 255u)) / 255.0;
}

void fragment() {
	vec2 grid = floor(UV * side);
	vec2 at = mode >= 4 ? points[int(grid.x) %% 16] : grid - side * 0.5 + 0.37;
	int what = mode %% 4;
	vec2 uv = at * %s;
	vec2 id; float f1; float f2; vec2 c1; vec2 c2;
	vec2 id2; float f3; vec2 c3; vec2 id3; float f4;
	terrain_plates(uv, id, f1, f2, c1, c2, id2, f3, c3, id3, f4);
	vec3 kind = terrain_plate_substance(id, vec3(0.0), 0.0,
		vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0)).rgb;
	if (what == 0) {
		COLOR = vec4((id - floor(uv) + 4.0) / 255.0, terrain_is_slab(id), 1.0);
	} else if (what == 1) {
		COLOR = vec4(step(0.4, kind), 1.0);
	} else if (what == 2) {
		COLOR = vec4(packed(terrain_stone_drift(at, %s)), 1.0);
	} else {
		COLOR = vec4(packed(terrain_cell_hash(id, 7u)), 1.0);
	}
}
"""

var _field := ExposedSlabField.new()


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		_finish("needs a renderer")
		return
	var images: Array[Image] = []
	for mode in 8:
		images.append(await _draw(mode))
	var wrong := {&"owner": 0, &"slab": 0, &"kind": 0, &"drift": 0, &"hash": 0}
	var slabs := 0
	for y in SIDE:
		for x in SIDE:
			var at := Vector2(x, y) - Vector2.ONE * (SIDE * 0.5 - 0.37)
			var card := _read(images, 0, x, y, at)
			_compare(card, at, wrong)
			slabs += int(card[&"slab"])
	for index in POINTS.size():
		var card := _read(images, 4, index, 0, POINTS[index])
		_compare(card, POINTS[index], wrong)
		print("SLAB_LAYOUT_POINTS %s id=%s kind=%s slab=%s drift=%.7f" % [POINTS[index],
			card[&"id"], card[&"kind"], card[&"slab"], card[&"drift"]])
	var total := SIDE * SIDE + POINTS.size()
	if slabs < total / 5 or slabs > total * 3 / 5:
		_finish("%d of %d points are slabs, so the readback is not the ground" % [slabs, total])
		return
	for what: StringName in wrong:
		if wrong[what] > 0:
			_finish("card and script disagree on %s at %d of %d points" % [what, wrong[what], total])
			return
	print("TEST PASS: slab layout — card and script agree on owner, slab, kind, drift and hash at all %d points, %d on slabs (%s, %s)"
		% [total, slabs, RenderingServer.get_video_adapter_name(),
			RenderingServer.get_current_rendering_driver_name()])
	get_tree().quit(0)


func _finish(problem: String) -> void:
	print("TEST FAIL: slab layout — ", problem)
	get_tree().quit(1)


func _draw(mode: int) -> Image:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(SIDE, SIDE)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = SHADER % [ExposedSlabField.PLATE_SCALE, ExposedSlabField.DRIFT_SCALE]
	material.set_shader_parameter("mode", mode)
	material.set_shader_parameter("side", float(SIDE))
	var points := PackedVector2Array(POINTS)
	points.resize(16)
	material.set_shader_parameter("points", points)
	var rect := ColorRect.new()
	rect.size = Vector2(SIDE, SIDE)
	rect.material = material
	viewport.add_child(rect)
	for _frame in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	return image


func _read(images: Array[Image], first: int, x: int, y: int, at: Vector2) -> Dictionary:
	var owner_pixel := images[first].get_pixel(x, y)
	var kind := images[first + 1].get_pixel(x, y)
	var kind_index := 0
	for channel in 3:
		if kind[channel] > 0.5:
			kind_index = channel + 1
	return {
		&"id": Vector2i((at * ExposedSlabField.PLATE_SCALE).floor())
			+ Vector2i(roundi(owner_pixel.r * 255.0) - 4, roundi(owner_pixel.g * 255.0) - 4),
		&"slab": owner_pixel.b > 0.5,
		&"kind": KINDS[kind_index],
		&"drift": _unpack(images[first + 2].get_pixel(x, y)),
		&"hash": _unpack(images[first + 3].get_pixel(x, y)),
	}


func _unpack(pixel: Color) -> float:
	return (roundi(pixel.r * 255.0) * 65536 + roundi(pixel.g * 255.0) * 256
		+ roundi(pixel.b * 255.0)) / 16777215.0


func _compare(card: Dictionary, at: Vector2, wrong: Dictionary) -> void:
	var own := _field.sample(1409, at, {&"rock_mix": 0.0})
	var id: Vector2i = own[&"id"]
	wrong[&"owner"] += int(card[&"id"] != id)
	wrong[&"slab"] += int(card[&"slab"] != _field.is_slab_identity(Vector3i(1409, id.x, id.y)))
	wrong[&"kind"] += int(card[&"kind"] != own[&"substance"])
	wrong[&"drift"] += int(absf(float(card[&"drift"]) - float(own[&"drift"])) > MAX_DRIFT_ERROR)
	wrong[&"hash"] += int(absf(float(card[&"hash"])
		- ExposedSlabField.cell_hash(id, 7)) > MAX_DRIFT_ERROR)
