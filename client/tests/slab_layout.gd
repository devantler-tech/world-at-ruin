class_name SlabLayout
extends RefCounted
## Tells the slab tests which stone layout this checkout ships, so they can hold
## exact values for each while #548 replaces one with the other. It goes away
## with the tiled values when the joined layout lands.
##
## Each layout must show all of its own marks and none of the other's, in the
## script and in the shader. Anything else, such as a renamed constant or one
## half changed without the other, is no layout and fails the tests.

const TILED := &"tiled"
const JOINED := &"joined"
const UNKNOWN := "the stone layout is neither the tiled nor the joined one, so no expected values apply"
const FIELD_PATH := "res://scripts/exposed_slab_field.gd"
const SHADER_PATH := "res://shaders/terrain_surface.gdshaderinc"


static func recognise() -> StringName:
	var field := load(FIELD_PATH) as Script
	if field == null:
		return &""
	return judge(field.get_script_constant_map(), FileAccess.get_file_as_string(SHADER_PATH))


static func judge(constants: Dictionary, shader: String) -> StringName:
	var joined := [constants.has(&"BED_SCALE"), constants.has(&"BED_JITTER"),
		shader.contains("float terrain_cell_hash("), shader.contains("vec2 terrain_slab_block(")]
	var tiled := [constants.has(&"HASH_SCALE_F32"),
		shader.contains("terrain_hash3(vec3(cell, 7.0))")]
	if joined.all(_yes) and not tiled.any(_yes):
		return JOINED
	if tiled.all(_yes) and not joined.any(_yes):
		return TILED
	return &""


static func _yes(mark: bool) -> bool:
	return mark
