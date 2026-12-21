class_name ProgressionModel
extends RefCounted
## Read-only view-model between the progression data layer (scripts/progression,
## owned by W12) and menus/results UI (scripts/ui, owned by W10). This file is
## owned by W49 and is the ONLY progression surface W10 should import.
##
## Duck-typed contract: W12 modules are resolved by path at runtime and verified
## with `has_method` probes before use, so renamed/absent classes degrade to
## empty views and `{ok: false, reason: "progression module unavailable"}`
## instead of crashing. Profiles are accepted as PlayerProfile objects OR plain
## Dictionaries (e.g. `to_dict()` output) via the `_field_value` accessors.

const MODULE_PATHS := {
	"rewards": "res://scripts/progression/rewards.gd",
	"mastery": "res://scripts/progression/mastery.gd",
	"upgrades": "res://scripts/progression/upgrades.gd",
	"profile": "res://scripts/progression/profile.gd",
}

## One static function per module that must exist for the module to be usable.
const MODULE_PROBES := {
	"rewards": "get_form_states",
	"mastery": "get_mastery_progress",
	"upgrades": "can_purchase",
	"profile": "create_default",
}

const UNAVAILABLE_REASON := "progression module unavailable"
## Emitted roster manifest (tools/export_roster_godot.mjs); `fighters[].id` is
## the canonical id order for every roster-wide view.
const ROSTER_MANIFEST_PATH := "res://data/roster_manifest.json"

var _store: Variant = null
var _profile: Variant = null
var _modules: Dictionary = {}
var _warned: Dictionary = {}
var _roster_ids: Array = []


## Accepts a SaveStore-like object (has get_profile()), a profile object, a
## {"profile": ...} wrapper Dictionary, or a plain profile Dictionary.
func attach_store(store: Variant) -> void:
	_store = store
	_profile = null
	if store != null and _resolve_profile() == null:
		_warn_once("store-shape",
				"ProgressionModel: store has no recognizable profile shape; views will fall back to defaults.")


## Explicit profile override (PlayerProfile object or plain Dictionary).
func attach_profile(profile: Variant) -> void:
	_profile = profile


## Optional injection point for tests/duck-typing: {"rewards": Script, ...}.
## Keys not present keep the default path-based resolution.
func attach_modules(modules: Dictionary) -> void:
	for key: String in MODULE_PATHS.keys():
		if modules.has(key):
			_modules[key] = modules[key]


# ---------------------------------------------------------------- shapes ----

## Canonical 25-fighter id order, read from data/roster_manifest.json (cached).
## Falls back to PlayerProfile.ALL_FIGHTER_IDS when the manifest is missing or
## malformed, so views degrade to the profile's own roster order instead of
## rendering empty menus.
func roster_ids() -> Array:
	if not _roster_ids.is_empty():
		return _roster_ids
	var ids: Array = []
	if FileAccess.file_exists(ROSTER_MANIFEST_PATH):
		var file := FileAccess.open(ROSTER_MANIFEST_PATH, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			file.close()
			if parsed is Dictionary:
				var fighters: Variant = (parsed as Dictionary).get("fighters", [])
				if fighters is Array:
					for entry: Variant in fighters:
						if entry is Dictionary:
							var id := String((entry as Dictionary).get("id", ""))
							if id.length() > 0 and not ids.has(id):
								ids.append(id)
	if ids.is_empty():
		_warn_once("roster-manifest",
				"ProgressionModel: roster manifest unreadable; using PlayerProfile roster order.")
		var profile_api: Variant = load("res://scripts/progression/profile.gd")
		if profile_api is Script:
			ids = (profile_api as Script).ALL_FIGHTER_IDS.duplicate()
	_roster_ids = ids
	return _roster_ids


## Per fighter: {id, name, level 1..100, xp, xp_to_next, rank_title, bar_ratio,
## unlocked_forms, total_forms}.
func roster_mastery() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var profile := _resolve_profile()
	var rewards := _module("rewards")
	var mastery := _module("mastery")
	for fighter_id: String in roster_ids():
		var fighter := _fighter_progress(profile, rewards, fighter_id)
		var level := 1
		var xp := 0
		var xp_into := 0
		var xp_to_next := 0
		if mastery != null and fighter != null:
			var progress: Variant = mastery.call("get_mastery_progress", fighter)
			if progress is Dictionary:
				level = int(progress.get("mastery", 1))
				xp = int(progress.get("xp", 0))
				xp_into = int(progress.get("xp_into_mastery", 0))
				xp_to_next = int(progress.get("xp_to_next", 0))
		elif fighter != null:
			level = _int_value(fighter, "mastery", 1)
			xp = _int_value(fighter, "xp", 0)
		rows.append({
			"id": fighter_id,
			"name": _fighter_display_name(rewards, fighter_id),
			"level": level,
			"xp": xp,
			"xp_to_next": xp_to_next,
			"rank_title": _rank_title(mastery, level),
			"bar_ratio": _bar_ratio(xp_into, xp_to_next),
			"unlocked_forms": _unlocked_form_count(rewards, profile, fighter_id),
			"total_forms": _total_forms(rewards, fighter_id),
		})
	return rows


## {amount: int, spendable: bool} — spendable only when a live profile exists.
func currency_view() -> Dictionary:
	var profile := _resolve_profile()
	var amount := _int_value(profile, "currency", 0)
	return {"amount": amount, "spendable": profile != null and amount > 0}


## Per form: {name, short_name, unlocked, ready (mastery gate met), cost,
## unlock_mastery, current_mastery, aura, upgraded_special, purchasable}.
func form_gallery(fighter_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rewards := _module("rewards")
	if rewards == null:
		return out
	var profile := _resolve_profile()
	var current_mastery := _current_mastery(rewards, profile, fighter_id)
	var raw_forms := _spec_forms(_fighter_spec(rewards, fighter_id))
	var states: Variant = rewards.call("get_form_states", profile, fighter_id)
	if not (states is Array):
		return out
	var index := 0
	for state: Dictionary in states:
		var raw := _form_at(raw_forms, index)
		out.append({
			"name": String(state.get("name", "")),
			"short_name": String(state.get("short_name", "")),
			"unlocked": bool(state.get("unlocked", false)),
			"ready": bool(state.get("mastery_met", false)),
			"cost": int(state.get("cost", 0)),
			"unlock_mastery": int(state.get("mastery_required", 1)),
			"current_mastery": current_mastery,
			"aura": String(raw.get("aura", "#ffffff")),
			"upgraded_special": String(raw.get("upgradedSpecial", raw.get("upgraded_special", ""))),
			"purchasable": bool(state.get("can_unlock", false)),
		})
		index += 1
	return out


## 6 nodes: {node_id, label, description, rank, max_rank, effect_text,
## mastery_required, cost, prereq_met, purchasable}.
func upgrade_tree(fighter_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var upgrades := _module("upgrades")
	if upgrades == null:
		return out
	var profile := _resolve_profile()
	var tree: Variant = upgrades.call("get_upgrade_tree_for_fighter", fighter_id)
	if not (tree is Array):
		return out
	for node: Dictionary in tree:
		var node_id := String(node.get("id", ""))
		var max_rank := int(node.get("max_rank", 5))
		var rank := int(upgrades.call("get_upgrade_rank", profile, fighter_id, node_id))
		var maxed := rank >= max_rank
		var check: Variant = upgrades.call("can_purchase", profile, fighter_id, node_id)
		var reason := String(check.get("reason", "")) if check is Dictionary else "unknown"
		var base_mastery := int(node.get("mastery_required", 1))
		var next_mastery := base_mastery
		if not maxed:
			next_mastery = int(upgrades.call("required_mastery_for", node, rank))
		out.append({
			"node_id": node_id,
			"label": String(node.get("name", node_id.capitalize())),
			"description": String(node.get("description", "")),
			"rank": rank,
			"max_rank": max_rank,
			"effect_text": _upgrade_effect_text(node, maxed),
			"mastery_required": next_mastery,
			"cost": 0 if maxed else int(upgrades.call("upgrade_cost", node, rank)),
			"prereq_met": reason != "prerequisite",
			"purchasable": bool(check.get("ok", false)) if check is Dictionary else false,
		})
	return out


## First entry is the fighter's spec challenge, then every achievement:
## {name, description, progress, target, complete, reward_text}.
func challenges(fighter_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rewards := _module("rewards")
	if rewards == null:
		return out
	var profile := _resolve_profile()
	var fighter := _fighter_progress(profile, rewards, fighter_id)
	var challenge_state: Variant = _field_value(fighter, "challenge", {})
	var raw: Variant = _fighter_spec(rewards, fighter_id).get("challenge")
	if raw is Dictionary:
		var source: Dictionary = raw
		var threshold := _int_value(source, "threshold", 1)
		if threshold < 1:
			threshold = 1
		var spec_currency := _int_value(source, "rewardCurrency",
				_int_value(source, "reward_currency", 0))
		var spec_xp := _int_value(source, "rewardXp", _int_value(source, "reward_xp", 0))
		out.append({
			"name": "Challenge",
			"description": String(source.get("description", "")),
			"progress": _int_value(challenge_state, "progress", 0),
			"target": threshold,
			"complete": bool(_field_value(challenge_state, "completed", false)),
			"reward_text": _reward_text(spec_currency, spec_xp),
		})
	var states: Variant = rewards.call("get_achievement_states", profile)
	if states is Array:
		for state: Dictionary in states:
			var achievement: Dictionary = state.get("achievement", {})
			var target := _int_value(achievement, "target", 1)
			var progress := clampi(_int_value(state, "progress", 0), 0, target)
			var achievement_currency := _int_value(achievement, "reward_currency", 0)
			var achievement_xp := _int_value(achievement, "reward_xp", 0)
			out.append({
				"name": String(achievement.get("name", achievement.get("id", ""))),
				"description": String(achievement.get("description", "")),
				"progress": progress,
				"target": target,
				"complete": bool(state.get("unlocked", false)),
				"reward_text": _reward_text(achievement_currency, achievement_xp),
			})
	return out


## Flattens a Rewards.grant_match_rewards() result for the results screen.
## Accepts snake_case and camelCase keys; unknown shapes yield zeroed fields.
func reward_summary_dictionary(match_reward: Dictionary) -> Dictionary:
	var achievements: Array[Dictionary] = []
	var reward_achievements: Variant = _reward_field(
			match_reward, "achievements_unlocked", "achievementsUnlocked", [])
	var rewards := _module("rewards")
	if reward_achievements is Array:
		for entry: Variant in reward_achievements:
			achievements.append({"id": String(entry), "name": _achievement_name(rewards, String(entry))})
	var forms_ready: Array[String] = []
	var reward_forms: Variant = _reward_field(match_reward, "forms_ready", "formsReady", [])
	if reward_forms is Array:
		for key: Variant in reward_forms:
			forms_ready.append(String(key))
	var reward_xp := _as_dict(_reward_field(match_reward, "xp", "xpTotal", {}))
	var reward_currency := _as_dict(_reward_field(match_reward, "currency", "currencyTotal", {}))
	return {
		"xp_total": _int_value(reward_xp, "total", _int_value(match_reward, "xp_total", 0)),
		"currency_total": _int_value(reward_currency, "total",
				_int_value(match_reward, "currency_total", 0)),
		"mastery_before": _int_value(match_reward, "mastery_before", 0),
		"mastery_after": _int_value(match_reward, "mastery_after", 0),
		"levels_gained": _int_value(match_reward, "levels_gained", 0),
		"first_win": bool(_reward_field(
				match_reward, "first_win_with_fighter", "firstWinWithFighter", false)),
		"challenges_completed": bool(_reward_field(
				match_reward, "challenge_completed", "challengeCompleted", false)),
		"achievements": achievements,
		"forms_ready": forms_ready,
		"fighter_id": String(match_reward.get("fighter_id", match_reward.get("fighterId", ""))),
		"outcome": String(match_reward.get("outcome", "")),
	}


# --------------------------------------------------------------- actions ----

## {ok, reason, cost, fighter_id, currency}.
func try_unlock_fighter(fighter_id: String) -> Dictionary:
	var rewards := _module("rewards")
	if rewards == null:
		return _unavailable()
	var profile := _resolve_profile()
	var check := _as_dict(rewards.call("can_unlock_fighter", profile, fighter_id))
	if check.is_empty():
		return _unavailable()
	var was_allowed := bool(check.get("ok", false))
	var ok := was_allowed
	if ok:
		ok = bool(rewards.call("unlock_fighter", profile, fighter_id))
		if ok:
			_commit()
	return {
		"ok": ok,
		"reason": _action_reason(check, ok, was_allowed, "unlock-failed"),
		"cost": int(check.get("cost", 0)),
		"fighter_id": fighter_id,
		"currency": _int_value(profile, "currency", 0),
	}


## {ok, reason, cost, form_index, required_mastery, currency}.
func try_unlock_form(fighter_id: String, form_index: int) -> Dictionary:
	var rewards := _module("rewards")
	if rewards == null:
		return _unavailable()
	var profile := _resolve_profile()
	var check := _as_dict(rewards.call("can_unlock_form", profile, fighter_id, form_index))
	if check.is_empty():
		return _unavailable()
	var was_allowed := bool(check.get("ok", false))
	var ok := was_allowed
	if ok:
		ok = bool(rewards.call("unlock_form", profile, fighter_id, form_index))
		if ok:
			_commit()
	return {
		"ok": ok,
		"reason": _action_reason(check, ok, was_allowed, "unlock-failed"),
		"cost": int(check.get("cost", 0)),
		"form_index": form_index,
		"required_mastery": int(check.get("required_mastery", 0)),
		"currency": _int_value(profile, "currency", 0),
	}


## {ok, reason, cost, rank, next_rank, node_id, currency}.
func try_purchase_upgrade(fighter_id: String, node_id: String) -> Dictionary:
	var upgrades := _module("upgrades")
	if upgrades == null:
		return _unavailable()
	var profile := _resolve_profile()
	var check := _as_dict(upgrades.call("can_purchase", profile, fighter_id, node_id))
	if check.is_empty():
		return _unavailable()
	var was_allowed := bool(check.get("ok", false))
	var ok := was_allowed
	if ok:
		ok = bool(upgrades.call("purchase_upgrade", profile, fighter_id, node_id))
		if ok:
			_commit()
	return {
		"ok": ok,
		"reason": _action_reason(check, ok, was_allowed, "purchase-failed"),
		"cost": int(check.get("cost", 0)),
		"rank": int(check.get("rank", 0)),
		"next_rank": int(check.get("next_rank", 0)),
		"node_id": node_id,
		"currency": _int_value(profile, "currency", 0),
	}


# ------------------------------------------------------------ formatting ----

static func format_number(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	for index in range(digits.length() - 1, -1, -1):
		out = digits[index] + out
		var from_right := digits.length() - index
		if from_right % 3 == 0 and index > 0:
			out = "," + out
	return ("-" if value < 0 else "") + out


static func format_xp(value: int) -> String:
	return format_number(value)


static func format_currency(amount: int, suffix: String = "") -> String:
	return format_number(amount) + suffix


## ratio in [0, 1] -> "42%" / "42.5%" with `decimals`.
static func format_percent(ratio: float, decimals: int = 0) -> String:
	var clamped := clampf(ratio, 0.0, 1.0) * 100.0
	var spec := "%." + str(maxi(0, decimals)) + "f%%"
	return spec % clamped


# -------------------------------------------------------------- internals ----

func _module(key: String) -> Variant:
	if _modules.has(key):
		return _modules[key]
	var script: Variant = load(String(MODULE_PATHS[key]))
	var probe := String(MODULE_PROBES[key])
	if script is Script and _script_has_method(script, probe):
		_modules[key] = script
		return script
	_modules[key] = null
	_warn_once("module-" + key,
			"ProgressionModel: module '%s' unavailable; views/actions fall back." % key)
	return null


func _resolve_profile() -> Variant:
	var candidate: Variant = _profile
	if candidate == null and _store != null:
		if _store is Object and (_store as Object).has_method("get_profile"):
			candidate = (_store as Object).call("get_profile")
		elif _store is Dictionary:
			candidate = (_store as Dictionary).get("profile", _store)
		else:
			candidate = _store
	if candidate == null:
		return null
	if candidate is Object:
		var obj := candidate as Object
		if obj.has_method("get_fighter") or "currency" in obj:
			return obj
		if obj.has_method("to_dict"):
			var dict: Variant = obj.call("to_dict")
			if dict is Dictionary:
				return dict
		_warn_once("profile-shape",
				"ProgressionModel: profile object matches no known shape; views fall back to defaults.")
		return null
	if candidate is Dictionary:
		return candidate
	_warn_once("profile-shape",
			"ProgressionModel: profile is neither Object nor Dictionary; views fall back to defaults.")
	return null


func _fighter_progress(profile: Variant, rewards: Variant, fighter_id: String) -> Variant:
	if rewards != null:
		var fetched: Variant = rewards.call("get_fighter_progress", profile, fighter_id)
		if fetched != null:
			return fetched
	var fighters: Variant = _field_value(profile, "fighters", {})
	if fighters is Dictionary and (fighters as Dictionary).has(fighter_id):
		return (fighters as Dictionary)[fighter_id]
	return null


func _current_mastery(rewards: Variant, profile: Variant, fighter_id: String) -> int:
	return _int_value(_fighter_progress(profile, rewards, fighter_id), "mastery", 1)


func _fighter_spec(rewards: Variant, fighter_id: String) -> Dictionary:
	if rewards == null:
		return {}
	return _as_dict(rewards.call("get_fighter_spec", fighter_id))


func _fighter_display_name(rewards: Variant, fighter_id: String) -> String:
	var spec := _fighter_spec(rewards, fighter_id)
	var name := String(spec.get("name", ""))
	if name.length() > 0:
		return name
	var parts := fighter_id.replace("-", "_").split("_", false)
	var built := ""
	for part: String in parts:
		built = built + " " + part.capitalize() if built.length() > 0 else part.capitalize()
	return built if built.length() > 0 else fighter_id


func _rank_title(mastery: Variant, level: int) -> String:
	if mastery != null:
		var rank := _as_dict(mastery.call("get_mastery_rank", level))
		if not rank.is_empty():
			return String(rank.get("label", ""))
	return "Mastery %d" % level


func _bar_ratio(xp_into: int, xp_to_next: int) -> float:
	if xp_to_next <= 0:
		return 1.0
	return clampf(float(xp_into) / float(xp_to_next), 0.0, 1.0)


func _unlocked_form_count(rewards: Variant, profile: Variant, fighter_id: String) -> int:
	if rewards != null:
		return int(rewards.call("unlocked_form_count", profile, fighter_id))
	var unlocked: Variant = _field_value(profile, "unlocked_forms", {})
	if unlocked is Dictionary:
		var keys: Variant = (unlocked as Dictionary).get(fighter_id, [])
		return keys.size() if keys is Array else 0
	return 0


func _total_forms(rewards: Variant, fighter_id: String) -> int:
	var forms := _spec_forms(_fighter_spec(rewards, fighter_id))
	return forms.size()


func _spec_forms(spec: Dictionary) -> Array:
	var forms: Variant = spec.get("forms", spec.get("Forms", []))
	return forms if forms is Array else []


func _form_at(forms: Array, index: int) -> Dictionary:
	if index < 0 or index >= forms.size() or not (forms[index] is Dictionary):
		return {}
	return forms[index]


func _upgrade_effect_text(node: Dictionary, maxed: bool) -> String:
	if maxed:
		return "Fully upgraded"
	var per_rank := float(node.get("per_rank", 0.0))
	if String(node.get("stat", "")) == "comboCapacity":
		return "+%d combo hit per rank" % roundi(per_rank)
	return "+%d%% per rank" % roundi(per_rank * 100.0)


func _reward_text(currency: int, xp: int) -> String:
	return "+%s currency, +%s XP" % [format_number(currency), format_number(xp)]


func _achievement_name(rewards: Variant, achievement_id: String) -> String:
	if rewards != null:
		var constants: Dictionary = (rewards as Script).get_script_constant_map()
		var list: Variant = constants.get("ACHIEVEMENTS", [])
		if list is Array:
			for achievement: Dictionary in list:
				if String(achievement.get("id", "")) == achievement_id:
					return String(achievement.get("name", achievement_id))
	return achievement_id


func _reward_field(source: Dictionary, snake_key: String, camel_key: String,
		fallback: Variant) -> Variant:
	if source.has(snake_key):
		return source[snake_key]
	if source.has(camel_key):
		return source[camel_key]
	return fallback


func _commit() -> void:
	if _store is Object and (_store as Object).has_method("commit"):
		(_store as Object).call("commit")


## Reason precedence: success -> "", allowed-but-failed -> failure tag,
## blocked -> the module's own reason string.
func _action_reason(check: Dictionary, ok: bool, was_allowed: bool, failure_tag: String) -> String:
	if ok:
		return ""
	return failure_tag if was_allowed else String(check.get("reason", ""))


## Script.has_method() misses some static declarations; the method list never does.
static func _script_has_method(script: Variant, method_name: String) -> bool:
	if script == null or not (script is Script):
		return false
	if (script as Script).has_method(method_name):
		return true
	for info: Dictionary in (script as Script).get_script_method_list():
		if String(info.get("name", "")) == method_name:
			return true
	return false


func _unavailable() -> Dictionary:
	return {"ok": false, "reason": UNAVAILABLE_REASON}


func _as_dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _field_value(source: Variant, key: String, fallback: Variant = null) -> Variant:
	if source == null:
		return fallback
	if source is Dictionary:
		return (source as Dictionary).get(key, fallback)
	var obj := source as Object
	if obj != null and key in obj:
		return obj.get(key)
	return fallback


static func _int_value(source: Variant, key: String, fallback: int = 0) -> int:
	var value: Variant = _field_value(source, key, null)
	if value is int or value is float:
		return int(value)
	return fallback


func _warn_once(key: String, message: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(message)
