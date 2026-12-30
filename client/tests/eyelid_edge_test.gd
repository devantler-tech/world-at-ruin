extends "res://tests/boolean_verdict.gd"
## Only the animated eye may carry a lash. A narrow, dark trough in
## the static face chart leaves a second lid behind as the eye shuts.


func _ready() -> void:
	var skin := StandardMaterial3D.new()
	FaceFinish.apply(skin, "skin_male_light")
	var ink := skin.detail_albedo.get_image()
	var relief := skin.detail_normal.get_image()
	for tile in 4:
		var offset := Vector2i(tile % 2, tile >> 1) * FaceFinish.SIZE
		for centre in [154, 293]:
			for x in range(centre - 5, centre + 6):
				for y in range(211, 219):
					var p := offset + Vector2i(x, y)
					var above := ink.get_pixelv(p + Vector2i.UP * 4).g
					var below := ink.get_pixelv(p + Vector2i.DOWN * 4).g
					var dip := minf(above, below) - ink.get_pixelv(p).g
					_check(dip < 0.14, true, "fixed upper lash on the skin at %s" % p)
					# Tangent follows the vertical axis of the face chart.
					var slope := relief.get_pixelv(p).r
					_check(absf(slope - 0.5) < 0.02, true, "fixed upper groove at %s" % p)
					if _failed:
						return
	print("TEST PASS — both sockets keep a soft shadow without a fixed lash on all four faces")
	get_tree().quit()
