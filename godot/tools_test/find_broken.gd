# find_broken.gd — SceneTree script that loads every .gd under res://scripts and
# res://tests and reports files that fail to load/compile, with error text.
# Run: godot --headless --path <repo>/godot -s tools_test/find_broken.gd
# Protocol: prints "TRY: <path>" before each load attempt, then "OK: <path>" or
# nothing on failure (Godot prints the SCRIPT ERROR / Parse Error to stderr
# between TRY and the next marker, so the wrapper can correlate), and finally
# "BROKEN_TOTAL: N". Exit code is always 0 (reporting tool).
extends SceneTree

var _checked := 0

func _initialize() -> void:
	var broken: Array[String] = []
	for root_path in ["res://scripts", "res://tests"]:
		var dir := DirAccess.open(root_path)
		if dir == null:
			print("BROKEN_ROOT: %s (cannot open)" % root_path)
			continue
		_walk(dir, root_path, broken)
	print("BROKEN_TOTAL: %d broken of %d checked" % [broken.size(), _checked])
	for path in broken:
		print("BROKEN: %s" % path)
	quit(0)

func _walk(dir: DirAccess, prefix: String, broken: Array[String]) -> void:
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var path := prefix + "/" + name
		if dir.current_is_dir():
			if not name.begins_with("."):
				var sub := DirAccess.open(path)
				if sub != null:
					_walk(sub, path, broken)
		elif name.ends_with(".gd") and name != "find_broken.gd":
			_checked += 1
			print("TRY: %s" % path)
			var script: Script = load(path)
			if script == null:
				broken.append(path)
			elif script is GDScript and not (script as GDScript).can_instantiate():
				# A parsed-but-uninstantiable GDScript usually means a compile error.
				broken.append(path)
			else:
				print("OK: %s" % path)
		name = dir.get_next()
	dir.list_dir_end()
