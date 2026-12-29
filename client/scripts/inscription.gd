extends RefCounted
## First-party title lettering, drawn here under the repository's LICENSE.md.
## Each entry gives the width and one or more closed contours in x,y pairs
## on a 28-unit cap line. No font files, samples or system fonts are needed.

const CUTS := {
	"A": [24, [0,28, 12,0, 13,0, 24,28, 16,28, 18,26, 16,20, 7,20, 5,26, 7,28], [8,17, 15,17, 12,8]],
	"B": [21, [0,0, 13,0, 19,5, 19,11, 15,13, 21,17, 21,23, 15,28, 0,28, 2,25, 2,3], [6,3, 6,12, 12,12, 15,10, 15,6, 12,3], [6,15, 6,25, 13,25, 17,22, 17,18, 13,15]],
	"C": [22, [21,1, 21,9, 17,4, 11,3, 6,7, 5,15, 7,22, 13,25, 19,23, 22,19, 21,26, 12,28, 5,26, 0,19, 0,9, 5,2, 12,0]],
	"D": [23, [0,0, 13,0, 20,4, 23,10, 23,19, 18,26, 12,28, 0,28, 2,25, 2,3], [6,3, 6,25, 12,25, 17,21, 18,11, 16,6, 12,3]],
	"E": [18, [0,0, 18,0, 18,6, 14,3, 6,3, 6,12, 13,12, 16,10, 16,17, 13,15, 6,15, 6,25, 14,25, 18,21, 17,28, 0,28, 2,25, 2,3]],
	"F": [18, [0,0, 18,0, 18,6, 14,3, 6,3, 6,13, 13,13, 16,11, 16,18, 13,16, 6,16, 6,25, 9,28, 0,28, 2,25, 2,3]],
	"G": [23, [21,1, 21,9, 17,4, 11,3, 6,7, 5,15, 7,22, 13,25, 17,24, 17,17, 13,14, 23,14, 21,17, 21,26, 12,28, 5,26, 0,19, 0,9, 5,2, 12,0]],
	"H": [24, [0,0, 8,0, 6,3, 6,12, 18,12, 18,3, 16,0, 24,0, 22,3, 22,25, 24,28, 16,28, 18,25, 18,15, 6,15, 6,25, 8,28, 0,28, 2,25, 2,3]],
	"I": [9, [0,0, 9,0, 6.5,3, 6.5,25, 9,28, 0,28, 2.5,25, 2.5,3]],
	"J": [15, [6,0, 15,0, 13,3, 13,22, 9,27, 4,28, 0,27, 0,20, 4,25, 7,25, 9,22, 9,3]],
	"K": [23, [0,0, 8,0, 6,3, 6,14, 17,2, 16,0, 23,0, 11,13, 23,28, 15,28, 16,26, 8,16, 6,18, 6,25, 8,28, 0,28, 2,25, 2,3]],
	"L": [19, [0,0, 9,0, 6,3, 6,25, 14,25, 19,20, 18,28, 0,28, 2,25, 2,3]],
	"M": [30, [0,28, 3,0, 5,0, 15,21, 25,0, 27,0, 30,28, 22,28, 25,25, 24,10, 15,28, 13,28, 5,10, 4,25, 6,28]],
	"N": [24, [0,0, 6,0, 19,19, 19,3, 16,0, 24,0, 22,3, 22,28, 20,28, 5,7, 5,25, 8,28, 0,28, 2,25, 2,3]],
	"O": [24, [0,10, 5,2, 12,0, 19,2, 24,10, 24,18, 19,26, 12,28, 5,26, 0,18], [5,9, 5,17, 7,23, 12,25, 17,23, 19,19, 19,11, 17,5, 12,3, 7,5]],
	"P": [21, [0,0, 14,0, 20,5, 20,12, 14,17, 6,17, 6,25, 9,28, 0,28, 2,25, 2,3], [6,3, 6,14, 12,14, 16,11, 16,6, 12,3]],
	"Q": [25, [0,10, 5,2, 12,0, 19,2, 24,10, 24,18, 20,24, 25,28, 19,28, 17,27, 12,28, 5,26, 0,18], [5,9, 5,17, 7,23, 12,25, 14,25, 10,19, 15,19, 18,22, 19,18, 19,11, 17,5, 12,3, 7,5]],
	"R": [23, [0,0, 14,0, 20,5, 20,11, 14,16, 23,28, 17,28, 9,16, 6,16, 6,25, 8,28, 0,28, 2,25, 2,3], [6,3, 6,13, 12,13, 16,10, 16,6, 12,3]],
	"S": [19, [17,1, 17,8, 13,3, 7,3, 4,6, 5,9, 17,16, 19,22, 15,27, 7,28, 0,26, 0,19, 4,24, 10,25, 15,22, 14,19, 2,12, 0,6, 5,1, 12,0]],
	"T": [21, [1,0, 20,0, 21,7, 17,3, 12.5,3, 12.5,25, 15,28, 6,28, 8.5,25, 8.5,3, 4,3, 0,7]],
	"U": [24, [0,0, 8,0, 6,3, 6,21, 10,25, 15,25, 19,21, 19,3, 17,0, 24,0, 22,3, 22,22, 17,27, 11,28, 6,26, 2,22, 2,3]],
	"V": [24, [0,0, 8,0, 6,2, 13,20, 19,2, 17,0, 24,0, 13,28, 11,28]],
	"W": [33, [0,0, 8,0, 6,3, 11,20, 17,2, 24,20, 29,3, 27,0, 33,0, 25,28, 23,28, 16,11, 11,28, 9,28]],
	"X": [22, [0,0, 8,0, 7,2, 12,11, 17,2, 16,0, 22,0, 14,13, 22,28, 15,28, 16,26, 10,17, 5,26, 6,28, 0,28, 9,14]],
	"Y": [23, [0,0, 8,0, 7,2, 12,13, 18,2, 17,0, 23,0, 13,16, 13,25, 15,28, 7,28, 9,25, 9,16]],
	"Z": [20, [1,0, 20,0, 6,25, 15,25, 20,21, 19,28, 0,28, 14,3, 5,3, 0,7]],
}

const PAGE := Vector2i(512, 64)


## Supersample a page of capitals then filter it down to the requested
## size. A whole title therefore needs only one texture at any resolution.
static func make(scale: int) -> Font:
	var em := 36 * scale
	var size := Vector2i(em, 0)
	var face := FontFile.new()
	face.fixed_size = em
	face.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_ENABLED
	face.allow_system_fallback = false
	face.set_cache_ascent(0, em, 32 * scale)
	face.set_cache_descent(0, em, 4 * scale)
	var atlas := Image.create(PAGE.x * 4, PAGE.y * 4, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(1, 1, 1, 0))
	var pos := Vector2i(2, 2)
	for mark: String in CUTS:
		var width: int = CUTS[mark][0]
		if pos.x + width >= PAGE.x:
			pos = Vector2i(2, 32)
		var glyph := mark.unicode_at(0)
		var extent := Vector2i(width, 28)
		_cut(atlas, pos * 4, CUTS[mark].slice(1))
		face.set_glyph_advance(0, em, glyph, Vector2(width + 3, 0) * scale)
		face.set_glyph_offset(0, size, glyph, Vector2(1, -28) * scale)
		face.set_glyph_size(0, size, glyph, extent * scale)
		face.set_glyph_uv_rect(0, size, glyph, Rect2i(pos * scale, extent * scale))
		face.set_glyph_texture_idx(0, size, glyph, 0)
		pos.x += width + 4
	face.set_glyph_advance(0, em, 32, Vector2(10, 0) * scale)
	atlas.resize(PAGE.x * scale, PAGE.y * scale, Image.INTERPOLATE_LANCZOS)
	face.set_texture_image(0, size, 0, atlas)
	face.fallbacks = [ThemeDB.fallback_font]
	return face


## Cross each contour at the centre of a subpixel. Crossing pairs leave
## holes in the bowls of a B or O regardless of the winding of the cuts.
static func _cut(atlas: Image, origin: Vector2i, polygons: Array) -> void:
	for row in 112:
		var y := (row + 0.5) * 0.25
		var crosses := PackedInt32Array()
		for points: Array in polygons:
			for i in range(0, points.size(), 2):
				var top: float = points[i - 1]
				var bottom: float = points[i + 1]
				if (top <= y) != (bottom <= y):
					var x := lerpf(points[i - 2], points[i], (y - top) / (bottom - top))
					crosses.append(roundi(x * 4))
		crosses.sort()
		for i in range(0, crosses.size(), 2):
			var start := origin + Vector2i(crosses[i], row)
			atlas.fill_rect(Rect2i(start, Vector2i(crosses[i + 1] - crosses[i], 1)), Color.WHITE)
