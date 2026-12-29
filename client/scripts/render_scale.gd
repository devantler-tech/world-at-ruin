class_name RenderScale
extends RefCounted
## Keeps the game fast on large, sharp screens (#1987).
##
## Full quality draws at window resolution up to 1920×1080 pixels. Lower settings
## reduce the 3D image further. Menus keep the full size of the window.
## Names above characters belong to the 3D world.
##
## Plain scaling is deliberate: FSR was slower here and showed a mesh pattern on stone.

const MOST_PIXELS := 1920.0 * 1080.0


## Share of the window's width and height that the 3D world is drawn at.
static func for_size(size: Vector2) -> float:
	var pixels := size.x * size.y
	return 1.0 if pixels <= MOST_PIXELS else sqrt(MOST_PIXELS / pixels)


## Picture quality scales the capped 3D image. Keep the choice on the viewport
## so a resize always starts from the new window size, never the previous scale.
static func follow(viewport: Viewport, fraction := 1.0) -> void:
	viewport.set_meta(&"_render_fraction", fraction)
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	_apply(viewport)
	var on_resize := _apply.bind(viewport)
	if not viewport.size_changed.is_connected(on_resize):
		viewport.size_changed.connect(on_resize)


static func _apply(viewport: Viewport) -> void:
	var fraction: float = viewport.get_meta(&"_render_fraction")
	viewport.scaling_3d_scale = fraction * for_size(viewport.get_visible_rect().size)
