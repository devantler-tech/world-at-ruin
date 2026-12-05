class_name CaveTestSupport
extends RefCounted
## Fixtures shared by the cave tests.

const TALUS_PREVIEW_ENV := "WAR_CAVE_FOOT_TALUS"
const CAVE_SCRIPT := preload("res://scripts/cave_system_gen.gd")


## Match the same executable reader as the capture inventory. The trusted tests
## use it to pick the expected behaviour while the preview is retired.
static func has_talus_preview() -> bool:
	var script: Script = CAVE_SCRIPT
	var reader := 'OS.get_environment("%s")' % TALUS_PREVIEW_ENV
	for line in script.get_source_code().split("\n"):
		if line.get_slice("#", 0).contains(reader):
			return true
	return false


static func flat_ground(_x: float, _z: float) -> float:
	return 0.0


static func flat_material(_x: float, _z: float) -> Dictionary:
	return {
		&"color": Color(0.30, 0.27, 0.23),
		&"roughness": 0.88,
		&"normal": Vector3.UP,
		&"height": 0.0,
	}
