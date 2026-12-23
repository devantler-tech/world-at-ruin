extends SceneTree
## Print the notices of the engine and the open-source code built into it.
##
## Run: godot --headless --path client --script res://tools/engine_notices.gd -- <output file>


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("engine_notices: expected one output file")
		quit(1)
		return
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	if file == null:
		printerr("engine_notices: cannot write %s" % args[0])
		quit(1)
		return
	# Flush before judging the write: a full disk can fail only then.
	var stored := file.store_string(_notices())
	file.flush()
	if not stored or file.get_error() != OK:
		printerr("engine_notices: incomplete write to %s" % args[0])
		quit(1)
		return
	file.close()
	quit(0)


func _notices() -> String:
	var text := "World at Ruin is built with Godot Engine.\n\n%s\n" % Engine.get_license_text()
	for component: Dictionary in Engine.get_copyright_info():
		text += "\n%s\n" % component["name"]
		for part: Dictionary in component["parts"]:
			for line: String in part["copyright"]:
				text += "  Copyright %s\n" % line
			text += "  License: %s\n" % part["license"]
	var licenses := Engine.get_license_info()
	for name: String in licenses:
		text += "\n--- %s ---\n\n%s\n" % [name, licenses[name]]
	return text
