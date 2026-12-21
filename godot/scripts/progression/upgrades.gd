class_name Upgrades
extends RefCounted
## Data-driven 6-node upgrade tree, tuned per archetype.
## Exact port of src/progression/Upgrades.ts: same base costs, mastery gates,
## prerequisites, per-rank effects and cost formula
## `round(baseCost * 1.4^rank * (1 + requiredMastery / 100))`.
##
## Upgrade nodes are Dictionaries in memory (snake_case). The profile only
## persists purchased ranks (`fighter.upgrade_ranks[node_id]`); the tree is
## rebuilt deterministically from the fighter archetype.

const MasteryApi := preload("res://scripts/progression/mastery.gd")

const UPGRADE_MAX_RANK := 5
const UPGRADE_COST_GROWTH := 1.4
const ARCHETYPE_DEFAULT := "balanced"

## All 25 roster ids mapped to their combat archetype (mirrors FIGHTER_ARCHETYPES).
const FIGHTER_ARCHETYPES := {
	"goku": "balanced",
	"vegeta": "rushdown",
	"broly": "grappler",
	"gohan": "balanced",
	"frieza": "zoner",
	"luffy": "rushdown",
	"zoro": "weapon",
	"sanji": "speed",
	"shanks": "weapon",
	"law": "trickster",
	"naruto": "balanced",
	"sasuke": "speed",
	"madara": "zoner",
	"kakashi": "trickster",
	"obito": "trickster",
	"jotaro": "stand",
	"dio": "stand",
	"giorno": "stand",
	"josuke": "stand",
	"diavolo": "stand",
	"ichigo": "speed",
	"aizen": "zoner",
	"kenpachi": "tank",
	"byakuya": "weapon",
	"yamamoto": "tank",
}

## Mirrors PlayerProfile.UPGRADE_NODE_IDS / STARTING_FIGHTERS so this module has
## no parse-time dependency on profile.gd (only the mastery stat normalizer).
const UPGRADE_NODE_IDS := [
	"energyEfficiency", "cooldown", "defense",
	"mobility", "comboCapacity", "specialPower",
]
const STARTING_FIGHTERS := ["goku", "luffy", "naruto", "jotaro", "ichigo"]

const NO_TUNING := {"cost": {}, "effect": {}, "mastery_offset": {}}

const ARCHETYPE_TUNING := {
	"balanced": NO_TUNING,
	"rushdown": {
		"cost": {"mobility": 0.8, "comboCapacity": 0.8, "defense": 1.2},
		"effect": {"mobility": 1.15, "defense": 0.9},
		"mastery_offset": {"mobility": -2, "comboCapacity": -3},
	},
	"zoner": {
		"cost": {"energyEfficiency": 0.8, "cooldown": 0.85},
		"effect": {"energyEfficiency": 1.2, "cooldown": 1.15},
		"mastery_offset": {"energyEfficiency": -2, "cooldown": -2},
	},
	"grappler": {
		"cost": {"defense": 0.8, "mobility": 1.2},
		"effect": {"defense": 1.2},
		"mastery_offset": {"defense": -2},
	},
	"weapon": {
		"cost": {"specialPower": 0.8, "cooldown": 0.95},
		"effect": {"specialPower": 1.15},
		"mastery_offset": {"specialPower": -3},
	},
	"stand": {
		"cost": {"specialPower": 0.8, "energyEfficiency": 1.1},
		"effect": {"specialPower": 1.2, "energyEfficiency": 1.1},
		"mastery_offset": {"specialPower": -3},
	},
	"tank": {
		"cost": {"defense": 0.75, "mobility": 1.15},
		"effect": {"defense": 1.3, "mobility": 0.9},
		"mastery_offset": {"defense": -4},
	},
	"speed": {
		"cost": {"mobility": 0.75, "comboCapacity": 0.9},
		"effect": {"mobility": 1.25},
		"mastery_offset": {"mobility": -3},
	},
	"trickster": {
		"cost": {"cooldown": 0.8, "mobility": 0.9},
		"effect": {"cooldown": 1.2, "mobility": 1.1},
		"mastery_offset": {"cooldown": -3},
	},
}

const NODE_TEMPLATES := [
	{
		"id": "energyEfficiency",
		"name": "Ki Flow",
		"description": "Lower the energy cost of every special.",
		"stat": "energyCost",
		"base_cost": 70,
		"mastery_required": 1,
		"prerequisites": [],
		"per_rank": 0.03,
	},
	{
		"id": "mobility",
		"name": "Footwork",
		"description": "Increase walk, run and air speed.",
		"stat": "mobility",
		"base_cost": 80,
		"mastery_required": 3,
		"prerequisites": [],
		"per_rank": 0.02,
	},
	{
		"id": "defense",
		"name": "Iron Guard",
		"description": "Reduce incoming damage.",
		"stat": "damageTaken",
		"base_cost": 100,
		"mastery_required": 5,
		"prerequisites": [{"node_id": "energyEfficiency", "rank": 1}],
		"per_rank": 0.03,
	},
	{
		"id": "cooldown",
		"name": "Quick Recover",
		"description": "Shorten special cooldowns.",
		"stat": "cooldown",
		"base_cost": 110,
		"mastery_required": 8,
		"prerequisites": [{"node_id": "energyEfficiency", "rank": 2}],
		"per_rank": 0.04,
	},
	{
		"id": "comboCapacity",
		"name": "Chain Extension",
		"description": "Add one hit of combo capacity per rank.",
		"stat": "comboCapacity",
		"base_cost": 130,
		"mastery_required": 12,
		"prerequisites": [{"node_id": "mobility", "rank": 2}],
		"per_rank": 1.0,
	},
	{
		"id": "specialPower",
		"name": "Signature Force",
		"description": "Increase special move damage.",
		"stat": "specialDamage",
		"base_cost": 150,
		"mastery_required": 18,
		"prerequisites": [{"node_id": "cooldown", "rank": 2}],
		"per_rank": 0.04,
	},
]

static var _tree_cache: Dictionary = {}


static func fighter_archetype(fighter_id: String) -> String:
	return String(FIGHTER_ARCHETYPES.get(fighter_id, ARCHETYPE_DEFAULT))


static func is_known_fighter(fighter_id: String) -> bool:
	return FIGHTER_ARCHETYPES.has(fighter_id)


## Deterministic, archetype-tuned tree. Cached per archetype.
static func build_upgrade_tree(archetype: String) -> Array:
	var tuning: Dictionary = ARCHETYPE_TUNING.get(archetype, NO_TUNING)
	var cost_tuning: Dictionary = tuning["cost"]
	var effect_tuning: Dictionary = tuning["effect"]
	var mastery_tuning: Dictionary = tuning["mastery_offset"]
	var nodes: Array = []
	for template: Dictionary in NODE_TEMPLATES:
		var node_id := String(template["id"])
		var prerequisites: Array = []
		for prerequisite: Dictionary in template["prerequisites"]:
			prerequisites.append({
				"node_id": String(prerequisite["node_id"]),
				"rank": int(prerequisite["rank"]),
			})
		nodes.append({
			"id": node_id,
			"name": String(template["name"]),
			"description": String(template["description"]),
			"stat": String(template["stat"]),
			"max_rank": UPGRADE_MAX_RANK,
			"base_cost": maxi(1, roundi(float(template["base_cost"]) * float(cost_tuning.get(node_id, 1.0)))),
			"cost_growth": UPGRADE_COST_GROWTH,
			"mastery_required": maxi(1, int(template["mastery_required"]) + int(mastery_tuning.get(node_id, 0))),
			"prerequisites": prerequisites,
			"per_rank": _round4(float(template["per_rank"]) * float(effect_tuning.get(node_id, 1.0))),
		})
	return nodes


static func get_upgrade_tree(archetype: String) -> Array:
	return _cached_tree(archetype).duplicate(true)


static func get_upgrade_tree_for_fighter(fighter_id: String) -> Array:
	return get_upgrade_tree(fighter_archetype(fighter_id))


## Empty Dictionary when the node id is unknown.
static func get_upgrade_node(fighter_id: String, node_id: String) -> Dictionary:
	for node: Dictionary in _cached_tree(fighter_archetype(fighter_id)):
		if String(node["id"]) == node_id:
			return node.duplicate(true)
	return {}


static func get_upgrade_rank(profile: Variant, fighter_id: String, node_id: String) -> int:
	var node := get_upgrade_node(fighter_id, node_id)
	if node.is_empty():
		return 0
	var max_rank := int(node["max_rank"])
	var raw := 0
	if profile != null:
		var fighter: Variant = profile.fighters.get(fighter_id)
		if fighter != null and fighter.upgrade_ranks is Dictionary:
			raw = int(fighter.upgrade_ranks.get(node_id, 0))
	return clampi(raw, 0, max_rank)


static func required_mastery_for(node: Dictionary, next_rank: int) -> int:
	return mini(80, int(node.get("mastery_required", 1)) + maxi(0, next_rank) * 3)


static func upgrade_cost(node: Dictionary, current_rank: int) -> int:
	var max_rank := int(node.get("max_rank", UPGRADE_MAX_RANK))
	var rank := clampi(current_rank, 0, max_rank)
	if rank >= max_rank:
		return 0
	var mastery := required_mastery_for(node, rank)
	var growth := float(node.get("cost_growth", UPGRADE_COST_GROWTH))
	return maxi(1, roundi(float(node.get("base_cost", 1)) * pow(growth, float(rank)) * (1.0 + float(mastery) / 100.0)))


static func empty_upgrade_ranks() -> Dictionary:
	var ranks := {}
	for node_id: Variant in UPGRADE_NODE_IDS:
		ranks[String(node_id)] = 0
	return ranks


static func create_empty_upgrade_effects() -> Dictionary:
	return {
		"energy_cost_multiplier": 1.0,
		"cooldown_multiplier": 1.0,
		"damage_taken_multiplier": 1.0,
		"max_health_multiplier": 1.0,
		"mobility_multiplier": 1.0,
		"combo_capacity_bonus": 0,
		"special_damage_multiplier": 1.0,
		"ranks": empty_upgrade_ranks(),
		"total_ranks": 0,
	}


static func get_upgrade_effects(profile: Variant, fighter_id: String, archetype: String = "") -> Dictionary:
	var tree := _cached_tree(archetype if archetype.length() > 0 else fighter_archetype(fighter_id))
	var fighter: Variant = null
	if profile != null:
		fighter = profile.fighters.get(fighter_id)
	var ranks := empty_upgrade_ranks()
	var energy_reduction := 0.0
	var cooldown_reduction := 0.0
	var defense_reduction := 0.0
	var mobility_bonus := 0.0
	var combo_bonus := 0.0
	var special_bonus := 0.0
	var total_ranks := 0
	for node: Dictionary in tree:
		var node_id := String(node["id"])
		var max_rank := int(node["max_rank"])
		var raw := 0
		if fighter != null and fighter.upgrade_ranks is Dictionary:
			raw = int(fighter.upgrade_ranks.get(node_id, 0))
		var rank := clampi(raw, 0, max_rank)
		ranks[node_id] = rank
		total_ranks += rank
		var amount := float(node["per_rank"]) * float(rank)
		match String(node["stat"]):
			"energyCost":
				energy_reduction += amount
			"cooldown":
				cooldown_reduction += amount
			"damageTaken":
				defense_reduction += amount
			"mobility":
				mobility_bonus += amount
			"comboCapacity":
				combo_bonus += amount
			"specialDamage":
				special_bonus += amount

	var damage_taken := _clamp_multiplier(1.0 - defense_reduction, 0.55, 1.0)
	return {
		"energy_cost_multiplier": _clamp_multiplier(1.0 - energy_reduction, 0.55, 1.0),
		"cooldown_multiplier": _clamp_multiplier(1.0 - cooldown_reduction, 0.55, 1.0),
		"damage_taken_multiplier": damage_taken,
		"max_health_multiplier": 1.0 / damage_taken,
		"mobility_multiplier": _clamp_multiplier(1.0 + mobility_bonus, 1.0, 1.35),
		"combo_capacity_bonus": mini(UPGRADE_MAX_RANK, maxi(0, roundi(combo_bonus))),
		"special_damage_multiplier": _clamp_multiplier(1.0 + special_bonus, 1.0, 1.5),
		"ranks": ranks,
		"total_ranks": total_ranks,
	}


## Result envelope: {ok, reason, cost, rank, next_rank, max_rank, required_mastery}.
## `reason` is "" when the purchase is allowed.
static func can_purchase(profile: Variant, fighter_id: String, node_id: String) -> Dictionary:
	if not is_known_fighter(fighter_id):
		return _blocked("unknown-fighter")
	if profile == null:
		return _blocked("unknown-fighter")
	var fighter: Variant = profile.fighters.get(fighter_id)
	if not bool(profile.flags.get("debug_unlock_all", false)) and not profile.unlocked_fighters.has(fighter_id):
		return _blocked("fighter-locked")
	var node := get_upgrade_node(fighter_id, node_id)
	if node.is_empty():
		return _blocked("unknown-node")

	var max_rank := int(node["max_rank"])
	var raw_rank := 0
	if fighter != null and fighter.upgrade_ranks is Dictionary:
		raw_rank = int(fighter.upgrade_ranks.get(node_id, 0))
	var rank := clampi(raw_rank, 0, max_rank)
	if rank >= max_rank:
		return _blocked("max-rank", {
			"rank": rank,
			"next_rank": max_rank,
			"max_rank": max_rank,
		})

	var cost := upgrade_cost(node, rank)
	var required_mastery := required_mastery_for(node, rank)
	var base := {
		"rank": rank,
		"next_rank": rank + 1,
		"max_rank": max_rank,
		"cost": cost,
		"required_mastery": required_mastery,
	}
	var mastery := 1
	if fighter != null:
		mastery = int(fighter.mastery)
	if mastery < required_mastery:
		return _blocked("mastery", base)
	for prerequisite: Dictionary in node["prerequisites"]:
		var owned := 0
		if fighter != null and fighter.upgrade_ranks is Dictionary:
			owned = int(fighter.upgrade_ranks.get(String(prerequisite["node_id"]), 0))
		if owned < int(prerequisite["rank"]):
			return _blocked("prerequisite", base)
	if int(profile.currency) < cost:
		return _blocked("currency", base)

	var result := base.duplicate(true)
	result["ok"] = true
	result["reason"] = ""
	return result


## Pure-ish purchase: returns false and leaves the profile untouched on failure.
static func purchase_upgrade(profile: Variant, fighter_id: String, node_id: String) -> bool:
	var check := can_purchase(profile, fighter_id, node_id)
	if not bool(check["ok"]):
		return false
	var fighter: Variant = profile.fighters.get(fighter_id)
	if fighter == null:
		return false
	var rank := int(check["next_rank"])
	var cost := int(check["cost"])
	fighter.upgrade_ranks[node_id] = rank
	profile.currency = maxi(0, int(profile.currency) - cost)
	profile.totals["currency_spent"] = int(profile.totals.get("currency_spent", 0)) + cost
	return true


static func get_upgrade_states(profile: Variant, fighter_id: String) -> Array:
	var states: Array = []
	for node: Dictionary in _cached_tree(fighter_archetype(fighter_id)):
		var node_id := String(node["id"])
		var max_rank := int(node["max_rank"])
		var rank := get_upgrade_rank(profile, fighter_id, node_id)
		var maxed := rank >= max_rank
		var check := can_purchase(profile, fighter_id, node_id)
		states.append({
			"node": node.duplicate(true),
			"rank": rank,
			"next_cost": -1 if maxed else upgrade_cost(node, rank),
			"required_mastery": -1 if maxed else required_mastery_for(node, rank),
			"can_purchase": bool(check["ok"]),
			"maxed": maxed,
			"reason": String(check["reason"]),
		})
	return states


## Fighter ownership gate that also honours the starting roster. `can_purchase`
## compares against `unlocked_fighters` directly (TS parity); menus should use
## this helper so a partial profile never blocks starter upgrades.
static func is_fighter_owned_for_upgrades(profile: Variant, fighter_id: String) -> bool:
	if profile == null:
		return false
	if bool(profile.flags.get("debug_unlock_all", false)):
		return true
	if STARTING_FIGHTERS.has(fighter_id):
		return true
	return profile.unlocked_fighters.has(fighter_id)


## Simple stat-folding path: defense becomes max health, mobility becomes
## walk/run/air speed. Special power, energy cost, cooldown and combo capacity
## stay live multipliers in `get_upgrade_effects` because they are move-specific.
static func apply_upgrade_effects(base: Dictionary, effects: Dictionary) -> Dictionary:
	var stats := MasteryApi.normalize_fighter_stats(base)
	var max_health_multiplier := _clamp_multiplier(float(effects.get("max_health_multiplier", 1.0)), 1.0, 2.0)
	var mobility_multiplier := _clamp_multiplier(float(effects.get("mobility_multiplier", 1.0)), 1.0, 2.0)
	stats["maxHealth"] = float(stats["maxHealth"]) * max_health_multiplier
	stats["walkSpeed"] = float(stats["walkSpeed"]) * mobility_multiplier
	stats["runSpeed"] = float(stats["runSpeed"]) * mobility_multiplier
	stats["airSpeed"] = float(stats["airSpeed"]) * mobility_multiplier
	return MasteryApi.normalize_fighter_stats(stats)


static func _cached_tree(archetype: String) -> Array:
	var key := archetype if ARCHETYPE_TUNING.has(archetype) else ARCHETYPE_DEFAULT
	if not _tree_cache.has(key):
		_tree_cache[key] = build_upgrade_tree(key)
	return _tree_cache[key]


static func _blocked(reason: String, extra: Dictionary = {}) -> Dictionary:
	var result := {
		"ok": false,
		"reason": reason,
		"cost": 0,
		"rank": 0,
		"next_rank": 0,
		"max_rank": UPGRADE_MAX_RANK,
		"required_mastery": 0,
	}
	for key: Variant in extra.keys():
		result[key] = extra[key]
	return result


static func _clamp_multiplier(value: float, min_value: float, max_value: float) -> float:
	if not is_finite(value):
		return 1.0
	return clampf(value, min_value, max_value)


static func _round4(value: float) -> float:
	return float(roundi(value * 10000.0)) / 10000.0

