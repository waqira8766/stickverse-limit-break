extends SceneTree
## Standalone data validator for godot/data (W58 data-integrity tooling).
##
## Validates JSON data WITHOUT loading gameplay classes: parse-only plus pure
## schema/reference/range checks. Safe to run in CI on any machine with a
## Godot binary; never mutates data files. `--fix-dry-run` only REPORTS
## proposed fixes.
##
## Usage (headless, from repo root or godot/):
##   godot --headless --path godot --script res://tools_data/validate.gd
##   godot --headless --path godot --script res://tools_data/validate.gd -- --fix-dry-run

const DATA_DIR := "res://data"

const FIGHTER_TOP_KEYS := {
	"id": TYPE_STRING,
	"universe": TYPE_STRING,
	"name": TYPE_STRING,
	"archetype": TYPE_STRING,
	"stats": TYPE_DICTIONARY,
	"style": TYPE_DICTIONARY,
	"normalSet": TYPE_DICTIONARY,
	"specials": TYPE_ARRAY,
	"ultimate": TYPE_STRING,
	"moves": TYPE_ARRAY,
	"forms": TYPE_ARRAY,
}

const STAT_RANGES := {
	"maxHealth": [100.0, 5000.0],
	"walkSpeed": [0.5, 20.0],
	"runSpeed": [0.5, 30.0],
	"airSpeed": [0.5, 30.0],
	"jumpVelocity": [1.0, 40.0],
	"weight": [0.2, 5.0],
	"damageMultiplier": [0.1, 5.0],
	"meterGainMultiplier": [0.1, 5.0],
	"energyRegen": [0.0, 5.0],
}

const MOVE_KEYS := {
	"id": TYPE_STRING,
	"name": TYPE_STRING,
	"kind": TYPE_STRING,
	"startup": TYPE_INT,
	"active": TYPE_INT,
	"recovery": TYPE_INT,
	"duration": TYPE_INT,
	"damage": TYPE_FLOAT,
	"hitLevel": TYPE_STRING,
	"hitstun": TYPE_INT,
	"blockstun": TYPE_INT,
	"hitstop": TYPE_INT,
	"energyCost": TYPE_FLOAT,
	"cooldownTicks": TYPE_INT,
}

const MOVE_RANGES := {
	"startup": [0.0, 600.0],
	"active": [0.0, 120.0],
	"recovery": [0.0, 600.0],
	"duration": [1.0, 1200.0],
	"damage": [0.0, 900.0],
	"hitstun": [0.0, 300.0],
	"blockstun": [0.0, 300.0],
	"hitstop": [0.0, 60.0],
	"energyCost": [0.0, 100.0],
	"cooldownTicks": [0.0, 5000.0],
}

const STAGE_IDS: Array[String] = [
	"celestial-torii", "dragonball", "onepiece", "naruto", "jojo", "bleach",
]
const EXPECTED_STAGE_COUNT := 6

var _fail_total := 0
var _files_scanned := 0
var _dry_run := false
var _per_file: Dictionary = {} # path -> Array[String] errors
var _fixes: Array[String] = [] # dry-run proposed fixes (never written)
var _fighter_ids: Array[String] = []
var _fighter_files: Array[String] = []
var _move_ids: Array[String] = []
var _cinematic_fighter_refs: Array[String] = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_dry_run = args.has("--fix-dry-run")
	var t0 := Time.get_ticks_msec()

	_scan_all_json()
	_validate_fighters()
	_validate_cinematics()
	_validate_stages()
	_validate_manifests()
	_validate_reports()

	_print_report(Time.get_ticks_msec() - t0)
	quit(1 if _fail_total > 0 else 0)


# ---------------------------------------------------------------- scanning ---

func _scan_all_json() -> void:
	var json_files := _list_json(DATA_DIR)
	for path: String in json_files:
		_files_scanned += 1
		var text := FileAccess.get_file_as_string(path)
		if text.is_empty():
			_error(path, "file is empty")
			continue
		var parsed: Variant = JSON.parse_string(text)
		if parsed == null:
			_error(path, "JSON parse error")
			continue
		var bad := []
		if not _all_numbers_finite(parsed, "%s<root>" % path.get_file(), bad):
			for b: String in bad:
				_error(path, b)
	if _files_scanned == 0:
		_error(DATA_DIR, "no .json files found under data/")

	# Track which files are missing entirely so CI output shows concrete gaps.
	for required: String in [
		"%s/fighters" % DATA_DIR,
		"%s/roster_manifest.json" % DATA_DIR,
	]:
		if not FileAccess.file_exists(required) and not DirAccess.dir_exists_absolute(required):
			_note("MISSING: %s (owner worker has not shipped it yet)" % required)


func _list_json(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		_error(dir_path, "cannot open directory")
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := "%s/%s" % [dir_path, entry]
		if dir.current_is_dir():
			out.append_array(_list_json(full))
		elif entry.ends_with(".json"):
			out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out


func _all_numbers_finite(node: Variant, where: String, bad: Array) -> bool:
	match typeof(node):
		TYPE_FLOAT:
			if is_nan(node) or is_inf(node):
				bad.append("%s: non-finite number (NaN/Inf)" % where)
				return false
			return true
		TYPE_DICTIONARY:
			var ok := true
			for key: Variant in node:
				ok = _all_numbers_finite(key, "%s.<key>" % where, bad) and ok
				ok = _all_numbers_finite(node[key], "%s.%s" % [where, key], bad) and ok
			return ok
		TYPE_ARRAY:
			var ok := true
			for i: int in node.size():
				ok = _all_numbers_finite(node[i], "%s[%d]" % [where, i], bad) and ok
			return ok
		_:
			return true


# ---------------------------------------------------------------- fighters ---

func _validate_fighters() -> void:
	var fdir := "%s/fighters" % DATA_DIR
	if not DirAccess.dir_exists_absolute(fdir):
		_note("SKIP: fighters/ directory absent")
		return
	var seen_ids := {}
	for path: String in _list_json(fdir):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is not Dictionary:
			_error(path, "root must be an object")
			continue
		var fid := _validate_fighter(path, parsed, seen_ids)
		if fid != "":
			_fighter_ids.append(fid)
			_fighter_files.append(path.get_file().get_basename())


func _validate_fighter(path: String, data: Dictionary, seen_ids: Dictionary) -> String:
	var fid := str(data.get("id", ""))
	if fid == "":
		_error(path, "missing string field 'id'")
		return ""

	# Schema keys + types.
	for key: String in FIGHTER_TOP_KEYS:
		if not data.has(key):
			_error(path, "missing key '%s'" % key)
			_propose_fix("add empty '%s' to %s" % [key, path])
		elif not _type_ok(data[key], FIGHTER_TOP_KEYS[key]):
			_error(path, "key '%s' has wrong type: expected %s, got %s" % [
				key, type_string(FIGHTER_TOP_KEYS[key]), type_string(typeof(data[key]))])

	# Duplicate fighter ids across files.
	if seen_ids.has(fid):
		_error(path, "duplicate fighter id '%s' (also in %s)" % [fid, seen_ids[fid]])
	else:
		seen_ids[fid] = path

	# Id prefix conventions.
	if not str(data.get("universe", "")).is_valid_identifier() and data.get("universe", "") == "":
		_error(path, "'universe' must be a non-empty string")
	if str(data.get("archetype", "")) == "":
		_error(path, "'archetype' must be a non-empty string")

	var move_ids := _validate_moves(path, data, fid)
	for mid: String in move_ids:
		_move_ids.append(mid)
	_validate_chain_targets(path, data, move_ids)

	_validate_normal_set(path, data.get("normalSet", {}), move_ids, fid)
	for special: Variant in data.get("specials", []):
		if typeof(special) != TYPE_STRING or not move_ids.has(special):
			_error(path, "specials entry '%s' is not a move id in this file" % str(special))
	var ult: Variant = data.get("ultimate", "")
	if typeof(ult) != TYPE_STRING or not move_ids.has(ult):
		_error(path, "ultimate '%s' is not a move id in this file" % str(ult))

	# Stats + palette.
	var stats: Variant = data.get("stats", {})
	if stats is Dictionary:
		for key: String in STAT_RANGES:
			if stats.has(key):
				var v: Variant = stats[key]
				if typeof(v) not in [TYPE_FLOAT, TYPE_INT]:
					_error(path, "stats.%s must be a number" % key)
				elif not _in_range(v, STAT_RANGES[key]):
					_error(path, "stats.%s=%s outside plausible range %s" % [key, v, STAT_RANGES[key]])

	var style: Variant = data.get("style", {})
	if style is Dictionary:
		var palette: Variant = style.get("palette", {})
		if palette is Dictionary:
			if palette.is_empty():
				_error(path, "style.palette is empty")
				_propose_fix("generate default palette for %s" % path)
			for key: String in palette:
				if not _is_valid_hex(str(palette[key])):
					_error(path, "style.palette.%s='%s' is not valid #RRGGBB hex" % [key, palette[key]])

	# Forms.
	var forms: Variant = data.get("forms", [])
	if forms is Array:
		for i: int in forms.size():
			var form: Variant = forms[i]
			if form is not Dictionary:
				_error(path, "forms[%d] must be an object" % i)
				continue
			for ckey: String in ["aura", "hairColor", "eyeColor", "accent"]:
				if form.has(ckey) and not _is_valid_hex(str(form[ckey])):
					_error(path, "forms[%d].%s='%s' is not valid #RRGGBB hex" % [i, ckey, form[ckey]])
			var up: Variant = form.get("upgradedSpecial", "")
			if str(up) != "" and not move_ids.has(up):
				_error(path, "forms[%d].upgradedSpecial '%s' is not a move id" % [i, up])
			if int(form.get("unlockMastery", -1)) < 0:
				_error(path, "forms[%d].unlockMastery must be >= 0" % i)
	return fid


func _validate_moves(path: String, data: Dictionary, fid: String) -> Dictionary:
	var move_ids := {}
	var moves: Variant = data.get("moves", [])
	if moves is not Array:
		return move_ids
	for i: int in moves.size():
		var mv: Variant = moves[i]
		if mv is not Dictionary:
			_error(path, "moves[%d] must be an object" % i)
			continue
		var mid := str(mv.get("id", ""))
		if mid == "":
			_error(path, "moves[%d] missing id" % i)
			continue
		if not mid.begins_with(fid + "_"):
			_error(path, "move id '%s' is not prefixed with fighter id '%s_'" % [mid, fid])
			_propose_fix("rename move '%s' to '%s_%s'" % [mid, fid, mid])
		if move_ids.has(mid):
			_error(path, "duplicate move id '%s'" % mid)
		move_ids[mid] = true

		# Schema keys + types.
		for key: String in MOVE_KEYS:
			if not mv.has(key):
				_error(path, "move '%s' missing key '%s'" % [mid, key])
			elif not _type_ok(mv[key], MOVE_KEYS[key]):
				_error(path, "move '%s' key '%s' has wrong type: expected %s, got %s" % [
					mid, key, type_string(MOVE_KEYS[key]), type_string(typeof(mv[key]))])
		# Plausible ranges.
		for key: String in MOVE_RANGES:
			if mv.has(key) and typeof(mv[key]) in [TYPE_FLOAT, TYPE_INT]:
				if not _in_range(mv[key], MOVE_RANGES[key]):
					_error(path, "move '%s' %s=%s outside plausible range %s" % [
						mid, key, mv[key], MOVE_RANGES[key]])
		# Frame-data consistency: duration >= startup + active (tolerance for
		# recovery overlap in cancels) and hit windows inside duration.
		var dur := float(mv.get("duration", 0))
		var startup := float(mv.get("startup", 0))
		var active := float(mv.get("active", 0))
		if startup + active > dur + 0.5:
			_error(path, "move '%s': startup+active (%d) exceeds duration (%d)" % [mid, int(startup + active), int(dur)])
		var hits: Variant = mv.get("hits", [])
		if hits is Array:
			for h: int in hits.size():
				var hit: Variant = hits[h]
				if hit is not Dictionary:
					_error(path, "move '%s' hits[%d] must be an object" % [mid, h])
					continue
				var hs := int(hit.get("start", -1))
				var he := int(hit.get("end", -1))
				if hs < 0 or he < hs:
					_error(path, "move '%s' hits[%d]: start/end window invalid (%d..%d)" % [mid, h, hs, he])
				elif he > dur:
					_error(path, "move '%s' hits[%d] end (%d) exceeds duration (%d)" % [mid, h, he, int(dur)])
				var hdmg: Variant = hit.get("damage", 0.0)
				if typeof(hdmg) in [TYPE_FLOAT, TYPE_INT] and (hdmg < 0.0 or not _in_range(hdmg, MOVE_RANGES["damage"])):
					_error(path, "move '%s' hits[%d].damage=%s outside plausible range" % [mid, h, hdmg])
				for hkey: String in ["offsetX", "offsetY", "offsetZ", "radius"]:
					if hit.has(hkey) and typeof(hit[hkey]) in [TYPE_FLOAT, TYPE_INT] and is_nan(float(hit[hkey])):
						_error(path, "move '%s' hits[%d].%s is NaN" % [mid, h, hkey])
				var lvl := str(hit.get("hitLevel", mv.get("hitLevel", "")))
				if lvl == "":
					_error(path, "move '%s' hits[%d] missing hitLevel" % [mid, h])
	return move_ids


## Second pass: chain targets may reference moves defined later in the file,
## so resolve them only after the full move-id set is collected.
func _validate_chain_targets(path: String, data: Dictionary, move_ids: Dictionary) -> void:
	var moves: Variant = data.get("moves", [])
	if moves is not Array:
		return
	for i: int in moves.size():
		var mv: Variant = moves[i]
		if mv is not Dictionary:
			continue
		var mid := str(mv.get("id", ""))
		var chains: Variant = mv.get("chains", [])
		if chains is not Array:
			continue
		for c: int in chains.size():
			var chain: Variant = chains[c]
			if chain is not Dictionary:
				_error(path, "move '%s' chains[%d] must be an object" % [mid, c])
				continue
			var target := str(chain.get("target", ""))
			if target == "":
				_error(path, "move '%s' chains[%d] missing target" % [mid, c])
			elif not move_ids.has(target):
				_error(path, "move '%s' chains[%d] target '%s' does not exist in this file" % [mid, c, target])
				_propose_fix("remove or retarget chain '%s' -> '%s'" % [mid, target])


func _validate_normal_set(path: String, ns: Variant, move_ids: Dictionary, fid: String) -> void:
	if ns is not Dictionary:
		return
	for key: String in ["lightChain", "heavy", "forwardHeavy", "downHeavy", "airLight", "airHeavy"]:
		if not ns.has(key):
			_error(path, "normalSet missing key '%s'" % key)
			_propose_fix("add default normalSet.%s for %s" % [key, path])
			continue
		var v: Variant = ns[key]
		if key == "lightChain":
			if v is not Array:
				_error(path, "normalSet.lightChain must be an array")
				continue
			for i: int in v.size():
				if not move_ids.has(str(v[i])):
					_error(path, "normalSet.lightChain[%d]='%s' is not a move id" % [i, v[i]])
		else:
			if not move_ids.has(str(v)):
				_error(path, "normalSet.%s='%s' is not a move id" % [key, v])


# -------------------------------------------------------------- cinematics ---

func _validate_cinematics() -> void:
	var cdir := "%s/cinematics" % DATA_DIR
	if not DirAccess.dir_exists_absolute(cdir):
		_note("SKIP: cinematics/ directory absent (no cinematic data shipped yet)")
		return
	for path: String in _list_json(cdir):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is not Dictionary:
			_error(path, "root must be an object")
			continue
		for fkey: String in ["fighter", "fighterId", "subject"]:
			if parsed.has(fkey):
				_cinematic_fighter_refs.append(str(parsed[fkey]))
		# The cinematic id is the fighter id itself (one ultimate cinematic
		# per fighter), so validate it against the roster.
		if parsed.has("id"):
			_cinematic_fighter_refs.append(str(parsed["id"]))
		var beats: Variant = parsed.get("beats", [])
		if beats is not Array:
			_error(path, "cinematic missing 'beats' array")
			continue
		var last_tick := -1
		var final_count := 0
		var max_tick := -1
		for i: int in beats.size():
			var beat: Variant = beats[i]
			if beat is not Dictionary:
				_error(path, "beats[%d] must be an object" % i)
				continue
			var tick := int(beat.get("tick", -1))
			if tick < last_tick:
				_error(path, "beats[%d].tick=%d is not monotonic (previous %d)" % [i, tick, last_tick])
			last_tick = maxi(last_tick, tick)
			max_tick = maxi(max_tick, tick)
			var kind := str(beat.get("kind", ""))
			# The final damage beat is the single 'damage' beat carrying the
			# ultimate's payload.
			if kind == "damage":
				final_count += 1
			if beat.has("fighter") and not _fighter_ids.has(str(beat["fighter"])):
				_error(path, "beats[%d] references unknown fighter '%s'" % [i, beat["fighter"]])
		if final_count != 1:
			_error(path, "expected exactly one 'damage' beat, found %d" % final_count)
		var declared := int(parsed.get("duration_ticks", -1))
		if declared >= 0 and max_tick > declared:
			_error(path, "last beat tick %d exceeds declared duration_ticks %d" % [max_tick, declared])


# ------------------------------------------------------------------ stages ---

func _validate_stages() -> void:
	var path := "%s/stages.json" % DATA_DIR
	if not FileAccess.file_exists(path):
		_note("SKIP: %s absent (stage worker has not shipped it yet)" % path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var stages: Variant = parsed
	# Accept either a bare array or {stages: [...]}.
	if stages is Dictionary and stages.has("stages"):
		stages = stages["stages"]
	if stages is not Array:
		_error(path, "root must be an array of stages (or {stages: [...]})")
		return
	if stages.size() != EXPECTED_STAGE_COUNT:
		_error(path, "expected %d stages, found %d" % [EXPECTED_STAGE_COUNT, stages.size()])
	var seen := {}
	for i: int in stages.size():
		var stage: Variant = stages[i]
		if stage is not Dictionary:
			_error(path, "stages[%d] must be an object" % i)
			continue
		var sid := str(stage.get("id", ""))
		if sid == "":
			_error(path, "stages[%d] missing id" % i)
		elif not STAGE_IDS.has(sid):
			_error(path, "stages[%d].id='%s' is not in the ArenaThemeId set %s" % [i, sid, STAGE_IDS])
		elif seen.has(sid):
			_error(path, "duplicate stage id '%s'" % sid)
		else:
			seen[sid] = true
		var palette: Variant = stage.get("palette", {})
		if palette is not Dictionary or palette.is_empty():
			_error(path, "stages[%d] ('%s') missing palette" % [i, sid])
		else:
			for key: String in palette:
				if not _is_valid_hex(str(palette[key])):
					_error(path, "stages[%d].palette.%s='%s' is not valid #RRGGBB hex" % [i, key, palette[key]])


# --------------------------------------------------------------- manifests ---

func _validate_manifests() -> void:
	var rpath := "%s/roster_manifest.json" % DATA_DIR
	if not FileAccess.file_exists(rpath):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(rpath))
	if parsed is not Dictionary:
		_error(rpath, "root must be an object")
		return
	var ids: Array[String] = []
	var fentries: Variant = parsed.get("fighters", [])
	if fentries is not Array:
		_error(rpath, "missing 'fighters' array")
	else:
		for i: int in fentries.size():
			var e: Variant = fentries[i]
			if e is not Dictionary or str(e.get("id", "")) == "":
				_error(rpath, "fighters[%d] must be an object with 'id'" % i)
				continue
			ids.append(str(e["id"]))
	# roster ids ↔ fighter files.
	for id: String in ids:
		if not _fighter_files.has(id):
			_error(rpath, "roster id '%s' has no fighter file godot/data/fighters/%s.json" % [id, id])
	for file_id: String in _fighter_files:
		if not ids.has(file_id):
			_error(rpath, "fighter file '%s.json' is not listed in roster_manifest" % file_id)
	# starters ⊆ fighters.
	for starter: Variant in parsed.get("starters", []):
		if not ids.has(str(starter)):
			_error(rpath, "starters entry '%s' is not a roster fighter id" % str(starter))
	# roster ids ↔ cinematics.
	for ref: String in _cinematic_fighter_refs:
		if not ids.has(ref):
			_error(rpath, "cinematics reference fighter '%s' which is not in roster_manifest" % ref)


# ----------------------------------------------------------------- reports ---

func _validate_reports() -> void:
	for name: String in ["balance_report", "ai_benchmark_report", "sim_report"]:
		var path := "%s/%s.json" % [DATA_DIR, name]
		if not FileAccess.file_exists(path):
			_note("SKIP: %s absent (optional report)" % path)
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is not Dictionary:
			_error(path, "root must be an object")
			continue
		var bad: Array = []
		_all_numbers_finite(parsed, "<root>", bad)
		for b: String in bad:
			_error(path, b)
		# Any string field that names a fighter must resolve.
		for fid: String in _collect_fighter_refs(parsed, name):
			if not _fighter_ids.has(fid):
				_error(path, "references unknown fighter id '%s'" % fid)


func _collect_fighter_refs(node: Variant, where: String) -> Array[String]:
	var out: Array[String] = []
	if node is Dictionary:
		if node.has("id") and node.has("stats") and typeof(node["id"]) == TYPE_STRING:
			out.append(str(node["id"]))
		if node.has("fighterId") and typeof(node["fighterId"]) == TYPE_STRING:
			out.append(str(node["fighterId"]))
		for key: Variant in node:
			out.append_array(_collect_fighter_refs(node[key], where))
	elif node is Array:
		for item: Variant in node:
			out.append_array(_collect_fighter_refs(item, where))
	return out


# ------------------------------------------------------------------ output ---

func _error(path: String, message: String) -> void:
	if not _per_file.has(path):
		_per_file[path] = []
	_per_file[path].append(message)
	_fail_total += 1


func _note(message: String) -> void:
	print("[validate] %s" % message)


func _propose_fix(description: String) -> void:
	if _dry_run:
		_fixes.append(description)


func _print_report(elapsed_ms: int) -> void:
	print("")
	print("=== Stickverse data validation (%s) ===" % ("FIX-DRY-RUN" if _dry_run else "CHECK"))
	print("Files scanned: %d under %s" % [_files_scanned, DATA_DIR])
	var paths: Array = _per_file.keys()
	paths.sort()
	for path: String in paths:
		var errors: Array = _per_file[path]
		print("%s  %s" % ["FAIL" if errors.size() > 0 else "PASS", path])
		for e: Variant in errors:
			print("    - %s" % e)
	# Files that parsed clean but were never individually reported.
	for path: String in _list_json(DATA_DIR):
		if not _per_file.has(path):
			print("PASS  %s" % path)
	print("")
	print("Failures: %d" % _fail_total)
	if _dry_run:
		print("Proposed fixes (NOT applied — dry run never writes):")
		if _fixes.is_empty():
			print("  (none)")
		for f: String in _fixes:
			print("  - %s" % f)
	print("Completed in %d ms" % elapsed_ms)


# ------------------------------------------------------------------ helpers --

func _in_range(value: Variant, range_pair: Array) -> bool:
	return float(value) >= float(range_pair[0]) and float(value) <= float(range_pair[1])


## Godot's JSON parser returns every number as float, so an int-expected field
## is accepted when the float is integral. Ints also satisfy float fields.
func _type_ok(value: Variant, expected: int) -> bool:
	var got := typeof(value)
	if got == expected:
		return true
	if expected == TYPE_FLOAT and got == TYPE_INT:
		return true
	if expected == TYPE_INT and got == TYPE_FLOAT:
		return is_equal_approx(float(value), floorf(float(value)))
	return false


func _is_valid_hex(color: String) -> bool:
	if not color.begins_with("#"):
		return false
	var body := color.substr(1)
	if body.length() != 6 and body.length() != 8:
		return false
	return body.is_valid_hex_number()
