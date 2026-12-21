# =============================================================================
# validate_model.gd — glTF intake validator (budget + attribution gates)
# =============================================================================
# Rejects any model that (a) has no attribution row in
# godot/docs/ATTRIBUTION_GODOT.md naming its file, or (b) exceeds the mobile
# tri/texture budgets in godot/docs/ASSET_BUDGET.md.
#
# Run headless (no editor, no import):
#
#   godot --headless -s tools_asset/validate_model.gd -- res://assets/models/<file>.glb
#   godot --headless -s tools_asset/validate_model.gd -- res://assets/models
#
# Exit code 0 = pass, 1 = one or more models rejected.
#
# NOTE: when a Godot binary is unavailable, tools_asset/import_model.sh
# performs the same checks with python3 (glTF JSON + PNG header parsing).
# Keep the budgets here in sync with ASSET_BUDGET.md and import_model.sh.
# =============================================================================
extends SceneTree

const ATTRIB_PATH := "res://docs/ATTRIBUTION_GODOT.md"

# Budgets — sync with godot/docs/ASSET_BUDGET.md.
const MAX_TRIS_FIGHTER := 30000
const MAX_TRIS_STAGE := 100000
const MAX_TEXTURES_PER_MODEL := 8
const MAX_TEXTURE_EDGE := 1024  # px; theme/UI textures are capped at 256 elsewhere

var _fail_lines: PackedStringArray = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: godot --headless -s tools_asset/validate_model.gd -- <model-or-dir>")
		quit(2)
		return
	var target: String = args[0]
	var files: PackedStringArray = []
	if DirAccess.dir_exists_absolute(target):
		for f in _list_models(target):
			files.append(f)
	elif FileAccess.file_exists(target):
		files.append(target)
	else:
		push_error("validate_model: not found: %s" % target)
		quit(2)
		return
	if files.is_empty():
		print("validate_model: no .glb/.gltf files under %s — nothing to do" % target)
		quit(0)
		return

	var attrib_text := ""
	if FileAccess.file_exists(ATTRIB_PATH):
		attrib_text = FileAccess.get_file_as_string(ATTRIB_PATH)
	else:
		_fail_lines.append("attribution table missing: %s" % ATTRIB_PATH)

	for path in files:
		_validate(path, attrib_text)

	if _fail_lines.is_empty():
		print("validate_model: all %d model(s) pass" % files.size())
		quit(0)
	else:
		for line in _fail_lines:
			printerr("REJECTED: " + line)
		quit(1)


func _list_models(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		_fail_lines.append("cannot open directory %s" % dir_path)
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if dir.current_is_dir() and not name.begins_with("."):
			out.append_array(_list_models(full))
		elif name.to_lower().ends_with(".glb") or name.to_lower().ends_with(".gltf"):
			out.append(full)
		name = dir.get_next()
	return out


func _validate(path: String, attrib_text: String) -> void:
	var file_name := path.get_file()
	print("validate_model: checking %s" % path)

	# --- Gate 1: attribution row naming this file ---------------------------
	if attrib_text.is_empty() or not attrib_text.contains(file_name):
		_fail_lines.append("%s: no license row in ATTRIBUTION_GODOT.md mentions '%s'" % [path, file_name])
		return  # budget details are moot until provenance exists

	# --- Gate 2: budgets ----------------------------------------------------
	var gltf_text := FileAccess.get_file_as_string(path)
	var gltf: Variant = JSON.parse_string(gltf_text)
	if gltf == null or not (gltf is Dictionary):
		_fail_lines.append("%s: not parseable glTF JSON" % path)
		return
	var g: Dictionary = gltf

	var tris := 0
	for mesh_v in g.get("meshes", []):
		for prim: Dictionary in mesh_v.get("primitives", []):
			var count := 0
			if prim.has("indices"):
				count = int(g.get("accessors", [])[int(prim["indices"])].get("count", 0))
			elif prim.get("attributes", {}).has("POSITION"):
				var pos_i: int = int(prim["attributes"]["POSITION"])
				count = int(g.get("accessors", [])[pos_i].get("count", 0))
			tris += count / 3
	print("  triangles: %d (fighter %d / stage %d)" % [tris, MAX_TRIS_FIGHTER, MAX_TRIS_STAGE])
	if tris > MAX_TRIS_STAGE:
		_fail_lines.append("%s: %d triangles exceeds stage budget %d" % [path, tris, MAX_TRIS_STAGE])
	elif tris > MAX_TRIS_FIGHTER:
		print("  NOTE: over fighter budget — stage/prop intake only")

	var images: Array = g.get("images", [])
	print("  textures: %d (max %d)" % [images.size(), MAX_TEXTURES_PER_MODEL])
	if images.size() > MAX_TEXTURES_PER_MODEL:
		_fail_lines.append("%s: %d textures exceeds budget %d" % [path, images.size(), MAX_TEXTURES_PER_MODEL])
	for img_v in images:
		var img: Dictionary = img_v
		var uri := String(img.get("uri", ""))
		if uri.is_empty() or uri.begins_with("data:"):
			continue  # embedded; size enforced at import time
		var tex_path := path.get_base_dir().path_join(uri)
		if not FileAccess.file_exists(tex_path):
			_fail_lines.append("%s: missing texture file '%s'" % [path, uri])
			continue
		var edge := _png_max_edge(tex_path)
		if edge > 0:
			print("  texture %s: max edge %d (limit %d)" % [uri, edge, MAX_TEXTURE_EDGE])
			if edge > MAX_TEXTURE_EDGE:
				_fail_lines.append("%s: texture '%s' edge %d exceeds %d px" % [path, uri, edge, MAX_TEXTURE_EDGE])


## Reads the PNG IHDR to get the max edge without decoding pixels.
## Returns -1 for non-PNG external files (checked at import time instead).
func _png_max_edge(tex_path: String) -> int:
	var f := FileAccess.open(tex_path, FileAccess.READ)
	if f == null:
		return -1
	var head := f.get_buffer(24)
	if head.size() < 24 or head.decode_u32(0) != 0x89504E47:
		return -1
	var w := head.decode_u32(16)
	var h := head.decode_u32(20)
	return maxi(w, h)
