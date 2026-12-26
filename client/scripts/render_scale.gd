class_name RenderScale
extends RefCounted
## Keeps the game fast on large, sharp screens (#1987).
##
## The time to draw a frame grows with the number of pixels. Up to 1920×1080 nothing
## changes. Above that the 3D world is drawn with that many pixels and scaled up, while
## menus keep the full size of the window. Names above characters belong to the 3D world.
##
## Plain scaling is deliberate: FSR was slower here and showed a mesh pattern on stone.

const MOST_PIXELS := 1920.0 * 1080.0


## Share of the window's width and height that the 3D world is drawn at.
static func for_size(size: Vector2) -> float:
	var pixels := size.x * size.y
	return 1.0 if pixels <= MOST_PIXELS else sqrt(MOST_PIXELS / pixels)


## Apply the limit now and every time the window changes size.
static func follow(viewport: Viewport) -> void:
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	_apply(viewport)
	viewport.size_changed.connect(_apply.bind(viewport))


static func _apply(viewport: Viewport) -> void:
	viewport.scaling_3d_scale = for_size(viewport.get_visible_rect().size)
