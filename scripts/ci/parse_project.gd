extends SceneTree


func _initialize() -> void:
	var paths: Variant = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	if not paths is Array or paths.is_empty():
		push_error("No GDScript files supplied to the CI parse gate")
		quit(1)
		return

	var failed := 0
	for path: String in paths:
		var script := ResourceLoader.load("res://" + path, "GDScript") as GDScript
		# The outer command also checks diagnostics for failed scripts left in cache.
		if script == null:
			push_error("GDScript failed the CI parse gate: " + path)
			failed += 1

	print("GDScript gate checked %d files, %d failed" % [paths.size(), failed])
	quit(int(failed != 0))
