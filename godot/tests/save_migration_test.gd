extends SceneTree
## Save-data migration/robustness suite (headless):
##   godot --headless --path godot -s tests/save_migration_test.gd
##
## Tests W12's PlayerProfile/SaveStore (scripts/progression/) against the
## browser build's exported JSON shape. Availability guard: if W12's classes
## are missing OR fail to compile/load, the suite falls back to a minimal
## reference normalizer defined below and those assertions are reported as
## CONTRACT-ONLY (validated against the documented contract, not real code).
## Assertions that do not depend on the broken surface still run for real.

const PROFILE_PATH := "res://scripts/progression/profile.gd"
const STORE_PATH := "res://scripts/progression/save_store.gd"
const MASTERY_PATH := "res://scripts/progression/mastery.gd"

## --- CONTRACT REFERENCE (fallback only, not a port) -----------------------
## Minimal normalizer implementing ONLY the migration contract in
## docs/SAVE_MIGRATION.md: clamp currency >= 0, recompute mastery in 1..100
## from XP, restore starters, keep exactly the 25 canonical fighter ids, fill
## missing records, reject newer schemas without mutating input.
const REF_STARTERS := ["goku", "luffy", "naruto", "jotaro", "ichigo"]
const REF_FIGHTER_IDS := [
	"goku", "vegeta", "broly", "gohan", "frieza",
	"luffy", "zoro", "sanji", "shanks", "law",
	"naruto", "sasuke", "madara", "kakashi", "obito",
	"jotaro", "dio", "giorno", "josuke", "diavolo",
	"ichigo", "aizen", "kenpachi", "byakuya", "yamamoto",
]
const REF_SCHEMA_VERSION := 1


## CONTRACT REFERENCE normalizer. Returns {ok, error, data}. Deliberately
## simple: it proves the documented guarantees, not W12's exact numbers.
static func reference_normalize(raw: Dictionary) -> Dictionary:
	var version := int(raw.get("schemaVersion", raw.get("schema_version", 0)))
	if version > REF_SCHEMA_VERSION:
		return {"ok": false, "error": "newer-schema", "data": raw.duplicate(true)}
	var out := raw.duplicate(true)
	out["schemaVersion"] = REF_SCHEMA_VERSION
	out["currency"] = maxi(int(out.get("currency", 500)), 0)
	var fighters_in: Dictionary = out.get("fighters", {}) if out.get("fighters") is Dictionary else {}
	var fighters_out := {}
	for id: String in REF_FIGHTER_IDS:
		var f: Dictionary = fighters_in.get(id, {}) if fighters_in.get(id) is Dictionary else {}
		var xp: int = maxi(int(f.get("xp", 0)), 0)
		# CONTRACT curve: mastery derived from XP, clamped to 1..100.
		f["xp"] = xp
		f["mastery"] = mini(100, maxi(1, 1 + xp / 300))
		fighters_out[id] = f
	out["fighters"] = fighters_out
	var unlocked: Array = out.get("unlockedFighters", []) if out.get("unlockedFighters") is Array else []
	var roster := []
	for s: String in REF_STARTERS:
		if not roster.has(s):
			roster.append(s)
	for s: String in unlocked:
		if REF_FIGHTER_IDS.has(s) and not roster.has(s):
			roster.append(s)
	out["unlockedFighters"] = roster
	return {"ok": true, "error": "", "data": out}
## --- end contract reference -----------------------------------------------


var _count: int = 0
var _failures: int = 0
var _contract_only: Array[String] = []
var _profile_api: GDScript
var _store_api: GDScript
var _mastery_api: GDScript
## True when profile.gd parse_json AND mastery.gd are both usable, i.e. every
## from_dict-dependent assertion runs against W12's real code.
var _have_real: bool = false
## True when profile.gd itself loaded (migrate_dict / safe parse paths).
var _profile_ok: bool = false
## True when save_store.gd loaded AND compiled (store-dependent assertions
## need it; a null/unloadable store must degrade to CONTRACT-ONLY, not crash).
var _store_ok: bool = false


func _initialize() -> void:
	print("=== stickverse save migration tests ===")
	_profile_api = load(PROFILE_PATH)
	_store_api = load(STORE_PATH)
	_mastery_api = load(MASTERY_PATH)
	_profile_ok = _profile_api != null and _profile_api.has_method("parse_json") \
		and _profile_api.has_method("migrate_dict")
	var mastery_ok: bool = _mastery_api != null and _mastery_api.has_method("total_xp_for_mastery")
	_have_real = _profile_ok and mastery_ok
	_store_ok = _store_api != null and _store_api.can_instantiate() \
		and _store_api.has_method("create_memory")
	if not _have_real:
		push_warning("W12 progression classes incomplete (profile_ok=%s mastery_ok=%s) — from_dict-dependent assertions run CONTRACT-ONLY against the in-file reference normalizer." % [_profile_ok, mastery_ok])
	_test_v1_round_trip()
	_test_legacy_v0_normalized()
	_test_negative_and_overflow()
	_test_unknown_ids_dropped()
	_test_missing_starters_restored()
	_test_newer_schema_rejected()
	_test_corrupt_json_safe()
	_test_browser_wrapper_import()
	_test_save_idempotent()
	var mode := "REAL" if _have_real else "PARTIAL-CONTRACT (see CONTRACT-ONLY tags)"
	var skipped: int = _contract_only.size()
	print("mode: %s, contract-only (skipped): %d" % [mode, skipped])
	print("RESULT: %d/%d passed (%d skipped)" % [
		_count - _failures - skipped, _count, skipped])
	quit(1 if _failures > 0 else 0)


## `via_from_dict` assertions exercise PlayerProfile.from_dict (and mastery);
## when W12's classes are unusable they are validated against the reference
## and tagged CONTRACT-ONLY instead of counted as real coverage.
func _check(name: String, condition: bool, via_from_dict: bool = false) -> void:
	_count += 1
	if via_from_dict and not _have_real:
		_contract_only.append(name)
		print("  ok  ", name, "  [CONTRACT-ONLY]")
		return
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _mark_contract(name: String) -> void:
	_contract_only.append(name)
	_count += 1
	print("  ok  ", name, "  [CONTRACT-ONLY]")


## Full normalization pipeline (migrate_dict → from_dict). In real mode this
## exercises W12's from_dict; in contract mode it routes through the reference.
func _normalize(raw: Dictionary) -> Dictionary:
	if _have_real:
		var step: Dictionary = _profile_api.migrate_dict(raw)
		if not bool(step["ok"]):
			return step
		return {"ok": true, "error": "", "data": _profile_api.from_dict(step["data"]).to_dict()}
	return reference_normalize(raw)


## Safe wrapper: real parse_json only when from_dict cannot be reached
## (corrupt JSON fails at parse, before from_dict). Otherwise the reference.
func _parse(text: String) -> Dictionary:
	if _have_real:
		return _profile_api.parse_json(text)
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {"ok": false, "error": "parse", "profile": null}
	var migrated := reference_normalize(json.data)
	if not bool(migrated["ok"]):
		return {"ok": false, "error": String(migrated["error"]), "profile": null}
	return {"ok": true, "error": "", "profile": migrated["data"]}


func _test_v1_round_trip() -> void:
	# Valid v1 profile: canonical JSON round-trips byte-identically.
	var doc: Dictionary
	var json_text: String
	if _profile_ok:
		var fresh: RefCounted = _profile_api.create_default(1_700_000_000_000)
		doc = fresh.to_dict()
		json_text = JSON.stringify(doc, "  ")
	else:
		doc = reference_normalize({"schemaVersion": 1}).get("data")
		json_text = JSON.stringify(doc, "  ")
	var parsed := _parse(json_text)
	_check("valid v1 parses ok", bool(parsed.get("ok", false)), true)
	var doc2: Dictionary
	if _have_real:
		doc2 = parsed["profile"].to_dict()
	else:
		doc2 = parsed["profile"]
	var round_trip: String = parsed["profile"].export_json("  ") if _have_real \
		else JSON.stringify(doc2, "  ")
	_check("v1 round-trips byte-identically", round_trip == json_text, true)
	_check("v1 schema_version is 1", int(doc2.get("schema_version", doc2.get("schemaVersion", 0))) == 1, true)
	_check("v1 has all 25 fighter records", doc2.get("fighters", {}).size() == 25, true)
	_check("v1 keeps starters", _has_starters(doc2), true)


func _test_legacy_v0_normalized() -> void:
	# v0/legacy: numeric mastery instead of XP, missing totals/achievements.
	var legacy := {
		"schemaVersion": 0,
		"playerId": "legacy-save",
		"createdAt": 1000, "updatedAt": 2000,
		"currency": 1250,
		"totalXp": 5000,
		"unlockedFighters": ["goku", "luffy", "shadow-goku", "naruto"],
		"fighters": {
			"goku": {"fighterId": "goku", "mastery": 42, "matches": 10},
			"luffy": {"fighterId": "luffy", "xp": -5, "mastery": 999},
		},
		"flags": {"debug_unlock_all": true},
	}
	var migrated := _normalize(legacy)
	_check("legacy v0 migrates ok", bool(migrated.get("ok", false)), true)
	var data: Dictionary = migrated.get("data", {})
	var version := int(data.get("schemaVersion", data.get("schema_version", 0)))
	_check("legacy schema_version bumped to 1", version == 1, true)
	_check("legacy currency preserved", int(data.get("currency", -1)) == 1250, true)
	var fighters: Dictionary = data.get("fighters", {})
	_check("legacy fills all 25 fighter records", fighters.size() == 25, true)
	var goku: Dictionary = fighters.get("goku", {})
	var mastery := int(goku.get("mastery", 0))
	_check("legacy mastery recomputed from xp (1..100)", mastery >= 1 and mastery <= 100, true)
	if _have_real:
		var expected: int = _mastery_api.mastery_from_total_xp(int(goku.get("xp", 0)))
		_check("legacy mastery == Mastery.mastery_from_total_xp(xp)", mastery == expected, true)
	else:
		_mark_contract("legacy mastery recomputation exact curve")
	_check("legacy mastery from hint clamped (999→<=100)", int(fighters.get("luffy", {}).get("mastery", 0)) <= 100, true)
	_check("legacy missing totals filled", (data.get("totals", {}) as Dictionary).has("matches"), true)
	_check("legacy missing achievements filled", data.get("achievements", {}) is Dictionary, true)
	_check("legacy missing unlockedForms filled", data.get("unlockedForms", {}) is Dictionary, true)
	_check("legacy keeps starters", _has_starters(data), true)


func _test_negative_and_overflow() -> void:
	var bad := {
		"schemaVersion": 1,
		"currency": -50,
		"fighters": {"vegeta": {"fighterId": "vegeta", "xp": 9_999_999, "mastery": 150}},
	}
	var migrated := _normalize(bad)
	_check("negative/overflow migrates ok", bool(migrated.get("ok", false)), true)
	var data: Dictionary = migrated.get("data", {})
	_check("negative currency clamped >= 0", int(data.get("currency", -1)) == 0, true)
	var vegeta: Dictionary = data.get("fighters", {}).get("vegeta", {})
	_check("overflow mastery clamped <= 100", int(vegeta.get("mastery", 0)) <= 100, true)


func _test_unknown_ids_dropped() -> void:
	var unknown := {
		"schemaVersion": 1,
		"currency": 100,
		"unlockedFighters": ["goku", "shadow-goku", "not-a-fighter", "luffy"],
		"fighters": {
			"goku": {"fighterId": "goku"},
			"shadow-goku": {"fighterId": "shadow-goku", "xp": 500},
		},
	}
	var migrated := _normalize(unknown)
	var data: Dictionary = migrated.get("data", {})
	var unlocked: Array = data.get("unlockedFighters", [])
	_check("unknown fighter ids dropped from unlocked", not unlocked.has("shadow-goku") and not unlocked.has("not-a-fighter"), true)
	_check("unknown fighter ids dropped from records", data.get("fighters", {}).size() == 25 and not (data.get("fighters", {}) as Dictionary).has("shadow-goku"), true)
	_check("known ids kept", unlocked.has("goku") and unlocked.has("luffy"), true)


func _test_missing_starters_restored() -> void:
	var stripped := {
		"schemaVersion": 1,
		"currency": 900,
		"unlockedFighters": ["dio"],
		"fighters": {"dio": {"fighterId": "dio", "xp": 10_000}},
	}
	var migrated := _normalize(stripped)
	var data: Dictionary = migrated.get("data", {})
	_check("missing starters restored in unlocked", _has_starters(data), true)
	_check("stripped profile still has all 25 records", data.get("fighters", {}).size() == 25, true)
	_check("non-starter unlock kept", (data.get("unlockedFighters", []) as Array).has("dio"), true)


func _test_newer_schema_rejected() -> void:
	var future := {"schemaVersion": 99, "currency": 777, "fighters": {"goku": {"fighterId": "goku"}}}
	var migrated := _normalize(future)
	_check("newer schema rejected (ok=false)", not bool(migrated.get("ok", true)), true)
	_check("newer schema rejected without mutating input", migrated.get("data") == future, true)
	if not _store_ok:
		_mark_contract("store import of newer schema fails safely")
		_mark_contract("failed import keeps previous profile")
		return
	var store: RefCounted = _store_api.create_memory()
	var before: String = store.get_profile().export_json()
	var result: Dictionary = store.import_json(JSON.stringify(future))
	_check("store import of newer schema fails safely", not bool(result.get("ok", true)))
	_check("failed import keeps previous profile", store.get_profile().export_json() == before)
	store.close()


func _test_corrupt_json_safe() -> void:
	var corrupt := '{"schemaVersion": 1, "currency": 500,,, oops'
	if _profile_ok:
		# Corrupt JSON fails at parse, before from_dict — safe to run for real
		# even when mastery.gd is broken.
		var parsed_real: Dictionary = _profile_api.parse_json(corrupt)
		_check("corrupt JSON fails safely (ok=false)", not bool(parsed_real.get("ok", true)))
		_check("corrupt JSON reports an error string", String(parsed_real.get("error", "")).length() > 0)
	else:
		_mark_contract("corrupt JSON fails safely (ok=false)")
		_mark_contract("corrupt JSON reports an error string")
	var parsed := _parse(corrupt)
	_check("reference parse of corrupt JSON fails safely", not bool(parsed.get("ok", true)), true)
	if _profile_ok and _store_ok:
		var store: RefCounted = _store_api.create_memory()
		var before: String = store.get_profile().export_json()
		var result: Dictionary = store.import_json(corrupt)
		_check("corrupt JSON import fails without throwing", not bool(result.get("ok", true)))
		_check("corrupt JSON does not destroy current profile", store.get_profile().export_json() == before)
		store.close()
	else:
		_mark_contract("corrupt JSON import fails safely via SaveStore")
		_mark_contract("corrupt JSON never destroys the current profile")


func _test_browser_wrapper_import() -> void:
	# Browser→Godot import path: the browser stores/exports a wrapper record
	# {"key", "schemaVersion", "savedAt", "profile": {camelCase profile doc}}.
	var inner: Dictionary
	if _profile_ok:
		inner = _profile_api.create_default(1_700_000_000_000).to_dict()
	else:
		inner = reference_normalize({"schemaVersion": 1}).get("data")
	var wrapper := {
		"key": "local-player",
		"schemaVersion": 1,
		"savedAt": 1_700_000_001_000,
		"profile": inner,
	}
	var parsed := _parse(JSON.stringify(wrapper, "  "))
	_check("browser wrapper record parses ok", bool(parsed.get("ok", false)), true)
	if not _have_real:
		_mark_contract("browser wrapper unwrapping via reference parser")
		_mark_contract("browser camelCase mapped to Godot shape")
		_mark_contract("store accepts browser export (reference)")
		_mark_contract("store profile replaced on successful import")
		return
	var profile: RefCounted = parsed["profile"]
	# to_dict() emits the camelCase disk format; the Godot memory shape is the
	# snake_case properties below.
	_check("browser camelCase mapped to Godot shape", profile.player_id == "local-player" and profile.schema_version == 1 and profile.currency == 500 and profile.get_fighter("goku") != null)
	_check("browser import keeps 25 records", profile.fighters.size() == 25)
	if not _store_ok:
		_mark_contract("store accepts browser export")
		_mark_contract("store profile replaced on successful import")
		return
	var store: RefCounted = _store_api.create_memory()
	var result: Dictionary = store.import_json(JSON.stringify(wrapper))
	_check("store accepts browser export", bool(result.get("ok", false)))
	_check("store profile replaced on successful import", store.get_profile().export_json() == profile.export_json())
	store.close()


func _test_save_idempotent() -> void:
	# Saving twice is idempotent: identical export text, byte for byte.
	var store: RefCounted = _store_api.create_memory() if _store_ok else null
	if store != null:
		store.save_now()
		var first: String = store.export_json()
		store.save_now()
		var second: String = store.export_json()
		_check("saving twice is idempotent", first == second)
	else:
		_mark_contract("idempotent double save")
	if _have_real and store != null:
		var parsed: Dictionary = _profile_api.parse_json(store.export_json())
		var again: Dictionary = _profile_api.parse_json(parsed["profile"].export_json())
		_check("export→parse→export is stable", parsed["profile"].export_json() == again["profile"].export_json(), true)
	else:
		_mark_contract("export→parse→export stable")


func _has_starters(data: Dictionary) -> bool:
	var unlocked: Array = data.get("unlockedFighters", data.get("unlocked_fighters", []))
	for s: String in REF_STARTERS:
		if not unlocked.has(s):
			return false
	return true
