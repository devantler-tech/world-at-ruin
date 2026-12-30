class_name FaceFinish
extends RefCounted
## Local pigment, small folds and short hair on the kit's existing head.
## The second set of coordinates follows exactly the same vertices as the
## skin. Never fit a separate eyebrow mesh to a moving socket.

const SIZE := 448
const MID := 529.24 # Centre seam, in the original kit's texels.
const EYE_LINE := 858.0
const DRY := 0.665
const BROW := Color(0.30, 0.275, 0.26)
const ROOTS := Color(0.37, 0.355, 0.355)
## One tile per existing skin family. Rows and columns follow the four
## starting looks. Controls stay in units of the original kit chart.
const FACES := {
	"skin_male_light": 0, "skin_male_deep": 1,
	"skin_female_aged": 2, "skin_male_aged": 3,
	"skin_female_light": 0, "skin_female_mid": 1,
}
const LIDS := [0.0, 0.065, 0.18, 0.27]
const BROW_LIFT := [Vector2.ZERO, Vector2(1.0, 3.2), Vector2(4.0, -0.5), Vector2(-3.2, 1.6)]
const CORNERS := [0.0, 3.5, 1.1, -2.6]

static var _pigment: Texture2D
static var _relief: Texture2D
static var _sheen: Texture2D


## The head island runs sideways on the 1024 px MakeHuman sheet. Assign
## most of the second sheet to the central features. The two linear tails
## continue behind the ears and over the crown. Other islands use a neutral
## texel, including the small red islands inside the mouth.
static func coordinates(arrays: Array) -> PackedVector2Array:
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var detail := PackedVector2Array()
	detail.resize(uvs.size())
	detail.fill(Vector2(0.5, SIZE - 0.5) / SIZE)
	for i in points.size():
		if points[i].y < 1.41:
			continue
		var p := uvs[i] * 1024.0
		var x := MID - p.y
		if p.x < 640.0 or absf(x) > 360.0:
			continue
		var y := p.x - EYE_LINE
		var u := minf(2.0 * absf(x), 122.0 + 0.28 * absf(x))
		var v := minf(1.65 * absf(y), 100.0 + 0.55 * absf(y))
		detail[i] = Vector2(224.0 + signf(x) * u, 224.0 + signf(y) * v) / SIZE
	return detail


static func apply(material: StandardMaterial3D, skin_name: String) -> void:
	if _pigment == null:
		_paint()
	material.detail_enabled = true
	material.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	var tile: int = FACES.get(skin_name, 0)
	material.uv2_scale = Vector3(0.5, 0.5, 1.0)
	material.uv2_offset = Vector3(tile % 2, tile >> 1, 0.0) * 0.5
	material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	material.detail_albedo = _pigment
	material.detail_normal = _relief
	if skin_name.ends_with("_aged"):
		material.detail_mask = _weathering(skin_name == "skin_female_aged")
	material.roughness_texture = _sheen
	material.roughness = 1.0
	material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP


## Let the original silvering hairline and crow's feet show through the
## new pigment. As with the kit colour, the mask belongs to the skin.
static func _weathering(silver: bool) -> ImageTexture:
	var image := Image.create(256, 256, false, Image.FORMAT_R8)
	image.fill(Color.WHITE)
	for row in range(40, 224):
		for col in range(160, 250):
			var x := MID - (row * 4.0 + 2.0)
			var y := col * 4.0 + 2.0 - EYE_LINE
			var hair := 1.0 - smoothstep(-44.0, -31.0, y - 0.19 * absf(x))
			var brow := _spot(absf(x), y, 34, -18, 38, 8)
			var fade := (0.71 * hair + 0.46 * brow) if silver else 0.26 * hair
			var cheek := _spot(absf(x), y, 49, 26, 42, 22)
			image.set_pixel(col, row, Color(1.0 - fade - 0.46 * cheek, 0, 0))
	return _texture(image)


static func _texture(image: Image) -> ImageTexture:
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _paint() -> void:
	var ink := Image.create(SIZE * 2, SIZE * 2, false, Image.FORMAT_RGB8)
	ink.fill(Color.WHITE)
	var height := Image.create(SIZE * 2, SIZE * 2, false, Image.FORMAT_RF)
	height.fill(Color(0.5, 0, 0))
	var noise := FastNoiseLite.new()
	noise.seed = 1985
	noise.frequency = 0.15
	noise.fractal_octaves = 2
	for row in range(4, SIZE - 4):
		var v := row + 0.5 - 224.0
		var y := signf(v) * maxf(absf(v) / 1.65, (absf(v) - 100.0) / 0.55)
		for col in range(3, SIZE - 3):
			var u := col + 0.5 - 224.0
			var x := signf(u) * maxf(absf(u) * 0.5, (absf(u) - 122.0) / 0.28)
			if y > 115.0 or (absf(x) > 95.0 and y > 20.0):
				continue
			var fibre := noise.get_noise_2d(x * 6.0, y * 5.0)
			var wash := noise.get_noise_2d(x * 0.4, y * 0.4)
			# Keep the same pores and skin across all four expressions.
			var colour := _tone(x, y, fibre, wash, 0)
			for tile in 4:
				if tile > 0 and absf(x) < 85 and y > -35 and y < 112:
					colour = _tone(x, y, fibre, wash, tile)
				var px := col + (tile % 2) * SIZE
				var py := row + (tile >> 1) * SIZE
				height.set_pixel(px, py, Color(colour.a, 0.0, 0.0))
				ink.set_pixel(px, py, colour)
	# Tangent points down this rotated chart, bitangent points to the right.
	var normal := Image.create(SIZE * 2, SIZE * 2, false, Image.FORMAT_RG8)
	normal.fill(Color(0.5, 0.5, 1.0))
	for row in range(1, SIZE * 2 - 1):
		for col in range(1, SIZE * 2 - 1):
			var dx := height.get_pixel(col + 1, row).r - height.get_pixel(col - 1, row).r
			var dy := height.get_pixel(col, row + 1).r - height.get_pixel(col, row - 1).r
			normal.set_pixel(col, row, Color(0.5 - dy, 0.5 - dx, 1.0))
	_pigment = _texture(ink)
	_relief = _texture(normal)
	_sheen = _roughness()


## Roughness uses the original UVs. Keep the nose, lids and lower lip
## slightly moist and the cheek and jaw dry.
static func _roughness() -> ImageTexture:
	var image := Image.create(256, 256, false, Image.FORMAT_R8)
	image.fill(Color(DRY, 0, 0))
	for row in range(110, 155):
		for col in range(198, 246):
			var x := absf(MID - (row * 4.0 + 2.0))
			var y := col * 4.0 + 2.0 - EYE_LINE
			var wet := 0.17 * _spot(x, y, 0, 31, 16, 25) + 0.16 * _spot(x, y, 35, 1, 21, 8)
			wet += 0.21 * _spot(x, y, 0, 76, 22, 7) + 0.09 * _spot(x, y, 0, -30, 45, 28)
			image.set_pixel(col, row, Color(DRY - wet, 0, 0))
	return _texture(image)


static func _spot(x: float, y: float, cx: float, cy: float, w: float, h: float) -> float:
	var r := Vector2((x - cx) / w, (y - cy) / h).length_squared()
	return exp(-r * 1.35)


## Alpha here is the temporary height field, never transparency.
static func _tone(x: float, y: float, fibre: float, wash: float, tile: int) -> Color:
	var a := absf(x)
	var edge := -66.0 - 8.0 * smoothstep(14.0, 44.0, a) + 1.5 * sin(x * 0.09)
	edge += 35.0 * smoothstep(60.0, 105.0, a) + 36.0 * smoothstep(155.0, 252.0, a)
	edge += 10.0 * _spot(a, 0, 116, 0, 12, 1) - 13.0 * _spot(a, 0, 144, 0, 19, 1)
	var roots := 1.0 - smoothstep(-10.0, 4.0, y - edge + wash * 3.5 + fibre * 5.0)
	var colour := Color.WHITE.lerp(ROOTS, roots * clampf(0.93 + 0.56 * fibre + 0.15 * wash, 0.0, 1.0))
	var lift := 0.5 + fibre * (0.012 + roots * 0.045)
	if a < 96.0 and y > -57.0:
		var base := colour
		var slope: Vector2 = BROW_LIFT[tile]
		var angle := lerpf(slope.x, slope.y, smoothstep(13.0, 55.0, a))
		var brow := _brow(a, y - signf(x) * 1.6 + angle, fibre)
		var cheek := _spot(a, y, 45, 24, 34, 20)
		var flush := cheek + 0.75 * _spot(a, y, 0, 35, 18, 12)
		var speck := smoothstep(0.36, 0.8, fibre + wash * 0.44) * flush
		# Only shade the hollow here. A fixed lash or relief line stays
		# behind when the moving upper lid closes over the eye.
		var socket := _spot(a, y, 34, 0, 26, 17)
		socket *= 1.0 - _spot(a, y, 34, -2, 16, 3.2)
		colour *= Color.WHITE.lerp(Color(1.0, 0.89, 0.82), flush)
		colour *= Color.WHITE.lerp(Color(0.76, 0.69, 0.72), socket)
		colour *= Color.WHITE.lerp(Color(0.84, 0.78, 0.74), _spot(a, y, 66, 45, 25, 31))
		colour *= Color.WHITE.lerp(Color(0.80, 0.64, 0.55), speck)
		colour *= Color.WHITE.lerp(BROW, brow)
		var lift_lip := float(CORNERS[tile]) * smoothstep(7.0, 23.0, a)
		colour *= _mouth(a, y + lift_lip, fibre)
		if tile != 0:
			var seam := _spot(a, y + lift_lip * 0.9, 20, 70, 9.0, 2.0)
			colour *= 1.0 - 0.32 * seam
			lift -= 0.045 * seam
		if tile == 3 and y > 34.0:
			var roots_low := smoothstep(63.0, 86.0, y + 0.37 * a + wash * 7.0)
			var beard := roots_low * (1.0 - _spot(a, y, 0, 70, 31, 16))
			beard *= 1.0 - smoothstep(57.0, 84.0, a)
			beard *= 1.0 - smoothstep(92.0, 111.0, y)
			var grain := smoothstep(0.10, 0.59, fibre + wash * 0.28)
			colour *= 1.0 - beard * (0.15 + grain * 0.32)
			lift += beard * grain * 0.065
		colour *= 0.98 + wash * 0.058 + fibre * 0.028
		var fade := smoothstep(80.0, 96.0, a) + smoothstep(89.0, 115.0, y) + smoothstep(39.0, 57.0, -y)
		colour = colour.lerp(base, minf(fade, 1.0))
		lift += 0.055 * brow - 0.015 * speck
	colour.a = lift
	return colour


static func _brow(x: float, y: float, fibre: float) -> float:
	var t := clampf((x - 11.0) / 54.0, 0.0, 1.0)
	var arch := y + 12.0 + 6.6 * sin(t * PI) - 4.5 * pow(t, 5)
	var width := lerpf(4.2, 0.85, t * t)
	var hairs := sin(x * 3.3 + arch * (1.0 + t * 4.0) + fibre * 2.3 + sin(x))
	var density := smoothstep(9.0, 17.0, x) * (1.0 - smoothstep(50.0, 65.0, x))
	var line := 1.0 - smoothstep(width * 0.24, width + 1.1, absf(arch + fibre))
	return clampf(density * line * (0.91 + 0.31 * hairs + 0.36 * fibre), 0.0, 1.0)


static func _mouth(x: float, y: float, fibre: float) -> Color:
	var upper := _spot(x, y, 6, 65, 17, 7)
	var lip := _spot(x, y, 0, 72, 25, 12)
	var corner := _spot(x, y, 22, 70, 5, 4)
	var dent := _spot(x, y, 0, 88, 17, 5)
	var fold := _spot(x, y, 18 + 0.42 * (y - 46.0), 55, 3.3, 21)
	var red := Color.WHITE.lerp(Color(0.80, 0.78, 0.86), lip)
	var hollow := _spot(x, y, 10, 43, 7, 4)
	return red * (1.0 - 0.24 * upper - 0.37 * corner - 0.20 * dent - 0.43 * hollow - 0.075 * fold + lip * fibre * 0.062)


## Only a player in the world needs the distant view. The shared kit
## also supplies offscreen portraits and other people. Leave those on
## the original triangle list, even when the picture is very small.
static func select_distance(skin: MeshInstance3D) -> void:
	var owner: Node = skin.get_parent()
	while owner != null and not owner is Viewport:
		if owner is Player:
			return
		owner = owner.get_parent()
	skin.lod_bias = 128.0


## At follow distance in the small window the head spans about 15 pixels.
## Ask Godot for the second reduction (roughly a quarter of the triangles).
## Supply only a new index list. Skin weights, positions, morphs, texture
## coordinates and the original high-detail surface stay intact.
static func distant(arrays: Array) -> Dictionary:
	var rest := arrays.duplicate()
	rest[Mesh.ARRAY_BONES] = null
	rest[Mesh.ARRAY_WEIGHTS] = null
	var chart := ImporterMesh.new()
	chart.add_surface(Mesh.PRIMITIVE_TRIANGLES, rest)
	chart.generate_lods(25.0, 180.0, [])
	# Keep the original alone if the backend cannot simplify this mesh
	# or the simplifier had to split vertices at a seam.
	if chart.get_surface_lod_count(0) < 2:
		return {}
	if chart.get_surface_arrays(0)[Mesh.ARRAY_VERTEX] != arrays[Mesh.ARRAY_VERTEX]:
		return {}
	# Reserve a factor of two on the reported rest-pose error for fitting.
	var distance := maxf(0.008, 2.0 * chart.get_surface_lod_size(0, 1))
	return {distance: chart.get_surface_lod_indices(0, 1)}
