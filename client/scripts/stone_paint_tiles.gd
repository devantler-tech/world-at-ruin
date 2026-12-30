class_name StonePaintTiles
extends Node
## Paint the stationary surface one pair of data tiles per draw. There is no
## partially populated state in the terrain shader. Live shading stays active
## until all layers and their mip chains are available.

const INNER := 256
const BORDER := 8
const SIDE := INNER + 2 * BORDER

var _terrain: ShaderMaterial
var _paint: ShaderMaterial
var _in_use := false
var _surfaces: Array[MeshInstance3D] = []
var _width: float
var _grid: ImageTexture
var _count := 0
var _index := 0
var _tiles: Texture2DArray
var _grit: ImageTexture
var _grain_rect: ColorRect
var _view: SubViewport
var _passes: Array[ShaderMaterial] = []
var _pending: Readback
var _synchronous := false


## Render callbacks own only this request. A new generation or a freed
## world drops its reference, so a late reply cannot touch the scene.
class Readback:
	extends RefCounted
	var pixels: Variant = null
	var waiting_draws := 0


static func _received(bytes: PackedByteArray, request: Readback) -> void:
	request.set_deferred(&"pixels", bytes)


static func _read_pair(source: RID, request: Readback) -> void:
	var device := RenderingServer.get_rendering_device()
	var texture := RenderingServer.texture_get_rd_texture(source)
	if device and texture.is_valid() and device.texture_is_valid(texture):
		var format := device.texture_get_format(texture)
		var rgba := format.format in [RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,
			RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB]
		if rgba and (format.usage_bits & RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT) != 0:
			if device.texture_get_data_async(texture, 0, _received.bind(request)) == OK:
				return
	_received(PackedByteArray(), request)


func configure(material: ShaderMaterial, width: float, normals: PackedVector3Array,
		colors: PackedColorArray, quads: int, surfaces: Array[MeshInstance3D] = []) -> void:
	# Only issue device work when world updates and draws share a thread.
	if not RenderingServer.is_on_render_thread() or RenderingServer.get_rendering_device() == null:
		_synchronous = true
	_terrain = material
	_width = width
	_clear()
	_surfaces = surfaces
	# The alpha at a vertex is the same in both triangles. The bed emits
	# corners (00,10,11) and (00,11,01), in row order.
	if not _grid:
		var grid := PackedColorArray()
		grid.resize(normals.size())
		for i in normals.size():
			var x := i % (quads + 1)
			var z := i / (quads + 1)
			var cell := mini(z, quads - 1) * quads + mini(x, quads - 1)
			var corner := int(x == quads)
			if z == quads:
				corner = 2 if x == quads else 5
			var n := normals[i]
			grid[i] = Color(n.x, n.y, n.z, colors[6 * cell + corner].a)
		var data := Image.create_from_data(quads + 1, quads + 1, false,
			Image.FORMAT_RGBAF, grid.to_byte_array())
		_grid = ImageTexture.create_from_image(data)
	if not RenderingServer.frame_post_draw.is_connected(_after_draw):
		RenderingServer.frame_post_draw.connect(_after_draw)
		RenderingServer.frame_pre_draw.connect(_sync_paint)


# Capture tools can toggle the original uniform without the world setter.
func _sync_paint() -> void:
	if is_inside_tree() and _paint:
		use_paint(bool(_terrain.get_shader_parameter("plates_enabled")))


func _exit_tree() -> void:
	use_paint(false)


func use_paint(enabled: bool) -> void:
	enabled = enabled and _paint != null
	if enabled == _in_use:
		return
	_in_use = enabled
	for surface in _surfaces:
		if is_instance_valid(surface):
			surface.material_override = _paint if enabled else null


func _clear() -> void:
	use_paint(false)
	_paint = null
	_terrain.set_shader_parameter("stone_tiles_ready", false)
	_terrain.set_shader_parameter("stone_tiles", null)
	_tiles = null
	_index = 0
	_count = 0
	_release_target()


func _release_target() -> void:
	_pending = null
	_grain_rect = null
	if _view:
		_view.queue_free()
		_view = null
	_passes.clear()


# +/-110 m at 0.055 cells/m and two frequency doublings reaches
# +/-25 cells. Include the outer corners for bilinear sampling.
static func _drift_lattice() -> ImageTexture:
	var samples := PackedFloat32Array()
	for z in range(-32, 32):
		for x in range(-32, 32):
			samples.append(ExposedSlabField.cell_hash(Vector2i(x, z), 43))
	return ImageTexture.create_from_image(
		Image.create_from_data(64, 64, false, Image.FORMAT_RF, samples.to_byte_array()))


func _start(count: int) -> void:
	_count = count
	var empty := Image.create_empty(SIDE, SIDE, true, Image.FORMAT_RGBA8)
	var layers: Array[Image] = []
	layers.resize(2 * _count * _count)
	layers.fill(empty)
	_tiles = Texture2DArray.new()
	if _tiles.create_from_images(layers) != OK:
		_fail()
		return
	_view = SubViewport.new()
	_view.size = Vector2i(2 * SIDE, SIDE)
	_view.disable_3d = true
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	var shader := Shader.new()
	shader.code = "#define STONE_BAKE\n" + _terrain.shader.code
	var linear := RenderingServer.get_current_rendering_method() != "gl_compatibility"
	var first := ShaderMaterial.new()
	first.shader = shader
	for param in _terrain.shader.get_shader_uniform_list():
		var key: StringName = param.name
		var value: Variant = _terrain.get_shader_parameter(key)
		# Non-HDR canvas uniforms are sRGB even when the spatial renderer
		# uses a linear palette. Data channels must contain spatial values.
		if param.type == TYPE_COLOR and linear:
			if value == null:
				value = RenderingServer.shader_get_parameter_default(_terrain.shader.get_rid(), key)
			value = (value as Color).srgb_to_linear()
		if value != null:
			first.set_shader_parameter(key, value)
	first.set_shader_parameter("bake_grid", _grid)
	for side in 2:
		var rect := ColorRect.new()
		rect.position.x = side * SIDE
		rect.size = Vector2.ONE * SIDE
		var pass_material := first if side == 0 else first.duplicate() as ShaderMaterial
		pass_material.set_shader_parameter("bake_sites", side == 1)
		rect.material = pass_material
		_passes.append(pass_material)
		_watch_draw(rect)
		_view.add_child(rect)
	_schedule()
	# Reuse the same target, staging and transfer path. Only the first
	# bake needs this extra draw. Grain is independent of bed resolution.
	if not _grit:
		for rect in _view.get_children():
			rect.hide()
		_grain_rect = ColorRect.new()
		_grain_rect.size = _view.size
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/stone_grain.gdshader")
		_grain_rect.material = material
		_watch_draw(_grain_rect)
		_view.add_child(_grain_rect)


# A diagnostic may force several draws before the first canvas has even
# built its command list. Do not treat the clear colour as baked data.
func _watch_draw(rect: ColorRect) -> void:
	rect.draw.connect(rect.set_meta.bind(&"paint_commands", true), CONNECT_ONE_SHOT)


func _schedule() -> void:
	var pitch := _width / float(_count * INNER)
	var cell := Vector2(_index % _count, _index / _count)
	var origin := (cell * INNER - Vector2.ONE * BORDER) * pitch - Vector2.ONE * (_width * 0.5)
	var area := Vector4(origin.x, origin.y, SIDE * pitch, SIDE * pitch)
	for pass_material in _passes:
		pass_material.set_shader_parameter("bake_area", area)
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _after_draw() -> void:
	if not is_inside_tree() or not _terrain.get_shader_parameter("plates_enabled"):
		return
	var fraction := float(get_viewport().get_meta(&"_render_fraction", 1.0))
	var count := roundi(8.0 * fraction)
	if _count != count:
		_clear()
		_start(count)
		return
	if not _view:
		return
	if _index == 0:
		for rect in _view.get_children():
			if rect.visible and not rect.has_meta(&"paint_commands"):
				_view.render_target_update_mode = SubViewport.UPDATE_ONCE
				return
	# Keep this pair untouched until readback finishes. Compatibility and
	# devices without a matching transfer path use the original readback.
	var pair: Image
	if not _synchronous:
		if _pending == null:
			_pending = Readback.new()
			_read_pair(_view.get_texture().get_rid(), _pending)
			return
		if _pending.pixels == null and _pending.waiting_draws < 16:
			_pending.waiting_draws += 1
			return
		# A missing or malformed reply cannot keep the world waiting forever.
		var bytes: PackedByteArray = _pending.pixels if _pending.pixels != null else PackedByteArray()
		_pending = null
		if bytes.size() == SIDE * SIDE * 8:
			pair = Image.create_from_data(2 * SIDE, SIDE, false, Image.FORMAT_RGBA8, bytes)
		else:
			_synchronous = true
	if not pair:
		pair = _view.get_texture().get_image()
	if pair == null or pair.get_size() != _view.size or pair.get_format() != Image.FORMAT_RGBA8:
		_fail()
		return
	if _grain_rect:
		if pair.generate_mipmaps() != OK:
			_fail()
			return
		_grit = ImageTexture.create_from_image(pair)
		_grain_rect.free()
		_grain_rect = null
		for rect in _view.get_children():
			rect.show()
		_schedule()
		return
	for side in 2:
		var image := pair.get_region(Rect2(side * SIDE, 0, SIDE, SIDE))
		if image.generate_mipmaps() != OK:
			_fail()
			return
		_tiles.update_layer(image, 2 * _index + side)
	_index += 1
	if _index < _count * _count:
		_schedule()
		return
	_paint = ShaderMaterial.new()
	_paint.shader = preload("res://shaders/stone_paint.gdshader")
	for key in ["bed_heights", "region_stone_enabled", "stone_region_sites",
			"stone_region_profiles", "stone_region_blend_band", "albedo_probe", "crack_relief"]:
		var value: Variant = _terrain.get_shader_parameter(key)
		if value != null:
			_paint.set_shader_parameter(key, value)
	_paint.set_shader_parameter("drift_lattice", _drift_lattice())
	_paint.set_shader_parameter("grit", _grit)
	_paint.set_shader_parameter("stone_tiles", _tiles)
	_paint.set_shader_parameter("stone_tile_count", _count)
	_paint.set_shader_parameter("bed_size", _width)
	use_paint(true)
	# Keep readiness observable to diagnostic tools without adding a
	# texture sampler or a branch to the live spatial program.
	_terrain.set_shader_parameter("stone_tiles", _tiles)
	_terrain.set_shader_parameter("stone_tile_count", _count)
	_terrain.set_shader_parameter("stone_tiles_ready", true)
	_release_target()


func _fail() -> void:
	_clear()
	RenderingServer.frame_post_draw.disconnect(_after_draw)
	RenderingServer.frame_pre_draw.disconnect(_sync_paint)
	push_warning("Ground paint tiles unavailable. Keeping live ground shading.")
