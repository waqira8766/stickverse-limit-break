extends SceneTree
## missing_refs.gd — godot --headless -s tools_evidence/missing_refs.gd
## Naive text scan of res:// for .tscn/.gd/.gdshader/.json files, extracts any
## res:// path-shaped substrings, and reports referenced-but-missing targets.
## Catches broken worker output (scenes pointing at deleted/renamed scripts).
## Skips .godot/ and build/export directories. Exit 1 if missing refs found.

const SKIP_DIRS := [".godot", "build", "dist", "export", ".tmp"]
const SCAN_EXT := ["tscn", "gd", "gdshader", "json", "tres"]
const REF_RE := "res://[A-Za-z0-9_/\\.@\\-]+\\.[A-Za-z0-9_]+"

var _missing: PackedStringArray = []
var _checked: int = 0
var _scanned: int = 0


func _initialize() -> void:
	var files := _walk("res://")
	for f in files:
		_scan_file(f)
	print("=== missing_refs: scanned %d files, checked %d unique refs ===" % [_scanned, _checked])
	if _missing.is_empty():
		print("RESULT: no missing refs")
		quit(0)
	else:
		print("RESULT: %d missing refs" % _missing.size())
		for m in _missing:
			print("  MISSING ", m)
		quit(1)


func _is_skipped(path: String) -> bool:
	for s in SKIP_DIRS:
		if path.contains("/" + s + "/") or path.begins_with("res://" + s):
			return true
	return false


func _walk(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if d.current_is_dir():
			if not _is_skipped(full):
				out.append_array(_walk(full))
		else:
			out.append(full)
		name = d.get_next()
	return out


func _scan_file(path: String) -> void:
	var ext := path.get_extension().to_lower()
	if not SCAN_EXT.has(ext):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	_scanned += 1
	var text := f.get_as_text()
	var re := RegEx.new()
	re.compile(REF_RE)
	for m in re.search_all(text):
		var ref := m.get_string()
		if _is_skipped(ref):
			continue
		# Ignore URLs-of-noise like res://... inside comments is fine to still check.
		if not ResourceLoader.exists(ref) and not FileAccess.file_exists(ref) \
				and not DirAccess.dir_exists_absolute(ref):
			_checked += 1
			var tag := "%s -> %s" % [path, ref]
			if not _missing.has(tag):
				_missing.append(tag)
		else:
			_checked += 1
