extends Node
## Count shader work even on the headless renderer. The windowed slab layout
## and regional probes separately compare the actual shader results to the CPU.

const REGIONS := "res://shaders/ground_stone_regions.gdshaderinc"
const PARTITION := "res://shaders/terrain_surface.gdshaderinc"


func _ready() -> void:
	var regions := _body(REGIONS)
	var sites := "stone_region_sites[i]"
	if regions.count("for(inti=0;i<9;i++)") != 1 \
			or regions.count(sites) != 1 or regions.count("distance(") != 1:
		_fail("regional stone must measure each of nine sites once")
		return
	if regions.contains("floatweights[") or not regions.contains("vec4closest="):
		_fail("regional distances must stay in four lanes")
		return

	var code := _body(PARTITION)
	var inner := code.get_slice("voidterrain_plates(", 1).get_slice("for(intj=0;j<5;", 0)
	var row := code.get_slice("voidterrain_rank_row(", 1).get_slice("}", 0)
	var exit := inner.find("if(f4<min(outer.x,outer.y)){")
	if not inner.contains("if(min(abs(base.x),abs(base.y))>1.0)") \
			or not _three(inner, "row", "base", "0.0,1.0") \
			or not _three(row, "cell", "cell", "1.0,0.0"):
		_fail("inner square offsets or the precision guard changed")
		return
	if exit < 0 or inner.left(exit).count("terrain_rank_row(") != 3 \
			or row.count("terrain_rank_cell(") != 3 or inner.find("return;", exit) < 0:
		_fail("a complete inner square must finish in nine cells before the wider search")
		return
	print("TEST PASS: one regional distance per site and nine cells for a proven inner square")
	get_tree().quit(0)


func _three(code: String, kind: String, centre: String, offset: String) -> bool:
	var start := "terrain_rank_" + kind + "(uv," + centre
	return code.contains(start + ",") and code.contains(start + "+vec2(" + offset + "),") \
		and code.contains(start + "-vec2(" + offset + "),")


func _body(path: String) -> String:
	var code := ""
	for line: String in FileAccess.get_file_as_string(path).split("\n"):
		var text := line.get_slice("//", 0).strip_edges()
		if not text.begins_with("uniform "):
			code += text.replace(" ", "").replace("\t", "")
	return code


func _fail(reason: String) -> void:
	print("TEST FAIL: " + reason)
	get_tree().quit(1)
