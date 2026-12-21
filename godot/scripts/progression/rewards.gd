class_name Rewards
extends RefCounted
## Gameplay progression hooks: match rewards, fighter/form unlocks, fighter
## challenges, achievements, battle-ready stats and the match-start gate.
## Port of src/progression/Progression.ts + the match gate from ProgressionApi.ts.
## All reward numbers are verified balance data — do not retune here.

const ProfileApi := preload("res://scripts/progression/profile.gd")
const MasteryApi := preload("res://scripts/progression/mastery.gd")
const UpgradesApi := preload("res://scripts/progression/upgrades.gd")

## Reward table (PROGRESSION_RULES in the TS build).
const OUTCOME_XP := {"win": 120, "loss": 55, "draw": 70}
const OUTCOME_CURRENCY := {"win": 100, "loss": 30, "draw": 45}
const PERFORMANCE_XP_MAX := 100
const PARRY_XP_MAX := 30
const ULTIMATE_XP := 15
const COMBO_XP_MAX := 60
const COMBO_XP_PER_HIT := 5
const FIRST_WIN_XP := 150
const FIRST_WIN_CURRENCY := 100
const PERFORMANCE_CURRENCY_MAX := 70
const PARRY_CURRENCY_MAX := 20

const FIGHTER_UNLOCK_COSTS := {
	"goku": 0,
	"vegeta": 450,
	"broly": 900,
	"gohan": 600,
	"frieza": 800,
	"luffy": 0,
	"zoro": 500,
	"sanji": 500,
	"shanks": 850,
	"law": 700,
	"naruto": 0,
	"sasuke": 550,
	"madara": 1000,
	"kakashi": 600,
	"obito": 850,
	"jotaro": 0,
	"dio": 900,
	"giorno": 850,
	"josuke": 650,
	"diavolo": 900,
	"ichigo": 0,
	"aizen": 1000,
	"kenpachi": 800,
	"byakuya": 700,
	"yamamoto": 1000,
}

## Currency price for form slots 0..5, then +250 per extra slot. Mastery is
## always required as well; forms are never auto-granted on level-up.
const FORM_UNLOCK_COSTS := [200, 350, 500, 700, 900, 1200]
const FORM_EXTRA_SLOT_COST := 250

const ACHIEVEMENTS := [
	{
		"id": "first_blood", "name": "First Blood", "description": "Win your first match.",
		"metric": "wins", "target": 1, "reward_currency": 100, "reward_xp": 50,
	},
	{
		"id": "ten_wins", "name": "Tenfold", "description": "Win 10 matches.",
		"metric": "wins", "target": 10, "reward_currency": 300, "reward_xp": 150,
	},
	{
		"id": "combo_10", "name": "Chain Artist", "description": "Reach a 10-hit combo.",
		"metric": "bestCombo", "target": 10, "reward_currency": 150, "reward_xp": 75,
	},
	{
		"id": "parry_adept", "name": "Perfect Read", "description": "Land 25 parries across all matches.",
		"metric": "parries", "target": 25, "reward_currency": 200, "reward_xp": 100,
	},
	{
		"id": "ultimate_five", "name": "Finisher", "description": "Land 5 ultimates.",
		"metric": "ultimates", "target": 5, "reward_currency": 250, "reward_xp": 100,
	},
	{
		"id": "damage_10k", "name": "Wall Breaker", "description": "Deal 10,000 total damage.",
		"metric": "damage", "target": 10000, "reward_currency": 250, "reward_xp": 100,
	},
	{
		"id": "veteran_25", "name": "Veteran", "description": "Play 25 matches.",
		"metric": "matches", "target": 25, "reward_currency": 300, "reward_xp": 150,
	},
	{
		"id": "mastery_25", "name": "Adept", "description": "Reach mastery 25 with any fighter.",
		"metric": "mastery", "target": 25, "reward_currency": 300, "reward_xp": 150,
	},
	{
		"id": "mastery_100", "name": "Limit Break", "description": "Reach mastery 100 with any fighter.",
		"metric": "mastery", "target": 100, "reward_currency": 1000, "reward_xp": 500,
	},
	{
		"id": "roster_10", "name": "Gathering Storm", "description": "Unlock 10 fighters.",
		"metric": "fighters", "target": 10, "reward_currency": 400, "reward_xp": 100,
	},
	{
		"id": "form_collector", "name": "Beyond Form", "description": "Unlock 5 forms.",
		"metric": "forms", "target": 5, "reward_currency": 350, "reward_xp": 100,
	},
	{
		"id": "upgraded_15", "name": "Forged", "description": "Purchase 15 total upgrade ranks.",
		"metric": "upgrades", "target": 15, "reward_currency": 300, "reward_xp": 100,
	},
]

## Fighter specs (godot/data/fighters/*.json dictionaries) registered by the
## roster loader; needed only for challenges and form gates.
static var _spec_registry: Dictionary = {}


static func register_fighter_spec(spec: Dictionary) -> void:
	var fighter_id := String(spec.get("id", ""))
	if fighter_id.length() == 0:
		return
	# Store a normalized copy so menu consumers get one vocabulary: the Godot
	# fighter JSON (`metric` + numeric `target`) keeps both, plus `threshold`
	# and the camelCase reward keys the TS-shaped UI reads.
	var normalized := spec.duplicate(true)
	var challenge := _challenge_spec(spec)
	if not challenge.is_empty():
		var raw: Variant = normalized.get("challenge")
		if raw is Dictionary:
			raw["threshold"] = int(challenge["threshold"])
			raw["metric"] = String(challenge["target"])
			if typeof(raw.get("target")) != TYPE_INT:
				raw["target"] = int(challenge["threshold"])
			raw["rewardCurrency"] = int(challenge["reward_currency"])
			raw["rewardXp"] = int(challenge["reward_xp"])
			normalized["challenge"] = raw
	_spec_registry[fighter_id] = normalized


static func register_fighter_specs(specs: Array) -> void:
	for spec: Variant in specs:
		if spec is Dictionary:
			register_fighter_spec(spec)


static func get_fighter_spec(fighter_id: String) -> Dictionary:
	var spec: Variant = _spec_registry.get(fighter_id)
	return spec if spec is Dictionary else {}


static func clear_fighter_spec_registry() -> void:
	_spec_registry.clear()


static func get_achievements() -> Array:
	return ACHIEVEMENTS.duplicate(true)


static func outcome_for(winner: int) -> String:
	if winner == 0:
		return "win"
	if winner == 1:
		return "loss"
	return "draw"


static func get_fighter_progress(profile: Variant, fighter_id: String) -> Variant:
	if profile == null:
		return ProfileApi.create_fighter_progress(fighter_id)
	return profile.get_fighter(fighter_id)


static func get_unlocked_fighters(profile: Variant) -> Array[String]:
	var owned := {}
	if profile != null:
		for id: String in profile.get_unlocked_fighter_ids():
			owned[id] = true
	var result: Array[String] = []
	for id: String in ProfileApi.ALL_FIGHTER_IDS:
		if owned.has(id):
			result.append(id)
	return result


static func is_fighter_unlocked(profile: Variant, fighter_id: String) -> bool:
	if not ProfileApi.is_roster_fighter(fighter_id):
		return false
	if profile == null:
		return ProfileApi.STARTING_FIGHTERS.has(fighter_id)
	if bool(profile.flags.get("debug_unlock_all", false)):
		return true
	if ProfileApi.STARTING_FIGHTERS.has(fighter_id):
		return true
	return profile.unlocked_fighters.has(fighter_id)


static func fighter_unlock_cost(fighter_id: String) -> int:
	return int(FIGHTER_UNLOCK_COSTS.get(fighter_id, 10000))


## Result envelope: {ok, reason, cost}. `reason` is "" when allowed.
static func can_unlock_fighter(profile: Variant, fighter_id: String) -> Dictionary:
	if not FIGHTER_UNLOCK_COSTS.has(fighter_id):
		return {"ok": false, "reason": "unknown-fighter", "cost": 0}
	if is_fighter_unlocked(profile, fighter_id):
		return {"ok": false, "reason": "already-unlocked", "cost": 0}
	var cost := fighter_unlock_cost(fighter_id)
	if profile == null or int(profile.currency) < cost:
		return {"ok": false, "reason": "currency", "cost": cost}
	return {"ok": true, "reason": "", "cost": cost}


## Spends currency and unlocks a fighter. Failure leaves the profile untouched.
static func unlock_fighter(profile: Variant, fighter_id: String) -> bool:
	var check := can_unlock_fighter(profile, fighter_id)
	if not bool(check["ok"]):
		return false
	var cost := int(check["cost"])
	profile.currency = maxi(0, int(profile.currency) - cost)
	profile.totals["currency_spent"] = int(profile.totals.get("currency_spent", 0)) + cost
	if not profile.unlocked_fighters.has(fighter_id):
		profile.unlocked_fighters.append(fighter_id)
	profile.get_fighter(fighter_id)
	return true


static func form_unlock_cost(index: int) -> int:
	var slot := maxi(0, index)
	if slot < FORM_UNLOCK_COSTS.size():
		return int(FORM_UNLOCK_COSTS[slot])
	return int(FORM_UNLOCK_COSTS[FORM_UNLOCK_COSTS.size() - 1]) + (slot - FORM_UNLOCK_COSTS.size() + 1) * FORM_EXTRA_SLOT_COST


static func is_form_unlocked(profile: Variant, spec_or_id: Variant, form_index: int) -> bool:
	if profile == null:
		return false
	if bool(profile.flags.get("debug_unlock_all", false)):
		return true
	var spec := _resolve_spec(spec_or_id)
	var forms := _spec_forms(spec)
	if form_index < 0 or form_index >= forms.size():
		return false
	var keys: Array = _form_key_list(profile.unlocked_forms.get(String(spec.get("id", ""))))
	for alias: String in _form_aliases(forms[form_index], form_index):
		if keys.has(alias):
			return true
	return false


static func unlocked_form_count(profile: Variant, spec_or_id: Variant) -> int:
	if profile == null:
		return 0
	var spec := _resolve_spec(spec_or_id)
	var forms := _spec_forms(spec)
	if bool(profile.flags.get("debug_unlock_all", false)):
		return forms.size()
	var keys: Array = _form_key_list(profile.unlocked_forms.get(String(spec.get("id", ""))))
	var seen := {}
	var count := 0
	for index in forms.size():
		var key := MasteryApi.form_key(forms[index], index)
		if seen.has(key):
			continue
		seen[key] = true
		for alias: String in _form_aliases(forms[index], index):
			if keys.has(alias):
				count += 1
				break
	return count


## Result envelope: {ok, reason, cost, required_mastery, mastery}.
static func can_unlock_form(profile: Variant, spec_or_id: Variant, form_index: int) -> Dictionary:
	var spec := _resolve_spec(spec_or_id)
	var forms := _spec_forms(spec)
	var mastery := MasteryApi.MASTERY_MIN
	if profile != null:
		mastery = int(get_fighter_progress(profile, String(spec.get("id", ""))).mastery)
	if form_index < 0 or form_index >= forms.size():
		return {"ok": false, "reason": "invalid-form", "cost": 0, "required_mastery": 0, "mastery": mastery}
	var form: Dictionary = forms[form_index]
	var required := int(form.get("unlockMastery", form.get("unlock_mastery", 1)))
	if is_form_unlocked(profile, spec, form_index):
		return {"ok": false, "reason": "already-unlocked", "cost": 0, "required_mastery": required, "mastery": mastery}
	if not is_fighter_unlocked(profile, String(spec.get("id", ""))):
		return {
			"ok": false, "reason": "fighter-locked", "cost": form_unlock_cost(form_index),
			"required_mastery": required, "mastery": mastery,
		}
	var cost := form_unlock_cost(form_index)
	if mastery < required:
		return {"ok": false, "reason": "mastery", "cost": cost, "required_mastery": required, "mastery": mastery}
	if int(profile.currency) < cost:
		return {"ok": false, "reason": "currency", "cost": cost, "required_mastery": required, "mastery": mastery}
	return {"ok": true, "reason": "", "cost": cost, "required_mastery": required, "mastery": mastery}


## Spends currency and permanently unlocks a form for its fighter.
static func unlock_form(profile: Variant, spec_or_id: Variant, form_index: int) -> bool:
	var spec := _resolve_spec(spec_or_id)
	var forms := _spec_forms(spec)
	var check := can_unlock_form(profile, spec, form_index)
	if not bool(check["ok"]):
		return false
	if form_index < 0 or form_index >= forms.size():
		return false
	var fighter_id := String(spec.get("id", ""))
	var key := MasteryApi.form_key(forms[form_index], form_index)
	var keys: Array = _form_key_list(profile.unlocked_forms.get(fighter_id))
	if not keys.has(key):
		keys.append(key)
	profile.unlocked_forms[fighter_id] = keys
	var cost := int(check["cost"])
	profile.currency = maxi(0, int(profile.currency) - cost)
	profile.totals["currency_spent"] = int(profile.totals.get("currency_spent", 0)) + cost
	return true


static func get_form_states(profile: Variant, spec_or_id: Variant) -> Array:
	var spec := _resolve_spec(spec_or_id)
	var forms := _spec_forms(spec)
	var states: Array = []
	for index in forms.size():
		var form: Dictionary = forms[index]
		var check := can_unlock_form(profile, spec, index)
		var cost := form_unlock_cost(index)
		var required := int(form.get("unlockMastery", form.get("unlock_mastery", 1)))
		states.append({
			"index": index,
			"key": MasteryApi.form_key(form, index),
			"name": String(form.get("name", "")),
			"short_name": String(form.get("shortName", form.get("short_name", ""))),
			"unlocked": is_form_unlocked(profile, spec, index),
			"mastery_required": required,
			"mastery_met": int(check["mastery"]) >= required,
			"cost": cost,
			"affordable": profile != null and int(profile.currency) >= cost,
			"can_unlock": bool(check["ok"]),
			"reason": String(check["reason"]),
		})
	return states


## Stable form keys whose mastery gate is met but which are still unpurchased.
static func ready_form_keys(profile: Variant, spec_or_id: Variant) -> Array[String]:
	var result: Array[String] = []
	var spec := _resolve_spec(spec_or_id)
	if spec.is_empty() or profile == null:
		return result
	if bool(profile.flags.get("debug_unlock_all", false)):
		return result
	if not is_fighter_unlocked(profile, String(spec.get("id", ""))):
		return result
	for state: Dictionary in get_form_states(profile, spec):
		if not bool(state["unlocked"]) and bool(state["mastery_met"]):
			result.append(String(state["key"]))
	return result


## Ready form keys for a fighter id resolved through the spec registry.
static func ready_form_keys_for(profile: Variant, fighter_id: String) -> Array[String]:
	return ready_form_keys(profile, get_fighter_spec(fighter_id))


static func get_fighter_mastery_checks(profile: Variant, spec_or_id: Variant) -> Array:
	var spec := _resolve_spec(spec_or_id)
	if spec.is_empty():
		return []
	return MasteryApi.form_mastery_checks(get_fighter_progress(profile, String(spec.get("id", ""))), _spec_forms(spec))


## Mastery baseline + purchased upgrades, ready for combat.
static func get_battle_stats(base: Dictionary, profile: Variant, fighter_id: String, archetype: String = "") -> Dictionary:
	var fighter: Variant = get_fighter_progress(profile, fighter_id)
	var mastery := MasteryApi.MASTERY_MIN if fighter == null else int(fighter.mastery)
	var with_mastery := MasteryApi.apply_mastery_stats(base, mastery)
	return UpgradesApi.apply_upgrade_effects(with_mastery, UpgradesApi.get_upgrade_effects(profile, fighter_id, archetype))


## Read-only mastery/upgrade multipliers for menu copy.
static func get_fighter_stat_progression(profile: Variant, fighter_id: String) -> Dictionary:
	var fighter: Variant = get_fighter_progress(profile, fighter_id)
	var mastery := MasteryApi.MASTERY_MIN if fighter == null else int(fighter.mastery)
	var effects := UpgradesApi.get_upgrade_effects(profile, fighter_id)
	return {
		"mastery": MasteryApi.clamp_mastery(float(mastery)),
		"mastery_multipliers": MasteryApi.mastery_stat_bonuses(mastery),
		"upgrade_effects": effects,
		"has_upgrades": int(effects["total_ranks"]) > 0,
	}


static func get_achievement_states(profile: Variant) -> Array:
	var states: Array = []
	for achievement: Dictionary in ACHIEVEMENTS:
		var state := {"progress": 0, "unlocked": false, "unlocked_at": -1}
		if profile != null:
			var stored: Variant = profile.achievements.get(String(achievement["id"]))
			if stored is Dictionary:
				state = stored
		states.append({
			"achievement": achievement.duplicate(true),
			"progress": int(state.get("progress", 0)),
			"unlocked": bool(state.get("unlocked", false)),
			"unlocked_at": int(state.get("unlocked_at", -1)),
		})
	return states


## Result envelope: {unlocked: Array[String], xp_gained, currency_gained}.
static func evaluate_achievements(profile: Variant, fighter_id: String, now: int = 0) -> Dictionary:
	var unlocked: Array[String] = []
	var xp_gained := 0
	var currency_gained := 0
	if profile == null:
		return {"unlocked": unlocked, "xp_gained": 0, "currency_gained": 0}
	var fighter: Variant = get_fighter_progress(profile, fighter_id)
	for achievement: Dictionary in ACHIEVEMENTS:
		var achievement_id := String(achievement["id"])
		var state: Variant = profile.achievements.get(achievement_id)
		if not (state is Dictionary):
			state = {"progress": 0, "unlocked": false, "unlocked_at": -1}
		profile.achievements[achievement_id] = state
		var target := int(achievement["target"])
		var metric := _achievement_metric(profile, String(achievement["metric"]))
		state["progress"] = mini(target, maxi(int(state.get("progress", 0)), metric))
		if bool(state.get("unlocked", false)) or metric < target:
			continue
		state["progress"] = target
		state["unlocked"] = true
		state["unlocked_at"] = now
		unlocked.append(achievement_id)
		currency_gained += _grant_currency(profile, int(achievement["reward_currency"]))
		xp_gained += _grant_fighter_xp(profile, fighter, int(achievement["reward_xp"]))
	return {"unlocked": unlocked, "xp_gained": xp_gained, "currency_gained": currency_gained}


## Main gameplay hook. `summary` accepts snake_case keys with camelCase
## fallbacks: winner (0 = player, 1 = opponent, -1/null = draw), fighter_id,
## opponent_id, ultimate_landed, max_combo, parries, forms_used, damage_dealt,
## duration_ticks. Mutates the profile, notifies `store` when supplied, and
## returns the full reward breakdown. Unknown fighter ids return {}.
static func grant_match_rewards(profile: Variant, summary: Dictionary, store: Variant = null, now: int = 0) -> Dictionary:
	var fighter_id := String(_field(summary, "fighter_id", "fighterId", ""))
	if profile == null or not ProfileApi.is_roster_fighter(fighter_id):
		push_error("grant_match_rewards: unknown fighter id '%s'" % fighter_id)
		return {}

	var fighter: Variant = get_fighter_progress(profile, fighter_id)
	var winner := _summary_winner(summary)
	var outcome := outcome_for(winner)
	var damage_dealt := _clamp_int(_field(summary, "damage_dealt", "damageDealt", 0), 0, 0, 1000000)
	var max_combo := _clamp_int(_field(summary, "max_combo", "maxCombo", 0), 0, 0, 999)
	var parries := _clamp_int(_field(summary, "parries", "parry_count", 0), 0, 0, 999)
	var forms_used := _unique_strings(_field(summary, "forms_used", "formsUsed", []))
	var ultimate_landed := bool(_field(summary, "ultimate_landed", "ultimateLanded", false))
	var duration_ticks := _clamp_int(_field(summary, "duration_ticks", "durationTicks", 0), 0, 0, 100000000)
	var mastery_before := int(fighter.mastery)
	var first_win_with_fighter := outcome == "win" and int(fighter.wins) == 0

	# Grant order matches the TS implementation (XP caps depend on it).
	var xp := {
		"outcome": _grant_fighter_xp(profile, fighter, int(OUTCOME_XP[outcome])),
		"performance": 0,
		"combo": _grant_fighter_xp(profile, fighter, mini(COMBO_XP_MAX, max_combo * COMBO_XP_PER_HIT)),
		"first_win": _grant_fighter_xp(profile, fighter, FIRST_WIN_XP if first_win_with_fighter else 0),
		"challenge": 0,
		"achievement": 0,
		"total": 0,
	}

	var performance_xp := mini(PERFORMANCE_XP_MAX, roundi(float(damage_dealt) / 10.0))
	performance_xp += mini(PARRY_XP_MAX, parries * 6)
	if ultimate_landed:
		performance_xp += ULTIMATE_XP
	xp["performance"] = _grant_fighter_xp(profile, fighter, performance_xp)

	var performance_currency := mini(PERFORMANCE_CURRENCY_MAX, roundi(float(damage_dealt) / 15.0))
	performance_currency += mini(PARRY_CURRENCY_MAX, parries * 2)
	var first_win_currency := _grant_currency(profile, FIRST_WIN_CURRENCY) if first_win_with_fighter else 0
	var currency := {
		"outcome": _grant_currency(profile, int(OUTCOME_CURRENCY[outcome])),
		"performance": _grant_currency(profile, performance_currency),
		"first_win": first_win_currency,
		"challenge": 0,
		"achievement": 0,
		"total": 0,
	}

	# Fighter/totals bookkeeping happens before achievements so metrics are current.
	fighter.matches = int(fighter.matches) + 1
	if outcome == "win":
		fighter.wins = int(fighter.wins) + 1
	elif outcome == "loss":
		fighter.losses = int(fighter.losses) + 1
	else:
		fighter.draws = int(fighter.draws) + 1
	fighter.total_damage = int(fighter.total_damage) + damage_dealt
	if ultimate_landed:
		fighter.ultimates_landed = int(fighter.ultimates_landed) + 1
	fighter.parries = int(fighter.parries) + parries
	fighter.best_combo = maxi(int(fighter.best_combo), max_combo)
	for form: String in forms_used:
		if not fighter.forms_used.has(form):
			fighter.forms_used.append(form)
	fighter.last_played_at = now

	var totals: Dictionary = profile.totals
	totals["matches"] = int(totals.get("matches", 0)) + 1
	if outcome == "win":
		totals["wins"] = int(totals.get("wins", 0)) + 1
	elif outcome == "loss":
		totals["losses"] = int(totals.get("losses", 0)) + 1
	else:
		totals["draws"] = int(totals.get("draws", 0)) + 1
	totals["damage_dealt"] = int(totals.get("damage_dealt", 0)) + damage_dealt
	if ultimate_landed:
		totals["ultimates_landed"] = int(totals.get("ultimates_landed", 0)) + 1
	totals["parries"] = int(totals.get("parries", 0)) + parries
	totals["best_combo"] = maxi(int(totals.get("best_combo", 0)), max_combo)
	totals["forms_used"] = int(totals.get("forms_used", 0)) + forms_used.size()
	totals["playtime_ticks"] = int(totals.get("playtime_ticks", 0)) + duration_ticks

	var spec := get_fighter_spec(fighter_id)
	var challenge_completed := false
	if not spec.is_empty():
		var challenge := _update_challenge(profile, fighter, spec, outcome, summary, now)
		challenge_completed = bool(challenge["completed"])
		xp["challenge"] = int(challenge["xp"])
		currency["challenge"] = int(challenge["currency"])

	var achievements := evaluate_achievements(profile, fighter_id, now)
	xp["achievement"] = int(achievements["xp_gained"])
	currency["achievement"] = int(achievements["currency_gained"])

	xp["total"] = int(xp["outcome"]) + int(xp["performance"]) + int(xp["combo"])
	xp["total"] = int(xp["total"]) + int(xp["first_win"]) + int(xp["challenge"]) + int(xp["achievement"])
	currency["total"] = int(currency["outcome"]) + int(currency["performance"]) + int(currency["first_win"])
	currency["total"] = int(currency["total"]) + int(currency["challenge"]) + int(currency["achievement"])

	var forms_ready: Array[String] = []
	if not spec.is_empty():
		forms_ready = ready_form_keys(profile, spec)
	var mastery_after := int(fighter.mastery)
	profile.updated_at = now

	if store != null and typeof(store) == TYPE_OBJECT and store.has_method("commit"):
		store.commit()

	return {
		"fighter_id": fighter_id,
		"outcome": outcome,
		"xp": xp,
		"currency": currency,
		"xp_total": int(xp["total"]),
		"currency_total": int(currency["total"]),
		"mastery_before": mastery_before,
		"mastery_after": mastery_after,
		"levels_gained": maxi(0, mastery_after - mastery_before),
		"first_win_with_fighter": first_win_with_fighter,
		"challenge_completed": challenge_completed,
		"forms_ready": forms_ready,
		"achievements_unlocked": achievements["unlocked"],
		"timestamp": now,
	}


## Match-start gate. Only player-controlled sides must own their fighter, so a
## CPU opponent may mirror a locked fighter on a fresh save.
## Result: {ok, reasons: Array[String], fighters: Array[Dictionary]}.
static func can_start_match(profile: Variant, p1: String, p2: String, player_sides: Array = [0]) -> Dictionary:
	var fighters: Array = []
	var reasons: Array[String] = []
	var ids := [p1, p2]
	for side in 2:
		var fighter_id := String(ids[side])
		var controllable := player_sides.has(side)
		if not ProfileApi.is_roster_fighter(fighter_id):
			fighters.append({
				"side": side,
				"fighter_id": fighter_id,
				"controllable": controllable,
				"unlocked": true,
				"reason": "",
				"fighter": null,
			})
			continue
		var unlocked := is_fighter_unlocked(profile, fighter_id)
		var reason := ""
		if not unlocked and controllable:
			reason = "fighter-locked"
			reasons.append("%s is locked" % fighter_id)
		fighters.append({
			"side": side,
			"fighter_id": fighter_id,
			"controllable": controllable,
			"unlocked": unlocked,
			"reason": reason,
			"fighter": get_fighter_progress(profile, fighter_id) if unlocked else null,
		})
	return {"ok": reasons.is_empty(), "reasons": reasons, "fighters": fighters}


## Debug helper: unlocks every fighter, maxes mastery/upgrades, grants currency
## and marks every achievement/challenge complete. Never expose in shipping UI.
static func unlock_all_for_debug(profile: Variant, now: int = 0) -> void:
	if profile == null:
		return
	profile.flags["debug_unlock_all"] = true
	profile.unlocked_fighters = ProfileApi.starting_roster()
	for id: String in ProfileApi.ALL_FIGHTER_IDS:
		if not profile.unlocked_fighters.has(id):
			profile.unlocked_fighters.append(id)
	profile.currency = maxi(int(profile.currency), 1000000)

	for fighter_id: String in ProfileApi.ALL_FIGHTER_IDS:
		var fighter: Variant = profile.get_fighter(fighter_id)
		fighter.xp = MasteryApi.TOTAL_XP_TO_MASTERY_MAX
		fighter.mastery = MasteryApi.MASTERY_MAX
		for node: Dictionary in UpgradesApi.get_upgrade_tree_for_fighter(fighter_id):
			fighter.upgrade_ranks[String(node["id"])] = int(node["max_rank"])
	profile.total_xp = maxi(int(profile.total_xp), MasteryApi.TOTAL_XP_TO_MASTERY_MAX * ProfileApi.ALL_FIGHTER_IDS.size())

	for achievement: Dictionary in ACHIEVEMENTS:
		var achievement_id := String(achievement["id"])
		var state: Variant = profile.achievements.get(achievement_id)
		if not (state is Dictionary):
			state = {"progress": 0, "unlocked": false, "unlocked_at": -1}
		state["progress"] = int(achievement["target"])
		state["unlocked"] = true
		if int(state.get("unlocked_at", -1)) < 0:
			state["unlocked_at"] = now
		profile.achievements[achievement_id] = state

	for fighter_id: String in _spec_registry.keys():
		var spec: Dictionary = _spec_registry[fighter_id]
		var forms := _spec_forms(spec)
		var keys: Array = []
		for index in forms.size():
			keys.append(MasteryApi.form_key(forms[index], index))
		profile.unlocked_forms[fighter_id] = keys
		var challenge := _challenge_spec(spec)
		if not challenge.is_empty():
			var fighter: Variant = profile.get_fighter(fighter_id)
			fighter.challenge["progress"] = maxi(1, int(challenge["threshold"]))
			fighter.challenge["completed"] = true
			if int(fighter.challenge.get("completed_at", -1)) < 0:
				fighter.challenge["completed_at"] = now
	profile.updated_at = now


static func _grant_currency(profile: Variant, amount: int) -> int:
	var gained := maxi(0, amount)
	profile.currency = int(profile.currency) + gained
	profile.totals["currency_earned"] = int(profile.totals.get("currency_earned", 0)) + gained
	return gained


static func _grant_fighter_xp(profile: Variant, fighter: Variant, amount: int) -> int:
	var result := MasteryApi.apply_xp(fighter, amount)
	var applied := int(result["xp_applied"])
	profile.total_xp = int(profile.total_xp) + applied
	profile.totals["xp_earned"] = int(profile.totals.get("xp_earned", 0)) + applied
	return applied


## Result: {completed: bool, currency: int, xp: int}.
static func _update_challenge(profile: Variant, fighter: Variant, spec: Dictionary, outcome: String, summary: Dictionary, now: int) -> Dictionary:
	var none := {"completed": false, "currency": 0, "xp": 0}
	var challenge := _challenge_spec(spec)
	if challenge.is_empty() or bool(fighter.challenge.get("completed", false)):
		return none
	var threshold := maxi(1, int(challenge["threshold"]))

	var value := 0
	match String(challenge["target"]):
		"win":
			value = 1 if outcome == "win" else 0
		"ultimate":
			value = 1 if bool(_field(summary, "ultimate_landed", "ultimateLanded", false)) else 0
		"combo":
			value = _clamp_int(_field(summary, "max_combo", "maxCombo", 0), 0, 0, 999)
		"parry":
			value = _clamp_int(_field(summary, "parries", "parry_count", 0), 0, 0, 999)
		"form":
			value = _unique_strings(_field(summary, "forms_used", "formsUsed", [])).size()
		"damage":
			value = _clamp_int(_field(summary, "damage_dealt", "damageDealt", 0), 0, 0, 1000000)

	var current_progress := int(fighter.challenge.get("progress", 0))
	var next_progress := current_progress + value
	if String(challenge["target"]) == "combo":
		next_progress = maxi(current_progress, value)
	fighter.challenge["progress"] = mini(threshold, maxi(0, next_progress))
	if int(fighter.challenge["progress"]) < threshold:
		return none

	fighter.challenge["completed"] = true
	fighter.challenge["completed_at"] = now
	var currency := _grant_currency(profile, int(challenge["reward_currency"]))
	var xp := _grant_fighter_xp(profile, fighter, int(challenge["reward_xp"]))
	return {"completed": true, "currency": currency, "xp": xp}


static func _achievement_metric(profile: Variant, metric: String) -> int:
	var totals: Dictionary = profile.totals
	match metric:
		"matches":
			return int(totals.get("matches", 0))
		"wins":
			return int(totals.get("wins", 0))
		"bestCombo":
			return int(totals.get("best_combo", 0))
		"ultimates":
			return int(totals.get("ultimates_landed", 0))
		"parries":
			return int(totals.get("parries", 0))
		"damage":
			return int(totals.get("damage_dealt", 0))
		"mastery":
			var best := MasteryApi.MASTERY_MIN
			for fighter_id: Variant in profile.fighters.keys():
				var fighter: Variant = profile.fighters[fighter_id]
				best = maxi(best, int(fighter.mastery))
			return best
		"fighters":
			if bool(profile.flags.get("debug_unlock_all", false)):
				return ProfileApi.ALL_FIGHTER_IDS.size()
			return profile.unlocked_fighters.size()
		"forms":
			if bool(profile.flags.get("debug_unlock_all", false)):
				return 999
			var total := 0
			for fighter_id: Variant in profile.unlocked_forms.keys():
				total += _unique_strings(profile.unlocked_forms[fighter_id]).size()
			return total
		"upgrades":
			var ranks := 0
			for fighter_id: Variant in profile.fighters.keys():
				var fighter: Variant = profile.fighters[fighter_id]
				for node_id: Variant in fighter.upgrade_ranks.keys():
					ranks += maxi(0, int(fighter.upgrade_ranks[node_id]))
			return ranks
	return 0


## Normalizes either spec vocabulary: TS (`target` string + `threshold`) or the
## Godot fighter JSON (`metric` + numeric `target`). Result: {target, threshold,
## reward_currency, reward_xp}; empty when the spec has no challenge.
static func _challenge_spec(spec: Dictionary) -> Dictionary:
	var raw: Variant = spec.get("challenge")
	if not (raw is Dictionary):
		return {}
	var source: Dictionary = raw
	var target := ""
	var threshold := 1
	var target_value: Variant = source.get("target", source.get("metric", ""))
	if typeof(target_value) == TYPE_STRING:
		target = _normalize_challenge_target(String(target_value))
		threshold = _clamp_int(source.get("threshold", source.get("target_value", 1)), 1, 1, 1000000)
	else:
		target = _normalize_challenge_target(String(source.get("metric", "")))
		threshold = _clamp_int(target_value, 1, 1, 1000000)
	if target.length() == 0:
		return {}
	return {
		"target": target,
		"threshold": threshold,
		"reward_currency": _clamp_int(source.get("rewardCurrency", source.get("reward_currency", 0)), 0, 0, 1000000),
		"reward_xp": _clamp_int(source.get("rewardXp", source.get("reward_xp", 0)), 0, 0, 1000000),
	}


static func _normalize_challenge_target(value: String) -> String:
	match value:
		"win", "wins":
			return "win"
		"ultimate", "ultimates":
			return "ultimate"
		"combo", "bestCombo", "best_combo":
			return "combo"
		"parry", "parries":
			return "parry"
		"form", "forms":
			return "form"
		"damage":
			return "damage"
	return ""


static func _resolve_spec(spec_or_id: Variant) -> Dictionary:
	if spec_or_id is Dictionary:
		return spec_or_id
	if typeof(spec_or_id) == TYPE_STRING:
		return get_fighter_spec(String(spec_or_id))
	return {}


static func _spec_forms(spec: Dictionary) -> Array:
	var forms: Variant = spec.get("forms", [])
	return forms if forms is Array else []


static func _form_aliases(form: Dictionary, index: int) -> Array[String]:
	var aliases: Array[String] = [MasteryApi.form_key(form, index)]
	var short := String(form.get("shortName", form.get("short_name", ""))).strip_edges()
	var long_name := String(form.get("name", "")).strip_edges()
	if short.length() > 0 and not aliases.has(short):
		aliases.append(short)
	if long_name.length() > 0 and not aliases.has(long_name):
		aliases.append(long_name)
	var fallback := "form-%d" % index
	if not aliases.has(fallback):
		aliases.append(fallback)
	return aliases


static func _field(source: Dictionary, snake_key: String, camel_key: String, fallback: Variant) -> Variant:
	if source.has(snake_key):
		return source[snake_key]
	if source.has(camel_key):
		return source[camel_key]
	return fallback


static func _summary_winner(summary: Dictionary) -> int:
	var value: Variant = summary.get("winner", -1)
	if value == null:
		return -1
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return int(value)
	return -1


static func _clamp_int(value: Variant, fallback: int, min_value: int, max_value: int) -> int:
	if typeof(value) == TYPE_INT:
		return clampi(value, min_value, max_value)
	if typeof(value) == TYPE_FLOAT:
		var number := float(value)
		if is_finite(number):
			return clampi(floori(number), min_value, max_value)
	return fallback


static func _form_key_list(value: Variant) -> Array:
	return value if value is Array else []


static func _unique_strings(value: Variant) -> Array[String]:
	var result: Array[String] = []
	if not (value is Array):
		return result
	for item: Variant in value:
		if typeof(item) != TYPE_STRING:
			continue
		var text := String(item).strip_edges()
		if text.length() > 0 and not result.has(text):
			result.append(text)
	return result
