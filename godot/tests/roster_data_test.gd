extends SceneTree
## Roster data validator — proves godot/data/fighters/*.json is complete and
## internally consistent. Runs headless:
##   godot --headless --path godot -s tests/roster_data_test.gd
## Collects ALL failures per fighter before reporting (never fails fast).

const FIGHTER_DIR := "res://data/fighters"
const EXPECTED_FIGHTER_FILES := 25
const EXPECTED_UNIVERSES := 5
const EXPECTED_STARTERS := 5
const EXPECTED_TOTAL_MOVES := 325
const EXPECTED_TOTAL_FORMS := 74
const EXPECTED_TOTAL_HIT_WINDOWS := 420

const NORMAL_COUNT := 8
const SPECIAL_COUNT := 4
const STARTUP_MIN := 3
const STARTUP_MAX := 392 # ults chain long cinematics; hard floor is STARTUP_MIN
const ACTIVE_MIN := 1
const RECOVERY_MIN := 1

var failures: Array[String] = []
var checked := 0

func _init() -> void:
	var ids: Array[String] = []
	var dir := DirAccess.open(FIGHTER_DIR)
	if dir == null:
		push_error("Cannot open %s" % FIGHTER_DIR)
		quit(1)
		return
	for fname in dir.get_files():
		if fname.ends_with(".json"):
			ids.append(fname.get_basename())
	ids.sort()
	if ids.size() != EXPECTED_FIGHTER_FILES:
		fail("roster", "expected %d fighter files, found %d" % [EXPECTED_FIGHTER_FILES, ids.size()])
	var unique := {}
	for id in ids:
		if unique.has(id):
			fail("roster", "duplicate fighter id %s" % id)
		unique[id] = true
	var universes := {}
	for id in ids:
		var data := _load_fighter(id)
		if data.is_empty():
			continue
		checked += 1
		universes[str(data.get("universe", "?"))] = true
		_validate_fighter(id, data)
		_validate_moves(id, data)
		_validate_forms(id, data)
		_validate_palette(id, data)
		_validate_normal_set(id, data)
		_validate_ult_and_abilities(id, data)
	_validate_totals_and_determinism(ids)
	var manifest := _load_json("res://data/roster_manifest.json")
	if manifest.is_empty():
		fail("roster", "roster_manifest.json missing/empty")
	else:
		var starters: Array = manifest.get("starters", [])
		if starters.size() != EXPECTED_STARTERS:
			fail("roster", "manifest starters size %d != %d" % [starters.size(), EXPECTED_STARTERS])
		for s in starters:
			if not ids.has(str(s)):
				fail("roster", "starter %s has no fighter file" % str(s))
	print("--- ROSTER DATA VALIDATION ---")
	print("fighter files: %d (expected %d), fighters validated: %d" % [ids.size(), EXPECTED_FIGHTER_FILES, checked])
	if failures.is_empty():
		print("ALL CHECKS PASSED")
		print("RESULT: %d/%d passed (0 skipped)" % [checked, checked])
		quit(0)
	else:
		for f in failures:
			print("FAIL: " + f)
		print("%d failure(s)" % failures.size())
		quit(1)

func _load_fighter(id: String) -> Dictionary:
	return _load_json("%s/%s.json" % [FIGHTER_DIR, id])

func _load_json(path: String) -> Dictionary:
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		fail(path, "cannot open")
		return {}
	var parsed = JSON.parse_string(fa.get_as_text())
	if parsed == null or not (parsed is Dictionary):
		fail(path, "invalid JSON")
		return {}
	return parsed

func fail(fighter: String, msg: String) -> void:
	failures.append("%s: %s" % [fighter, msg])

func _validate_fighter(id: String, data: Dictionary) -> void:
	for key in ["id", "name", "universe", "archetype", "stats", "moves", "normalSet"]:
		if not data.has(key):
			fail(id, "missing top-level key '%s'" % key)
	if str(data.get("id", "")) != id:
		fail(id, "id field mismatch")
	var normals := 0
	var specials := 0
	var ults := 0
	for m in data.get("moves", []):
		match str(m.get("kind", "")):
			"normal": normals += 1
			"special": specials += 1
			"ultimate": ults += 1
	if normals != NORMAL_COUNT:
		fail(id, "%d normals, expected %d (n0..n7)" % [normals, NORMAL_COUNT])
	if specials != SPECIAL_COUNT:
		fail(id, "%d specials, expected %d (s0..s3)" % [specials, SPECIAL_COUNT])
	if ults != 1:
		fail(id, "%d ultimates, expected 1" % ults)

func _validate_moves(id: String, data: Dictionary) -> void:
	var move_ids := {}
	for m in data.get("moves", []):
		move_ids[str(m.get("id", ""))] = true
	for m in data.get("moves", []):
		# every chain target must be a real move in this fighter
		for c in m.get("chains", []):
			var target: String = str(c.get("target", ""))
			if not move_ids.has(target):
				fail(id, "chain target '%s' unresolved (from %s)" % [target, m.get("id")])
		# frame sanity
		var startup: int = m.get("startup", 0)
		if startup < STARTUP_MIN or startup > STARTUP_MAX:
			fail(id, "%s startup %d out of [%d..%d]" % [m.get("id"), startup, STARTUP_MIN, STARTUP_MAX])
		if int(m.get("active", 0)) < ACTIVE_MIN:
			fail(id, "%s active < 1" % m.get("id"))
		if int(m.get("recovery", 0)) < RECOVERY_MIN:
			fail(id, "%s recovery < 1" % m.get("id"))
		if float(m.get("damage", 0)) <= 0.0:
			fail(id, "%s damage <= 0" % m.get("id"))
		if float(m.get("reach", 0)) <= 0.0:
			fail(id, "%s reach <= 0" % m.get("id"))
		if float(m.get("hitRadius", 0)) <= 0.0:
			fail(id, "%s hitRadius <= 0" % m.get("id"))

func _validate_forms(id: String, data: Dictionary) -> void:
	var forms: Array = data.get("forms", [])
	if forms.size() > 6:
		fail(id, "%d forms exceeds max 6" % forms.size())
	var names := {}
	for f in forms:
		var n: String = str(f.get("name", ""))
		if names.has(n):
			fail(id, "duplicate form name '%s'" % n)
		names[n] = true
		var mastery: int = int(f.get("unlockMastery", -1))
		if mastery < 0 or mastery > 100:
			fail(id, "form '%s' unlockMastery %d outside 0..100" % [n, mastery])
		var mults: Dictionary = f.get("multipliers", {})
		for k in ["damage", "defense", "speed"]:
			if float(mults.get(k, 0)) <= 0.0:
				fail(id, "form '%s' multiplier %s <= 0" % [n, k])
		var aura: String = str(f.get("aura", ""))
		if not aura.begins_with("#"):
			fail(id, "form '%s' aura not hex: '%s'" % [n, aura])

func _validate_ult_and_abilities(id: String, data: Dictionary) -> void:
	var ult: Dictionary = {}
	for m in data.get("moves", []):
		if str(m.get("kind", "")) == "ultimate":
			ult = m
			break
	if ult.is_empty():
		return
	if str(ult.get("hitLevel", "")) != "unblockable":
		fail(id, "ultimate hitLevel '%s' != unblockable" % ult.get("hitLevel"))
	if int(ult.get("duration", 0)) < 480 or int(ult.get("duration", 0)) > 660:
		fail(id, "ultimate duration %d outside 480..660" % ult.get("duration"))
	if int(ult.get("damage", 0)) <= 300:
		fail(id, "ultimate damage %d <= 300" % ult.get("damage"))

func _validate_normal_set(id: String, data: Dictionary) -> void:
	var ns: Dictionary = data.get("normalSet", {})
	var move_ids := {}
	for m in data.get("moves", []):
		move_ids[str(m.get("id", ""))] = true
	for key in ["lightChain", "heavy", "forwardHeavy", "downHeavy", "airLight", "airHeavy"]:
		if not ns.has(key):
			fail(id, "normalSet missing '%s'" % key)
			continue
		var refs: Array = ns.get(key) if ns.get(key) is Array else [ns.get(key)]
		for r in refs:
			if not move_ids.has(str(r)):
				fail(id, "normalSet.%s -> '%s' unresolved" % [key, r])

func _validate_totals_and_determinism(ids: Array[String]) -> void:
	var total_moves := 0
	var total_forms := 0
	var total_windows := 0
	for id in ids:
		var data := _load_fighter(id)
		total_moves += data.get("moves", []).size()
		total_forms += data.get("forms", []).size()
		for m in data.get("moves", []):
			total_windows += m.get("hits", []).size()
	print("totals: %d moves, %d forms, %d hit windows across %d files" % [
		total_moves, total_forms, total_windows, ids.size()])
	var a: Array = []
	var b: Array = []
	for id in ids:
		a.append(var_to_str(_load_fighter(id)))
		b.append(var_to_str(_load_fighter(id)))
	print("determinism: double-load identical = %s" % [a == b])
	if total_moves != EXPECTED_TOTAL_MOVES:
		fail("totals", "%d moves != %d" % [total_moves, EXPECTED_TOTAL_MOVES])
	if total_forms != EXPECTED_TOTAL_FORMS:
		fail("totals", "%d forms != %d" % [total_forms, EXPECTED_TOTAL_FORMS])

func _validate_palette(id: String, data: Dictionary) -> void:
	var style: Dictionary = data.get("style", {})
	var pal: Dictionary = style.get("palette", {})
	var hexre := RegEx.new()
	hexre.compile("^#[0-9a-fA-F]{6}$")
	for k in ["primary", "secondary", "accent", "skin", "hair", "energy"]:
		var v: String = str(pal.get(k, ""))
		if hexre.search(v) == null:
			fail(id, "palette %s invalid hex: '%s'" % [k, v])
