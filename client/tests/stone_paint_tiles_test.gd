extends Node
## A flat bed makes tile boundaries and quality changes independent of
## terrain generation. With a display, also exercise real draws and uploads.

var _ground := ShaderMaterial.new()
var _bake := StonePaintTiles.new()
var _surfaces: Array[MeshInstance3D] = []


func _ready() -> void:
	_ground.shader = preload("res://shaders/terrain.gdshader")
	# The headless server has no color defaults to query.
	for param in _ground.shader.get_shader_uniform_list():
		if DisplayServer.get_name() == "headless" and param.type == TYPE_COLOR:
			_ground.set_shader_parameter(param.name, Color(0.5, 0.4, 0.3))
	_ground.set_shader_parameter("bed_size", WorldGen.SIZE)
	_ground.set_shader_parameter("plates_enabled", false)
	for i in 2:
		var surface := MeshInstance3D.new()
		add_child(surface)
		_surfaces.append(surface)
	add_child(_bake)
	_configure()
	await get_tree().process_frame
	_bake._after_draw()
	if _bake._tiles or _bake._view or not _live():
		_fail("disabled stone started a paint bake")
		return
	_ground.set_shader_parameter("plates_enabled", true)
	for quality in [PictureQuality.FULL, PictureQuality.BALANCED, PictureQuality.LOW]:
		PictureQuality.apply(get_viewport(), quality)
		_bake._after_draw()
		if not _layout([4, 6, 8][quality]):
			_fail("wrong tile layout or early publication at quality %d" % quality)
			return
	if DisplayServer.get_name() != "headless":
		if not await _draw_tiles():
			_fail("tile data, publication or target lifetime was wrong")
			return
	_configure()
	if not _live() or _bake._view or _bake._tiles:
		_fail("reconfiguration retained old paint")
		return
	print("TEST PASS: paint tile layouts, guard bands and lifecycle")
	get_tree().quit(0)


func _configure() -> void:
	var normals := PackedVector3Array()
	normals.resize(4)
	normals.fill(Vector3.UP)
	var colors := PackedColorArray()
	colors.resize(6)
	colors.fill(Color(0.5, 0.5, 0.5, 0.5))
	_bake.configure(_ground, WorldGen.SIZE, normals, colors, 1, _surfaces)


func _live() -> bool:
	return not _ground.get_shader_parameter("stone_tiles_ready") \
		and _ground.get_shader_parameter("stone_tiles") == null


func _layout(count: int) -> bool:
	var tiles := _bake._tiles
	if not _live() or not tiles or _bake._index != 0 or _bake._passes.size() != 2:
		return false
	var side := StonePaintTiles.SIDE
	var layer := Image.create_empty(side, side, true, Image.FORMAT_RGBA8)
	var pitch: float = WorldGen.SIZE / float(count * StonePaintTiles.INNER)
	var start: float = -WorldGen.SIZE * 0.5 - StonePaintTiles.BORDER * pitch
	var area := Vector4(start, start, side * pitch, side * pitch)
	for i in 2:
		var pass_material := _bake._passes[i]
		var coverage: Vector4 = pass_material.get_shader_parameter("bake_area")
		if not coverage.is_equal_approx(area) or pass_material.get_shader_parameter("bake_sites") != (i == 1):
			return false
	return tiles.get_width() == side and tiles.get_height() == side and tiles.has_mipmaps() \
		and tiles.get_format() == Image.FORMAT_RGBA8 and tiles.get_layers() == 2 * count * count \
		and layer.get_data_size() * tiles.get_layers() < 64000000


func _draw_tiles() -> bool:
	var completed := 0
	for _frame in 160:
		if not _live():
			return false
		await RenderingServer.frame_post_draw
		if _bake._index < completed or _bake._index > completed + 1:
			return false
		completed = _bake._index
		if completed == 16:
			break
	var tiles := _ground.get_shader_parameter("stone_tiles") as Texture2DArray
	if completed != 16 or not tiles or _bake._view or _ground.get_shader_parameter("stone_tile_count") != 4 \
			or not _ground.get_shader_parameter("stone_tiles_ready"):
		return false
	if not _check_switch() or not _check_sites(tiles.get_layer_data(1)):
		return false
	var grain := _bake._grit
	if not grain or not grain.get_image().has_mipmaps() or grain.get_size() != Vector2(544, 272) \
			or _bake._paint.get_shader_parameter("grit") != grain:
		return false
	var sample := grain.get_image().get_pixel(43, 61)
	if sample.r == sample.g and sample.r == sample.b:
		return false
	for i in tiles.get_layers():
		var image := tiles.get_layer_data(i)
		if not image or not image.has_mipmaps():
			return false
		var point := image.get_pixel(image.get_width() / 2, image.get_height() / 2)
		if point.r + point.g <= 0.0:
			return false
		if i < 2 and not _edges(tiles, image, i):
			return false
	return true


# The two original meshes must switch together and retain their prior
# lighting and shadow settings, including a direct measurement-tool flip.
func _check_switch() -> bool:
	for on in [true, false, true]:
		_ground.set_shader_parameter("plates_enabled", on)
		_bake._sync_paint()
		for surface in _surfaces:
			if surface.material_override != (_bake._paint if on else null) \
					or surface.layers != 1 or surface.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				return false
	return true


# Compare all three IDs, the block joins and the slab bits with CPU sites.
func _check_sites(image: Image) -> bool:
	var field := ExposedSlabField.new()
	var xz := Vector2.ONE * (WorldGen.SIZE * (0.5 / (4 * StonePaintTiles.INNER) - 0.5))
	var origin := Vector2i((xz * ExposedSlabField.PLATE_SCALE).floor()) - Vector2i(2, 2)
	var sites: Array[Vector2i] = []
	for i in 25:
		sites.append(origin + Vector2i(i % 5, i / 5))
	var dist := func(id: Vector2i) -> float:
		return field.site_for(Vector3i(0, id.x, id.y)).distance_to(xz)
	sites.sort_custom(func(a, b): return dist.call(a) < dist.call(b))
	var data := image.get_pixel(StonePaintTiles.BORDER, StonePaintTiles.BORDER)
	var blocks := {}
	for i in 3:
		var cell := sites[i]
		var code := roundi(data[i] * 255.0)
		var slab := field.is_slab_identity(Vector3i(0, cell.x, cell.y))
		var block := field.block_of(cell)
		if not blocks.has(block):
			blocks[block] = i
		if (code & 31) != cell.x - origin.x + 5 * (cell.y - origin.y) \
				or ((code & 32) != 0) != slab or (code >> 6) != blocks[block]:
			return false
	return true


# Both outputs from the first tile must include real texels from its
# right and lower neighbors. Permit two RGBA8 steps for raster rounding.
func _edges(tiles: Texture2DArray, first: Image, layer: int) -> bool:
	var middle := StonePaintTiles.SIDE / 2
	var border := StonePaintTiles.BORDER
	var far := border + StonePaintTiles.INNER
	var right := tiles.get_layer_data(layer + 2)
	var below := tiles.get_layer_data(layer + 8)
	if not right or not below:
		return false
	var dx := first.get_pixel(far, middle) - right.get_pixel(border, middle)
	var dy := first.get_pixel(middle, far) - below.get_pixel(middle, border)
	for channel in 4:
		if maxf(absf(dx[channel]), absf(dy[channel])) > 2.01 / 255.0:
			return false
	return true


func _fail(reason: String) -> void:
	print("TEST FAIL: " + reason)
	get_tree().quit(1)
