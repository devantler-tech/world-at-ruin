extends Node
## Quality choices change the world immediately while preserving the UI and
## the 1080p ceiling. Reapplying and resizing must not compound the reduction.

const SMALL := Vector2i(800, 450)
const LARGE := Vector2i(3840, 2160)


func _ready() -> void:
	var view := SubViewport.new()
	add_child(view)
	view.size = SMALL
	RenderScale.follow(view)
	var handlers := view.size_changed.get_connections().size()
	var scales := [0.5, 0.75, 1.0]
	var samples := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X]
	for quality in [2, 0, 0, 1, 2]:
		PictureQuality.apply(view, quality)
		if not _matches(view, SMALL, scales[quality], samples[quality], handlers):
			return
		view.size = LARGE
		await get_tree().process_frame
		if not _matches(view, LARGE, scales[quality] * 0.5, samples[quality], handlers):
			return
		view.size = SMALL
		await get_tree().process_frame
		if not _matches(view, SMALL, scales[quality], samples[quality], handlers):
			return
	print("TEST PASS — picture quality follows resizes and restores the original 3D settings")
	get_tree().quit()


func _matches(view: SubViewport, size: Vector2i, scale: float, samples: int, handlers: int) -> bool:
	if not is_equal_approx(view.scaling_3d_scale, scale) or view.msaa_3d != samples \
			or view.scaling_3d_mode != Viewport.SCALING_3D_MODE_BILINEAR \
			or view.size_changed.get_connections().size() != handlers \
			or view.get_visible_rect().size != Vector2(size) or view.msaa_2d != Viewport.MSAA_DISABLED:
		print("TEST FAIL — at %s, expected 3D scale %s and MSAA %s, got %s and %s" % [
			view.size, scale, samples, view.scaling_3d_scale, view.msaa_3d])
		get_tree().quit(1)
		return false
	return true
