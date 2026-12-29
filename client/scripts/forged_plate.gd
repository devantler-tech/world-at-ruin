extends RefCounted
## Etch a small nine-patch once for each state. A fixed-size lip takes the
## wear, the central iron tiles, and no per-frame noise pass is needed.

const FINISHES := {
	&"panel": [Color("1a191b"), Color("bc8854")],
	&"plain": [Color("302721"), Color("825f3d")],
	&"chosen": [Color("3b2512"), Color("f6b758")],
	&"worn": [Color("203633"), Color("82cfbd")],
	&"hidden": [Color("3c2829"), Color("d28d7e")],
	&"disabled": [Color("1d1b1b"), Color("665d55")],
	&"primary": [Color("e9ab5d"), Color("ffe6aa")],
	&"focus": [Color.TRANSPARENT, Color("ffbe61")],
}
static var _tiles: Dictionary[StringName, Texture2D] = {}


static func box(kind: StringName, margin: int = 2) -> StyleBoxTexture:
	var out := StyleBoxTexture.new()
	if not _tiles.has(kind):
		_tiles[kind] = _forge(kind)
	out.texture = _tiles[kind]
	out.set_texture_margin_all(18 if kind == &"panel" else 10)
	out.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	out.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	out.content_margin_top = margin
	out.content_margin_bottom = margin
	out.content_margin_left = maxi(6, margin)
	out.content_margin_right = maxi(6, margin)
	return out


static func _forge(kind: StringName) -> ImageTexture:
	var panel := kind == &"panel"
	var tile := Vector2i(192, 192) if panel else Vector2i(128, 74)
	var image := Image.create(tile.x, tile.y, false, Image.FORMAT_RGBA8)
	var iron: Color = FINISHES[kind][0]
	var lip: Color = FINISHES[kind][1]
	var hammer := FastNoiseLite.new()
	hammer.frequency = 0.073
	hammer.seed = 1985
	var dust := RandomNumberGenerator.new()
	dust.seed = 227
	for y in tile.y:
		for x in tile.x:
			var u := mini(x, tile.x - 1 - x)
			var v := mini(y, tile.y - 1 - y)
			# Cut the corners, then nick two opposite shoulders further.
			var cut := 10 if panel else 5
			if (x == u) != (y == v):
				cut -= 3
			var edge := mini(mini(u, v), u + v - cut)
			if edge < 0:
				continue
			var pixel: Color
			if kind == &"focus":
				pixel = _focus(edge, u + v, lip)
			else:
				var scale_wear := hammer.get_noise_2d(x + y * 0.7, y * 1.8)
				var pit := dust.randf() - 0.5
				# Light across the broken ridge, rust in the valley.
				var top := (y == v) if v <= u else (x == u)
				var wear := scale_wear * 0.47 + pit * 0.23
				if wear < -0.31 and edge < 3:
					edge -= 1
				pixel = _bevel(edge, top, wear, lip)
				if edge >= 4:
					pixel = _field(kind, iron, edge, top, wear, x + y)
					if panel and (u + v < 21 or edge == 7):
						pixel = pixel.lerp(lip, clampf(0.35 + wear, 0, 0.8))
			image.set_pixel(x, y, pixel)
	return ImageTexture.create_from_image(image)


static func _bevel(edge: int, top: bool, wear: float, lip: Color) -> Color:
	if edge < 0:
		return Color.TRANSPARENT
	if edge == 0:
		return Color("0d0a09")
	if edge == 3:
		return Color("140f0b")
	var strength := (0.96 if top else 0.58) if edge == 1 else (0.37 if top else 0.26)
	return Color.BLACK.lerp(lip, clampf(strength + wear * 1.4, 0.08, 1.2))


static func _field(kind: StringName, iron: Color, edge: int, top: bool, wear: float, diagonal: int) -> Color:
	var light := wear * 0.57
	if edge < 10:
		light += (0.21 if top else -0.42) * (10.0 - edge) / 6.0
	if kind == &"primary":
		light *= 0.26
	elif kind in [&"hidden", &"disabled"] and diagonal % 9 < 2:
		light -= 0.38
	return Color.BLACK.lerp(iron, 1.0 + light)


## A continuous amber thread and four hot wedge tips. Leave the inset
## patina visible underneath so moving focus never erases a selection.
static func _focus(edge: int, corner: int, lip: Color) -> Color:
	if edge == 0:
		return Color("472009")
	if edge == 1 or edge == 2:
		return Color("fff3bc") if corner < 12 else lip
	if corner <= 10:
		return lip
	if edge < 5:
		return Color("fb8c3140")
	return Color.TRANSPARENT
