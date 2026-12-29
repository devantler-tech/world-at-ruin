class_name PictureQuality
extends RefCounted
## Change only the 3D image. The menu and all other 2D text stay at window resolution.

enum { LOW, BALANCED, FULL }


static func apply(viewport: Viewport, level: int) -> void:
	match level:
		LOW:
			RenderScale.follow(viewport, 0.5)
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		BALANCED:
			RenderScale.follow(viewport, 0.75)
			viewport.msaa_3d = Viewport.MSAA_2X
		_:
			RenderScale.follow(viewport)
			viewport.msaa_3d = ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")
