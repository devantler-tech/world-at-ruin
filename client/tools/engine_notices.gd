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
	file.store_string(
		"World at Ruin is built with Godot Engine.\n\n%s\n" % Engine.get_license_text()
	)
	for component: Dictionary in Engine.get_copyright_info():
		file.store_string("\n%s\n" % component["name"])
		for part: Dictionary in component["parts"]:
			for line: String in part["copyright"]:
				file.store_string("  Copyright %s\n" % line)
			file.store_string("  License: %s\n" % part["license"])
	var licenses := Engine.get_license_info()
	for name: String in licenses:
		file.store_string("\n--- %s ---\n\n%s\n" % [name, licenses[name]])
	file.close()
	quit(0)
