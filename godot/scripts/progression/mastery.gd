class_name Mastery
extends RefCounted
## Per-fighter XP curve, mastery ranks, form gates and mastery stat baselines.
## Exact port of src/progression/Mastery.ts — the numbers are verified balance
## data (29,205 XP to reach mastery 100) and must not drift.
##
## Fighter records are passed untyped on purpose: `PlayerProfile.FighterProgress`
## lives in profile.gd and profile.gd already preloads this module for the XP
## curve. Typing the parameter here would create a parse-time cycle; every
## function only touches `.xp` / `.mastery`, which is documented in profile.gd.

const XP_BASE := 50
const XP_STEP := 5
const MASTERY_MIN := 1
const MASTERY_MAX := 100
## total_xp_for_mastery(100); kept as a constant so it is compile-time usable.
const TOTAL_XP_TO_MASTERY_MAX := 29205

const MASTERY_RANKS := [
	{"id": "initiate", "label": "Initiate", "min": 1, "color": "#9ca3af"},
	{"id": "adept", "label": "Adept", "min": 10, "color": "#60a5fa"},
	{"id": "elite", "label": "Elite", "min": 25, "color": "#a78bfa"},
	{"id": "master", "label": "Master", "min": 50, "color": "#f59e0b"},
	{"id": "limit", "label": "Limit", "min": 75, "color": "#fb7185"},
	{"id": "limit-break", "label": "Limit Break", "min": 100, "color": "#facc15"},
]


static func clamp_mastery(value: float) -> int:
	if not is_finite(value):
		return MASTERY_MIN
	return mini(MASTERY_MAX, maxi(MASTERY_MIN, floori(value)))


## XP required to advance from `mastery_level` to `mastery_level + 1`; 0 at cap.
static func xp_to_next(mastery_level: int) -> int:
	var level := clamp_mastery(float(mastery_level))
	if level >= MASTERY_MAX:
		return 0
	return XP_BASE + XP_STEP * (level - 1)


## Total lifetime XP required to be exactly at `mastery_level` (level 1 = 0).
static func total_xp_for_mastery(mastery_level: int) -> int:
	var level := clamp_mastery(float(mastery_level))
	var completed := level - 1
	return XP_BASE * completed + (XP_STEP * completed * (completed - 1)) / 2


## Highest reachable mastery for a lifetime XP amount, capped at 100.
static func mastery_from_total_xp(total_xp: int) -> int:
	if total_xp <= 0:
		return MASTERY_MIN
	var level := MASTERY_MIN
	var remaining := total_xp
	while level < MASTERY_MAX:
		var needed := xp_to_next(level)
		if needed <= 0 or remaining < needed:
			break
		remaining -= needed
		level += 1
	return level


static func xp_into_mastery(total_xp: int) -> int:
	var safe := maxi(0, total_xp)
	var level := mastery_from_total_xp(safe)
	return mini(safe, TOTAL_XP_TO_MASTERY_MAX) - total_xp_for_mastery(level)


static func get_mastery_progress(fighter: Variant) -> Dictionary:
	var mastery := clamp_mastery(float(_fighter_mastery(fighter)))
	var xp := mini(TOTAL_XP_TO_MASTERY_MAX, maxi(0, _fighter_xp(fighter)))
	var into := xp_into_mastery(xp)
	var next := xp_to_next(mastery)
	var ratio := 1.0 if next == 0 else clampf(float(into) / float(next), 0.0, 1.0)
	return {
		"mastery": mastery,
		"xp": xp,
		"xp_into_mastery": into,
		"xp_to_next": next,
		"ratio": ratio,
		"mastered": mastery >= MASTERY_MAX,
	}


static func xp_to_next_for(fighter: Variant) -> int:
	return xp_to_next(_fighter_mastery(fighter))


## Mutates `fighter` with earned XP and returns the exact gain. XP is stored as
## lifetime progress, so a drifted cached mastery is repaired deterministically
## from XP here (same repair as the TS implementation).
static func apply_xp(fighter: Variant, amount: int) -> Dictionary:
	if fighter == null:
		return {
			"xp_requested": 0,
			"xp_applied": 0,
			"mastery_before": MASTERY_MIN,
			"mastery_after": MASTERY_MIN,
			"levels_gained": 0,
			"leveled_up": false,
			"xp_into_mastery": 0,
			"xp_to_next": xp_to_next(MASTERY_MIN),
			"mastered": false,
			"applied": 0,
			"level": MASTERY_MIN,
			"bar": 0.0,
		}
	var requested := maxi(0, amount)
	var xp_before := mini(TOTAL_XP_TO_MASTERY_MAX, maxi(0, _fighter_xp(fighter)))
	var mastery_before := maxi(clamp_mastery(float(_fighter_mastery(fighter))), mastery_from_total_xp(xp_before))
	var synced_xp := maxi(xp_before, total_xp_for_mastery(mastery_before))
	var capped_xp := mini(TOTAL_XP_TO_MASTERY_MAX, synced_xp + requested)
	var mastery_after := mastery_from_total_xp(capped_xp)
	var next := xp_to_next(mastery_after)
	var into := xp_into_mastery(capped_xp)

	fighter.xp = capped_xp
	fighter.mastery = mastery_after

	return {
		"xp_requested": requested,
		"xp_applied": capped_xp - synced_xp,
		"mastery_before": mastery_before,
		"mastery_after": mastery_after,
		"levels_gained": maxi(0, mastery_after - mastery_before),
		"leveled_up": mastery_after > mastery_before,
		"xp_into_mastery": into,
		"xp_to_next": next,
		"mastered": mastery_after >= MASTERY_MAX,
		# Short aliases used by the results screen copy.
		"applied": capped_xp - synced_xp,
		"level": mastery_after,
		"bar": 1.0 if next == 0 else clampf(float(into) / float(next), 0.0, 1.0),
	}


## Sets mastery directly for debug/tests and keeps lifetime XP consistent.
static func set_mastery(fighter: Variant, mastery_level: int) -> void:
	if fighter == null:
		return
	var level := clamp_mastery(float(mastery_level))
	fighter.xp = total_xp_for_mastery(level)
	fighter.mastery = level


static func get_mastery_rank(mastery_level: int) -> Dictionary:
	var level := clamp_mastery(float(mastery_level))
	var rank: Dictionary = MASTERY_RANKS[0]
	for candidate: Dictionary in MASTERY_RANKS:
		if level >= int(candidate["min"]):
			rank = candidate
	return rank


static func mastery_ranks() -> Array:
	return MASTERY_RANKS.duplicate(true)


## Stable per-fighter form key: trimmed shortName, then name, then form-<index>.
## Renaming a form requires a profile migration.
static func form_key(form: Dictionary, index: int) -> String:
	var short := String(form.get("shortName", form.get("short_name", ""))).strip_edges()
	if short.length() > 0:
		return short
	var long_name := String(form.get("name", "")).strip_edges()
	return long_name if long_name.length() > 0 else "form-%d" % index


static func form_mastery_checks(fighter: Variant, forms: Array) -> Array:
	var mastery := clamp_mastery(float(_fighter_mastery(fighter)))
	var checks: Array = []
	for index in forms.size():
		var form: Dictionary = forms[index]
		var required := clamp_mastery(float(int(form.get("unlockMastery", form.get("unlock_mastery", 1)))))
		checks.append({
			"form": form,
			"index": index,
			"key": form_key(form, index),
			"required_mastery": required,
			"mastery": mastery,
			"mastered": mastery >= required,
		})
	return checks


static func is_form_mastery_ready(fighter: Variant, form: Dictionary) -> bool:
	var required := clamp_mastery(float(int(form.get("unlockMastery", form.get("unlock_mastery", 1)))))
	return clamp_mastery(float(_fighter_mastery(fighter))) >= required


static func ready_form_indices(fighter: Variant, forms: Array) -> Array:
	var indices: Array = []
	for check: Dictionary in form_mastery_checks(fighter, forms):
		if bool(check["mastered"]):
			indices.append(int(check["index"]))
	return indices


## Small capped baseline so long-term play feels rewarding without overshadowing
## upgrades: +4% health, +2% damage, +2% meter gain at mastery 100.
static func mastery_stat_bonuses(mastery_level: int) -> Dictionary:
	var level := clamp_mastery(float(mastery_level))
	var t := float(level - MASTERY_MIN) / float(MASTERY_MAX - MASTERY_MIN)
	return {
		"max_health_multiplier": 1.0 + 0.04 * t,
		"damage_multiplier": 1.0 + 0.02 * t,
		"meter_gain_multiplier": 1.0 + 0.02 * t,
	}


static func normalize_stat(value: Variant, fallback: float, min_value: float, max_value: float) -> float:
	var number := fallback
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		var raw := float(value)
		if is_finite(raw):
			number = raw
	return clampf(number, min_value, max_value)


## Battle stat record used by combat/HUD. The Godot fighter JSON uses
## `jumpSpeed`; the TS build calls it `jumpVelocity`, so both are accepted and
## the canonical output key is `jumpSpeed`. Unknown keys pass through untouched.
static func normalize_fighter_stats(stats: Dictionary) -> Dictionary:
	var out := stats.duplicate(true)
	out["maxHealth"] = roundi(normalize_stat(stats.get("maxHealth", 1000.0), 1000.0, 1.0, 1000000.0))
	out["walkSpeed"] = normalize_stat(stats.get("walkSpeed", 6.0), 6.0, 0.0, 100.0)
	out["runSpeed"] = normalize_stat(stats.get("runSpeed", 7.0), 7.0, 0.0, 100.0)
	out["airSpeed"] = normalize_stat(stats.get("airSpeed", 6.0), 6.0, 0.0, 100.0)
	var jump: Variant = stats.get("jumpSpeed", stats.get("jumpVelocity", 11.0))
	out["jumpSpeed"] = normalize_stat(jump, 11.0, 0.0, 100.0)
	out["weight"] = normalize_stat(stats.get("weight", 1.0), 1.0, 0.1, 10.0)
	out["damageMultiplier"] = normalize_stat(stats.get("damageMultiplier", 1.0), 1.0, 0.1, 5.0)
	out["meterGainMultiplier"] = normalize_stat(stats.get("meterGainMultiplier", 1.0), 1.0, 0.0, 5.0)
	return out


static func apply_mastery_stats(base: Dictionary, mastery_level: int) -> Dictionary:
	var bonuses := mastery_stat_bonuses(mastery_level)
	var normalized := normalize_fighter_stats(base)
	normalized["maxHealth"] = float(normalized["maxHealth"]) * float(bonuses["max_health_multiplier"])
	normalized["damageMultiplier"] = float(normalized["damageMultiplier"]) * float(bonuses["damage_multiplier"])
	normalized["meterGainMultiplier"] = float(normalized["meterGainMultiplier"]) * float(bonuses["meter_gain_multiplier"])
	return normalize_fighter_stats(normalized)


static func _fighter_xp(fighter: Variant) -> int:
	if fighter == null:
		return 0
	var value: Variant = fighter.get("xp")
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return floori(float(value))
	return 0


static func _fighter_mastery(fighter: Variant) -> int:
	if fighter == null:
		return MASTERY_MIN
	var value: Variant = fighter.get("mastery")
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return floori(float(value))
	return MASTERY_MIN
