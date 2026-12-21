class_name AiProfiles
extends RefCounted
## Difficulty table for the adaptive CPU — exact port of DIFFICULTY_PROFILES in
## src/ai/AdaptiveAI.ts. Values are data, not tuning knobs: changing one changes
## the CPU's identity, so keep them in lockstep with the TS source.
##
## Rows are Dictionaries so a test/boss instance can be spawned with
## `AiProfiles.with_overrides("ace", {"mistake_rate": 0.0})` without mutating the
## shared table (the TS code used `Partial<AIProfile>` overrides the same way).
##
## Units:
## - reaction_ticks / reaction_jitter: simulation ticks of delayed perception
## - *_chance / *_rate / aggression / defensive_bias / adaptation /
##   wakeup_discipline: 0..1 probabilities

const ORDER: Array = ["rookie", "standard", "ace", "limit"]

const ROWS := {
	"rookie": {
		"label": "Rookie",
		"reaction_ticks": 28,
		"reaction_jitter": 7,
		"mistake_rate": 0.2,
		"parry_chance": 0.08,
		"block_chance": 0.5,
		"anti_air_chance": 0.38,
		"whiff_punish_chance": 0.34,
		"combo_chance": 0.48,
		"special_chance": 0.2,
		"projectile_chance": 0.3,
		"charge_chance": 0.3,
		"transform_chance": 0.3,
		"ultimate_chance": 0.45,
		"aggression": 0.42,
		"defensive_bias": 0.35,
		"adaptation": 0.5,
		"wakeup_discipline": 0.3,
	},
	"standard": {
		"label": "Standard",
		"reaction_ticks": 19,
		"reaction_jitter": 5,
		"mistake_rate": 0.1,
		"parry_chance": 0.26,
		"block_chance": 0.68,
		"anti_air_chance": 0.62,
		"whiff_punish_chance": 0.58,
		"combo_chance": 0.72,
		"special_chance": 0.38,
		"projectile_chance": 0.48,
		"charge_chance": 0.55,
		"transform_chance": 0.65,
		"ultimate_chance": 0.75,
		"aggression": 0.58,
		"defensive_bias": 0.55,
		"adaptation": 0.7,
		"wakeup_discipline": 0.62,
	},
	"ace": {
		"label": "Ace",
		"reaction_ticks": 11,
		"reaction_jitter": 3,
		"mistake_rate": 0.04,
		"parry_chance": 0.52,
		"block_chance": 0.84,
		"anti_air_chance": 0.84,
		"whiff_punish_chance": 0.82,
		"combo_chance": 0.9,
		"special_chance": 0.55,
		"projectile_chance": 0.62,
		"charge_chance": 0.78,
		"transform_chance": 0.85,
		"ultimate_chance": 0.92,
		"aggression": 0.72,
		"defensive_bias": 0.75,
		"adaptation": 0.85,
		"wakeup_discipline": 0.84,
	},
	"limit": {
		"label": "Limit",
		"reaction_ticks": 7,
		"reaction_jitter": 2,
		"mistake_rate": 0.012,
		"parry_chance": 0.74,
		"block_chance": 0.94,
		"anti_air_chance": 0.96,
		"whiff_punish_chance": 0.95,
		"combo_chance": 0.98,
		"special_chance": 0.7,
		"projectile_chance": 0.78,
		"charge_chance": 0.92,
		"transform_chance": 0.97,
		"ultimate_chance": 0.99,
		"aggression": 0.86,
		"defensive_bias": 0.9,
		"adaptation": 0.95,
		"wakeup_discipline": 0.95,
	},
}


## True when `difficulty` names a real row (unknown names fall back to standard).
static func has_profile(difficulty: String) -> bool:
	return ROWS.has(difficulty)


static func names() -> Array:
	return ORDER.duplicate()


## Fresh copy so callers can tweak a single instance without poisoning the table.
static func get_profile(difficulty: String) -> Dictionary:
	var key := difficulty if ROWS.has(difficulty) else "standard"
	var row: Dictionary = ROWS[key]
	return row.duplicate(true)


## Profile with named overrides applied (unknown keys are ignored by the copy).
static func with_overrides(difficulty: String, overrides: Dictionary) -> Dictionary:
	var profile := get_profile(difficulty)
	for key in overrides.keys():
		if profile.has(key):
			profile[key] = overrides[key]
	return profile


## Ordered best-to-worst reaction speed, used by tests/HUD readback.
static func ordered_by_reaction() -> Array:
	var out: Array = []
	for key in ORDER:
		out.append([key, int(ROWS[key]["reaction_ticks"])])
	out.sort_custom(func(a: Array, b: Array) -> bool: return int(a[1]) < int(b[1]))
	return out
