class_name PlayerProfile
extends RefCounted
## Persisted player progression document.
## Port of src/progression/ProfileTypes.ts plus the defensive normalization in
## src/progression/ProfileStore.ts (`normalizeProfile`). Keys are snake_case in
## memory and camelCase on disk so browser-saved profiles still import.
##
## The document deliberately contains no settings, input bindings or
## presentation preferences: it is shareable across devices.

const MasteryApi := preload("res://scripts/progression/mastery.gd")

const SCHEMA_VERSION := 1
const STARTING_CURRENCY := 500
## Mirrors Mastery.MASTERY_MIN / MASTERY_MAX (compile-time copies so the
## normalizer stays const-only; progression_test asserts the curve agrees).
const MASTERY_MIN := 1
const MASTERY_MAX := 100
const MAX_UPGRADE_RANK := 5
const DEFAULT_PLAYER_ID := "local-player"
const LIST_LIMIT := 64

## Mirrors ALL_FIGHTER_IDS in src/fighters/roster/Shared.ts (order is canonical).
const ALL_FIGHTER_IDS := [
	"goku", "vegeta", "broly", "gohan", "frieza",
	"luffy", "zoro", "sanji", "shanks", "law",
	"naruto", "sasuke", "madara", "kakashi", "obito",
	"jotaro", "dio", "giorno", "josuke", "diavolo",
	"ichigo", "aizen", "kenpachi", "byakuya", "yamamoto",
]
const STARTING_FIGHTERS := ["goku", "luffy", "naruto", "jotaro", "ichigo"]
## Canonical node order from ProfileTypes.UPGRADE_NODE_IDS.
const UPGRADE_NODE_IDS := [
	"energyEfficiency", "cooldown", "defense",
	"mobility", "comboCapacity", "specialPower",
]


class FighterProgress:
	var fighter_id: String = ""
	var xp: int = 0
	var mastery: int = 1
	var matches: int = 0
	var wins: int = 0
	var losses: int = 0
	var draws: int = 0
	var total_damage: int = 0
	var ultimates_landed: int = 0
	var parries: int = 0
	var best_combo: int = 0
	var forms_used: Array[String] = []
	var upgrade_ranks: Dictionary = {}
	## {progress: int, completed: bool, completed_at: int} — -1 means null.
	var challenge: Dictionary = {"progress": 0, "completed": false, "completed_at": -1}
	var last_played_at: int = -1


var schema_version: int = SCHEMA_VERSION
var player_id: String = DEFAULT_PLAYER_ID
var created_at: int = 0
var updated_at: int = 0
var currency: int = STARTING_CURRENCY
var total_xp: int = 0
var unlocked_fighters: Array[String] = []
var unlocked_forms: Dictionary = {}
var fighters: Dictionary = {}
var achievements: Dictionary = {}
var totals: Dictionary = {}
var flags: Dictionary = {"debug_unlock_all": false}


func _init() -> void:
	totals = create_profile_totals()


## Wall-clock milliseconds for persistence timestamps only. Never call this
## from simulation/AI/ability code: combat is driven by integer ticks.
static func now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


static func create_profile_totals() -> Dictionary:
	return {
		"matches": 0,
		"wins": 0,
		"losses": 0,
		"draws": 0,
		"damage_dealt": 0,
		"ultimates_landed": 0,
		"parries": 0,
		"best_combo": 0,
		"forms_used": 0,
		"playtime_ticks": 0,
		"xp_earned": 0,
		"currency_earned": 0,
		"currency_spent": 0,
	}


static func create_fighter_progress(fighter_id: String) -> FighterProgress:
	var fighter := FighterProgress.new()
	fighter.fighter_id = fighter_id
	fighter.upgrade_ranks = empty_upgrade_ranks()
	return fighter


static func empty_upgrade_ranks() -> Dictionary:
	var ranks := {}
	for node_id: String in UPGRADE_NODE_IDS:
		ranks[node_id] = 0
	return ranks


## Fresh local profile: 500 currency, the five starters unlocked, every one of
## the 25 fighter records allocated at mastery 1.
static func create_default(now: int = 0) -> PlayerProfile:
	var profile := PlayerProfile.new()
	profile.schema_version = SCHEMA_VERSION
	profile.player_id = DEFAULT_PLAYER_ID
	profile.created_at = now
	profile.updated_at = now
	profile.currency = STARTING_CURRENCY
	profile.total_xp = 0
	profile.unlocked_fighters = starting_roster()
	for id: String in ALL_FIGHTER_IDS:
		profile.fighters[id] = create_fighter_progress(id)
	profile.unlocked_forms = {}
	profile.achievements = {}
	profile.totals = create_profile_totals()
	profile.flags = {"debug_unlock_all": false}
	return profile


static func starting_roster() -> Array[String]:
	var roster: Array[String] = []
	for id: String in STARTING_FIGHTERS:
		roster.append(id)
	return roster


static func is_roster_fighter(fighter_id: String) -> bool:
	return ALL_FIGHTER_IDS.has(fighter_id)


## Ensures the record exists (legacy/partial saves) and returns the live one.
func get_fighter(fighter_id: String) -> FighterProgress:
	var existing: Variant = fighters.get(fighter_id)
	if existing is FighterProgress:
		return existing
	var created := create_fighter_progress(fighter_id)
	fighters[fighter_id] = created
	return created


func has_fighter(fighter_id: String) -> bool:
	return fighters.get(fighter_id) is FighterProgress


## Starters are always unlocked, independent of profile contents.
func get_unlocked_fighter_ids() -> Array[String]:
	var result: Array[String] = []
	if bool(flags.get("debug_unlock_all", false)):
		for id: String in ALL_FIGHTER_IDS:
			result.append(id)
		return result
	for id: String in STARTING_FIGHTERS:
		result.append(id)
	for raw: Variant in unlocked_fighters:
		var id := String(raw)
		if is_roster_fighter(id) and not result.has(id):
			result.append(id)
	return result


func to_dict() -> Dictionary:
	var fighter_docs := {}
	for id: String in ALL_FIGHTER_IDS:
		var fighter: Variant = fighters.get(id)
		if fighter is FighterProgress:
			fighter_docs[id] = _fighter_to_dict(fighter)
		else:
			fighter_docs[id] = _fighter_to_dict(create_fighter_progress(id))

	var forms_doc := {}
	for fighter_id: Variant in unlocked_forms.keys():
		forms_doc[String(fighter_id)] = _to_string_list(unlocked_forms[fighter_id])

	var achievement_docs := {}
	for achievement_id: Variant in achievements.keys():
		achievement_docs[String(achievement_id)] = _achievement_to_dict(achievements[achievement_id])

	return {
		"schemaVersion": schema_version,
		"playerId": player_id,
		"createdAt": created_at,
		"updatedAt": updated_at,
		"currency": currency,
		"totalXp": total_xp,
		"unlockedFighters": unlocked_fighters.duplicate(),
		"unlockedForms": forms_doc,
		"fighters": fighter_docs,
		"achievements": achievement_docs,
		"totals": totals.duplicate(true),
		"flags": flags.duplicate(true),
	}


## Defensive load: never throws, clamps negatives, recomputes mastery from XP,
## restores the starting roster and fills missing fighter/field records.
static func from_dict(raw: Variant, now: int = 0) -> PlayerProfile:
	var defaults := create_default(now)
	if not (raw is Dictionary):
		return defaults
	var source: Dictionary = raw

	var fighter_docs: Dictionary = {}
	if source.get("fighters") is Dictionary:
		fighter_docs = source["fighters"]

	var fighters_out := {}
	var summed_xp := 0
	var summed_matches := 0
	var summed_wins := 0
	var summed_losses := 0
	var summed_draws := 0
	var summed_damage := 0
	var summed_ultimates := 0
	var summed_parries := 0
	var summed_best_combo := 0
	var summed_forms := 0
	for id: String in ALL_FIGHTER_IDS:
		var fighter := _normalize_fighter(id, fighter_docs.get(id))
		fighters_out[id] = fighter
		summed_xp += fighter.xp
		summed_matches += fighter.matches
		summed_wins += fighter.wins
		summed_losses += fighter.losses
		summed_draws += fighter.draws
		summed_damage += fighter.total_damage
		summed_ultimates += fighter.ultimates_landed
		summed_parries += fighter.parries
		summed_best_combo = maxi(summed_best_combo, fighter.best_combo)
		summed_forms += fighter.forms_used.size()

	var unlocked_forms_out := {}
	if source.get("unlockedForms") is Dictionary:
		var forms_source: Dictionary = source["unlockedForms"]
		for fighter_id: Variant in forms_source.keys():
			var key := String(fighter_id)
			if is_roster_fighter(key):
				unlocked_forms_out[key] = _to_string_list(forms_source[fighter_id])

	var achievements_out := {}
	if source.get("achievements") is Dictionary:
		var achievements_source: Dictionary = source["achievements"]
		for achievement_id: Variant in achievements_source.keys():
			var key := String(achievement_id)
			if key.length() > 0:
				achievements_out[key] = _normalize_achievement(achievements_source[achievement_id])

	var unlocked_out := _to_fighter_id_list(source.get("unlockedFighters", source.get("unlocked_fighters", [])))
	for id: String in STARTING_FIGHTERS:
		if not unlocked_out.has(id):
			unlocked_out.append(id)

	var raw_totals: Dictionary = source.get("totals") if source.get("totals") is Dictionary else {}
	var totals_out := create_profile_totals()
	totals_out["matches"] = maxi(_read_int(raw_totals.get("matches"), 0), summed_matches)
	totals_out["wins"] = maxi(_read_int(raw_totals.get("wins"), 0), summed_wins)
	totals_out["losses"] = maxi(_read_int(raw_totals.get("losses"), 0), summed_losses)
	totals_out["draws"] = maxi(_read_int(raw_totals.get("draws"), 0), summed_draws)
	totals_out["damage_dealt"] = maxi(_read_int(raw_totals.get("damage_dealt"), 0), summed_damage)
	totals_out["ultimates_landed"] = maxi(_read_int(raw_totals.get("ultimates_landed"), 0), summed_ultimates)
	totals_out["parries"] = maxi(_read_int(raw_totals.get("parries"), 0), summed_parries)
	totals_out["best_combo"] = maxi(_read_int(raw_totals.get("best_combo"), 0), summed_best_combo)
	totals_out["forms_used"] = maxi(_read_int(raw_totals.get("forms_used"), 0), summed_forms)
	totals_out["playtime_ticks"] = _read_int(raw_totals.get("playtime_ticks"), 0)
	totals_out["xp_earned"] = maxi(_read_int(raw_totals.get("xp_earned"), 0), summed_xp)
	totals_out["currency_earned"] = _read_int(raw_totals.get("currency_earned"), 0)
	totals_out["currency_spent"] = _read_int(raw_totals.get("currency_spent"), 0)

	var flags_out := {"debug_unlock_all": false}
	if source.get("flags") is Dictionary:
		var flags_source: Dictionary = source["flags"]
		flags_out["debug_unlock_all"] = _read_bool(flags_source.get("debug_unlock_all"), false)

	var profile := PlayerProfile.new()
	profile.schema_version = SCHEMA_VERSION
	profile.player_id = _read_string(source.get("playerId"), defaults.player_id)
	profile.created_at = _read_timestamp(source.get("createdAt"), now)
	profile.updated_at = _read_timestamp(source.get("updatedAt"), now)
	profile.currency = _read_int(source.get("currency"), defaults.currency)
	profile.total_xp = maxi(_read_int(source.get("totalXp"), 0), summed_xp)
	profile.unlocked_fighters = unlocked_out
	profile.unlocked_forms = unlocked_forms_out
	profile.fighters = fighters_out
	profile.achievements = achievements_out
	profile.totals = totals_out
	profile.flags = flags_out
	return profile


func export_json(indent: String = "  ") -> String:
	return JSON.stringify(to_dict(), indent)


## Result envelope: {"ok": bool, "error": String, "profile": PlayerProfile}.
## Invalid JSON and newer schemas never throw; they return the default profile.
static func parse_json(text: String, now: int = 0) -> Dictionary:
	var json := JSON.new()
	var error := json.parse(text)
	if error != OK:
		return {
			"ok": false,
			"error": "Invalid profile JSON: %s (line %d)" % [json.get_error_message(), json.get_error_line()],
			"profile": create_default(now),
		}
	var document: Variant = json.data
	if document is Dictionary and document.get("profile") is Dictionary and not document.has("fighters"):
		document = document["profile"]
	if not (document is Dictionary):
		return {"ok": false, "error": "Profile document is not an object", "profile": create_default(now)}
	var migrated := migrate_dict(document)
	if not bool(migrated["ok"]):
		return {"ok": false, "error": String(migrated["error"]), "profile": create_default(now)}
	return {"ok": true, "error": "", "profile": from_dict(migrated["data"], now)}


static func import_json(text: String, now: int = 0) -> PlayerProfile:
	var parsed := parse_json(text, now)
	return parsed["profile"]


## Versioned document hook. Version 1 is the identity migration for
## pre-versioned (schemaVersion 0 / missing) saves. Future shape changes bump
## SCHEMA_VERSION and add their transform in the matching step.
## Result envelope: {"ok": bool, "error": String, "data": Dictionary}.
static func migrate_dict(raw: Dictionary) -> Dictionary:
	var version := _read_int(raw.get("schemaVersion", raw.get("schema_version", 0)), 0)
	if version > SCHEMA_VERSION:
		return {
			"ok": false,
			"error": "Profile schema %d is newer than this build supports (%d)." % [version, SCHEMA_VERSION],
			"data": raw.duplicate(true),
		}
	var current := raw.duplicate(true)
	while version < SCHEMA_VERSION:
		version += 1
		current["schemaVersion"] = version
	return {"ok": true, "error": "", "data": current}


static func _normalize_fighter(fighter_id: String, value: Variant) -> FighterProgress:
	var fighter := create_fighter_progress(fighter_id)
	if not (value is Dictionary):
		return fighter
	var source: Dictionary = value

	var mastery_hint := _read_int(source.get("mastery"), MASTERY_MIN, MASTERY_MIN, MASTERY_MAX)
	var xp := mini(
		MasteryApi.TOTAL_XP_TO_MASTERY_MAX,
		maxi(_read_int(source.get("xp"), 0), MasteryApi.total_xp_for_mastery(mastery_hint))
	)

	var ranks := empty_upgrade_ranks()
	if source.get("upgradeRanks") is Dictionary:
		var raw_ranks: Dictionary = source["upgradeRanks"]
		for node_id: Variant in raw_ranks.keys():
			var key := String(node_id)
			if key.length() == 0:
				continue
			ranks[key] = _read_int(raw_ranks[node_id], 0, 0, MAX_UPGRADE_RANK)

	var challenge_out := {"progress": 0, "completed": false, "completed_at": -1}
	if source.get("challenge") is Dictionary:
		var raw_challenge: Dictionary = source["challenge"]
		var completed := _read_bool(raw_challenge.get("completed"), false)
		challenge_out = {
			"progress": _read_int(raw_challenge.get("progress"), 0),
			"completed": completed,
			"completed_at": _read_nullable_timestamp(raw_challenge.get("completedAt")) if completed else -1,
		}

	fighter.xp = xp
	fighter.mastery = MasteryApi.mastery_from_total_xp(xp)
	fighter.matches = _read_int(source.get("matches"), 0)
	fighter.wins = _read_int(source.get("wins"), 0)
	fighter.losses = _read_int(source.get("losses"), 0)
	fighter.draws = _read_int(source.get("draws"), 0)
	fighter.total_damage = _read_int(source.get("totalDamage"), 0)
	fighter.ultimates_landed = _read_int(source.get("ultimatesLanded"), 0)
	fighter.parries = _read_int(source.get("parries"), 0)
	fighter.best_combo = _read_int(source.get("bestCombo"), 0)
	fighter.forms_used = _to_string_list(source.get("formsUsed"))
	fighter.upgrade_ranks = ranks
	fighter.challenge = challenge_out
	fighter.last_played_at = _read_nullable_timestamp(source.get("lastPlayedAt"))
	return fighter


static func _normalize_achievement(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return {"progress": 0, "unlocked": false, "unlocked_at": -1}
	var source: Dictionary = value
	var unlocked := _read_bool(source.get("unlocked"), false)
	return {
		"progress": _read_int(source.get("progress"), 0),
		"unlocked": unlocked,
		"unlocked_at": _read_nullable_timestamp(source.get("unlockedAt")) if unlocked else -1,
	}


static func _fighter_to_dict(fighter: FighterProgress) -> Dictionary:
	var completed := bool(fighter.challenge.get("completed", false))
	return {
		"fighterId": fighter.fighter_id,
		"xp": fighter.xp,
		"mastery": fighter.mastery,
		"matches": fighter.matches,
		"wins": fighter.wins,
		"losses": fighter.losses,
		"draws": fighter.draws,
		"totalDamage": fighter.total_damage,
		"ultimatesLanded": fighter.ultimates_landed,
		"parries": fighter.parries,
		"bestCombo": fighter.best_combo,
		"formsUsed": fighter.forms_used.duplicate(),
		"upgradeRanks": fighter.upgrade_ranks.duplicate(true),
		"challenge": {
			"progress": int(fighter.challenge.get("progress", 0)),
			"completed": completed,
			"completedAt": null if not completed else int(fighter.challenge.get("completed_at", -1)),
		},
		"lastPlayedAt": null if fighter.last_played_at < 0 else fighter.last_played_at,
	}


static func _achievement_to_dict(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return {"progress": 0, "unlocked": false, "unlockedAt": null}
	var source: Dictionary = value
	var unlocked := bool(source.get("unlocked", false))
	return {
		"progress": int(source.get("progress", 0)),
		"unlocked": unlocked,
		"unlockedAt": int(source.get("unlocked_at", -1)) if unlocked else null,
	}


static func _read_int(value: Variant, fallback: int, min_value: int = 0, max_value: int = 9007199254740991) -> int:
	if typeof(value) == TYPE_INT:
		return mini(max_value, maxi(min_value, value))
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number):
			return mini(max_value, maxi(min_value, floori(number)))
	return fallback


static func _read_bool(value: Variant, fallback: bool) -> bool:
	if typeof(value) == TYPE_BOOL:
		return bool(value)
	return fallback


static func _read_string(value: Variant, fallback: String) -> String:
	if typeof(value) == TYPE_STRING and String(value).length() > 0:
		return String(value)
	return fallback


static func _read_timestamp(value: Variant, fallback: int) -> int:
	var stamp := _read_int(value, fallback, 0)
	return stamp


static func _read_nullable_timestamp(value: Variant) -> int:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return -1
	var number := floori(float(value))
	return number if is_finite(float(number)) and number >= 0 else -1


static func _to_string_list(value: Variant, limit: int = LIST_LIMIT) -> Array[String]:
	var result: Array[String] = []
	if not (value is Array):
		return result
	for item: Variant in value:
		if typeof(item) != TYPE_STRING:
			continue
		var text := String(item).strip_edges()
		if text.length() == 0 or result.has(text):
			continue
		result.append(text)
		if result.size() >= limit:
			break
	return result


static func _to_fighter_id_list(value: Variant) -> Array[String]:
	var result: Array[String] = []
	if not (value is Array):
		return result
	for item: Variant in value:
		if typeof(item) != TYPE_STRING:
			continue
		var fighter_id := String(item)
		if not is_roster_fighter(fighter_id) or result.has(fighter_id):
			continue
		result.append(fighter_id)
	return result
