class_name FighterSim
extends RefCounted
## Per-fighter deterministic state machine — port of src/fighters/FighterSim.ts.
##
## The single source of truth is `state`, a plain Dictionary carrying every key
## from godot/CONTRACTS.md ("Shared conventions"). Battle (W3), AI (W9), HUD
## (W11) and views read that dictionary directly; the typed properties below are
## only convenience accessors backed by the same keys, so writing either
## `fighter.meter = 50.0` or `fighter.state["meter"] = 50.0` is equivalent.
##
## `energy` mirrors `meter` (the TS build has one resource); every meter write
## refreshes both keys. `airborne`, `grounded`, `crouching`, `blocking`,
## `knockdown_ticks`, `move_id` and `max_health` are derived and rewritten at the
## end of every public mutation (`_sync_derived`).
##
## Determinism: combat advances one integer tick per `simulate` call, never
## reads wall-clock time and never consumes the Rng (the TS sim takes one for
## constructor parity only). No randi()/randf() appear in this file.

# --------------------------------------------------------------------------- #
# Constants (mirror src/core/constants.ts; SimConst carries only the subset)
# --------------------------------------------------------------------------- #

const MAX_HEALTH := 1000.0
const MAX_METER := 100.0
const INPUT_BUFFER_TICKS := 9

const GUARD_MAX := 100.0
const GUARD_REGEN_PER_TICK := 0.22
const METER_ON_BLOCK := 2.2
const METER_ON_TAKE_HIT := 3.0
const METER_ON_PARRY := 16.0
const CHARGE_PER_TICK := 0.34

const TRANSFORM_METER_COST := SimConst.Fight.TRANSFORM_METER_COST
## Uniform transform wind-up shared by the whole roster.
const TRANSFORM_TICKS := 64

const ULTIMATE_COST := SimConst.Fight.ULTIMATE_COST
const ULTIMATE_COOLDOWN := SimConst.Fight.ULTIMATE_COOLDOWN

const GRAVITY := -34.0
const DEFAULT_JUMP_VELOCITY := 11.2
const DOUBLE_JUMP_VELOCITY := 9.8
const CROUCH_SPEED := 2.4
const DASH_SPEED := 15.5
const DASH_TICKS_GROUND := 12
const DASH_TICKS_AIR := 10
const DASH_COOLDOWN_TICKS := 16

## Held-direction deadzone for FORWARD/DOWN chain variants (MoveTypes.MOVE_TICKS).
const DIRECTION_TOLERANCE := 0.2

const GUARD_REGEN_DELAY_HIT := 90
const GUARD_REGEN_DELAY_BLOCK := 60
const BLOCK_BREAK_GUARD := 30.0
const BLOCK_BREAK_HITSTUN := 58
const PARRY_STUN_DEFAULT := 28

## Depth lane half-extents (src/core/constants.ts ARENA.minZ/maxZ; SimConst omits them).
const ARENA_MIN_Z := -2.6
const ARENA_MAX_Z := 2.6

const FACING_LOCK_STATES := ["attack", "hitstun", "launched", "knockdown", "dash", "cinematic", "ko"]
const LOCKED_STATES := ["hitstun", "launched", "knockdown", "transform", "cinematic", "ko", "intro", "win"]
const FULLY_ACTIONABLE_STATES := ["idle", "run", "crouch", "air", "charge"]

const SPECIAL_BITS := [
	SimConst.BTN.SPECIAL1,
	SimConst.BTN.SPECIAL2,
	SimConst.BTN.SPECIAL3,
	SimConst.BTN.SPECIAL4,
]
const SPECIAL_MASK := SimConst.BTN.SPECIAL1 | SimConst.BTN.SPECIAL2 | SimConst.BTN.SPECIAL3 | SimConst.BTN.SPECIAL4
const ATTACK_MASK := SimConst.BTN.LIGHT | SimConst.BTN.HEAVY

const DEFAULT_MODIFIERS := {
	"energy_cost_multiplier": 1.0,
	"cooldown_multiplier": 1.0,
	"defense_multiplier": 1.0,
	"mobility_multiplier": 1.0,
	"special_power_multiplier": 1.0,
	"meter_gain_multiplier": 1.0,
	"combo_capacity": 0,
}

## Contract keys — test/state-hashing code can iterate this instead of guessing.
const STATE_KEYS := [
	"x", "y", "z", "vx", "vy", "vz", "facing", "state", "state_age",
	"move_id", "move_tick", "health", "max_health", "meter", "energy",
	"combo_hits", "airborne", "grounded", "crouching", "blocking",
	"transform_ticks_left", "form_index", "hitstun_ticks", "knockdown_ticks",
	"invuln_ticks", "rounds_won",
]

# --------------------------------------------------------------------------- #
# Identity / data
# --------------------------------------------------------------------------- #

var index: int = 0
var definition: Dictionary = {}
var stats: Dictionary = {}
var meta: Dictionary = {}
var rng: Rng = null

## Authoritative per-fighter state (CONTRACTS.md keys, byte-for-byte).
var state: Dictionary = {}

# --------------------------------------------------------------------------- #
# Non-contract internals (TS FighterSim fields not mirrored into `state`)
# --------------------------------------------------------------------------- #

var prev_x: float = 0.0
var prev_y: float = 0.0
var prev_z: float = 0.0

var state_ticks: int = 0
var move: Dictionary = {}
var used_hits: Dictionary = {}
var counter_used: bool = false

var cooldowns: Dictionary = {}
var ultimate_cooldown: int = 0
var transformed: bool = false
var transform_stacks: int = 0
var available_forms: int = 0
var pending_form_index: int = 0
var form_overrides: Dictionary = {}

var modifiers: Dictionary = DEFAULT_MODIFIERS.duplicate(true)
var parry_cooldown: int = 0
var block_ticks: int = 0
var guard: float = GUARD_MAX
var guard_regen_delay: int = 0

var air_jump_used: bool = false
var air_dash_used: bool = false
var dash_ticks: int = 0
var dash_cooldown_ticks: int = 0

var blockstun_ticks: int = 0
var recovery_ticks: int = 0

var combo_damage: float = 0.0
var combo_timer: int = 0
var max_combo_this_round: int = 0

var buffered_press: int = 0
var buffer_timer: int = 0
var held: int = 0
var axis_x: float = 0.0
var axis_y: float = 0.0
var last_input: Dictionary = {}
var events: Array = []
var charge_sound_tick: int = 0
var just_landed: bool = false
var ko_at_tick: int = -1

var _moves: Dictionary = {}
var _normal_set: Dictionary = {}
var _specials: Array = []
var _ultimate_id: String = ""
var _forms: Array = []

# --------------------------------------------------------------------------- #
# Typed accessors backed by `state`
# --------------------------------------------------------------------------- #

var x: float:
	get:
		return float(state.get("x", 0.0))
	set(value):
		state["x"] = value

var y: float:
	get:
		return float(state.get("y", 0.0))
	set(value):
		state["y"] = value

var z: float:
	get:
		return float(state.get("z", 0.0))
	set(value):
		state["z"] = value

var vx: float:
	get:
		return float(state.get("vx", 0.0))
	set(value):
		state["vx"] = value

var vy: float:
	get:
		return float(state.get("vy", 0.0))
	set(value):
		state["vy"] = value

var vz: float:
	get:
		return float(state.get("vz", 0.0))
	set(value):
		state["vz"] = value

var facing: int:
	get:
		return int(state.get("facing", 1))
	set(value):
		state["facing"] = 1 if value >= 0 else -1

var health: float:
	get:
		return float(state.get("health", 0.0))
	set(value):
		state["health"] = value

var max_health: float:
	get:
		return float(stats.get("max_health", MAX_HEALTH))

var meter: float:
	get:
		return float(state.get("meter", 0.0))
	set(value):
		state["meter"] = value
		state["energy"] = value

## Aliased to meter — the TS build exposes one resource under both names.
var energy: float:
	get:
		return float(state.get("meter", 0.0))
	set(value):
		meter = value

var combo_hits: int:
	get:
		return int(state.get("combo_hits", 0))
	set(value):
		state["combo_hits"] = value

var state_name: String:
	get:
		return str(state.get("state", "idle"))
	set(value):
		state["state"] = value

var state_age: int:
	get:
		return int(state.get("state_age", 0))
	set(value):
		state["state_age"] = value

var move_tick: int:
	get:
		return int(state.get("move_tick", 0))
	set(value):
		state["move_tick"] = value

var move_id: String:
	get:
		return str(move.get("id", ""))

var form_index: int:
	get:
		return int(state.get("form_index", 0))
	set(value):
		state["form_index"] = value

var transform_ticks_left: int:
	get:
		return int(state.get("transform_ticks_left", 0))
	set(value):
		state["transform_ticks_left"] = value

## Alias used by tests/HUD from the TS name `transformTicks`.
var transform_ticks: int:
	get:
		return transform_ticks_left

var hitstun_ticks: int:
	get:
		return int(state.get("hitstun_ticks", 0))
	set(value):
		state["hitstun_ticks"] = value

var invuln_ticks: int:
	get:
		return int(state.get("invuln_ticks", 0))
	set(value):
		state["invuln_ticks"] = value

var rounds_won: int:
	get:
		return int(state.get("rounds_won", 0))
	set(value):
		state["rounds_won"] = value

## Remaining knockdown ticks; derived from state_ticks (TS used stateTicks >= 44).
var knockdown_ticks: int:
	get:
		if state_name != "knockdown":
			return 0
		return maxi(0, SimConst.Fight.WAKEUP_TICKS - state_ticks)

var airborne: bool:
	get:
		return y > 0.02 or state_name == "air" or state_name == "launched"

var grounded: bool:
	get:
		return y <= 0.001

var crouching: bool:
	get:
		return state_name == "crouch" or (state_name == "block" and (held & SimConst.BTN.DOWN) != 0)

var blocking: bool:
	get:
		return state_name == "block"

var in_block_state: bool:
	get:
		return state_name == "block"

var health_ratio: float:
	get:
		return clampf(health / maxf(1.0, max_health), 0.0, 1.0)

var meter_ratio: float:
	get:
		return clampf(meter / MAX_METER, 0.0, 1.0)

var actionable: bool:
	get:
		return not LOCKED_STATES.has(state_name) and state_name != "dash"

var fully_actionable: bool:
	get:
		return FULLY_ACTIONABLE_STATES.has(state_name)

var can_parry: bool:
	get:
		return state_name == "block" and block_ticks <= SimConst.Fight.PARRY_WINDOW_TICKS and parry_cooldown <= 0 and grounded

var invulnerable: bool:
	get:
		if invuln_ticks > 0:
			return true
		if move.is_empty():
			return false
		var window: Array = move.get("invuln", [])
		if window.size() < 2:
			return false
		return move_tick >= int(window[0]) and move_tick <= int(window[1])

var counter_active: bool:
	get:
		if move.is_empty() or counter_used:
			return false
		var window: Array = move.get("counter_window", [])
		if window.size() < 2:
			return false
		return move_tick >= int(window[0]) and move_tick <= int(window[1])

var can_ultimate: bool:
	get:
		return meter >= ULTIMATE_COST and ultimate_cooldown <= 0 and state_name != "ko" and state_name != "cinematic"

var can_transform: bool:
	get:
		if available_forms <= 0 or not fully_actionable or not grounded:
			return false
		return meter >= TRANSFORM_METER_COST

var speed_multiplier: float:
	get:
		return _form_multiplier("speed_multiplier", 1.0)

var damage_multiplier: float:
	get:
		return float(stats.get("damage_multiplier", 1.0)) * _form_multiplier("damage_multiplier", 1.0)

var defense_multiplier: float:
	get:
		return _form_multiplier("defense_multiplier", 1.0) * float(modifiers.get("defense_multiplier", 1.0))

var move_hit_active: bool:
	get:
		if move.is_empty():
			return false
		var hits: Array = move.get("hits", [])
		for hit_value in hits:
			if not (hit_value is Dictionary):
				continue
			var hit: Dictionary = hit_value
			var hit_id := str(hit.get("id", ""))
			if used_hits.has(hit_id):
				continue
			if move_tick >= int(hit.get("start", 0)) and move_tick <= int(hit.get("end", 0)):
				return true
		return false

## True when the held horizontal direction is toward the opponent. A fighter
## teleported behind the opponent therefore cancels "forward", exactly like the
## TS facingForwardHeld (screen direction × facing, not the raw button bit).
var facing_forward_held: bool:
	get:
		return _held_dir_x() * float(facing) > DIRECTION_TOLERANCE

var facing_down_held: bool:
	get:
		return _held_dir_y() > DIRECTION_TOLERANCE

# --------------------------------------------------------------------------- #
# Construction
# --------------------------------------------------------------------------- #

func _init(fighter_data: Dictionary = {}, index_value: int = 0, rng_value: Rng = null) -> void:
	index = index_value
	rng = rng_value
	definition = normalize_fighter(fighter_data)
	stats = definition.get("stats", {})
	meta = {}
	var meta_source: Variant = definition.get("meta", {})
	if meta_source is Dictionary:
		meta = (meta_source as Dictionary).duplicate(true)
	for key in ["id", "name", "universe", "archetype"]:
		if definition.has(key):
			meta[key] = definition[key]
	_moves = definition.get("moves", {})
	_normal_set = definition.get("normal_set", {})
	_specials = definition.get("specials", [])
	_ultimate_id = str(definition.get("ultimate", ""))
	_forms = definition.get("forms", [])
	form_overrides = {}
	cooldowns = {}
	for move_key in _moves.keys():
		cooldowns[str(move_key)] = 0
	state = {
		"x": 0.0, "y": 0.0, "z": 0.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0,
		"facing": 1,
		"state": "idle",
		"state_age": 0,
		"move_id": "",
		"move_tick": 0,
		"health": max_health,
		"max_health": max_health,
		"meter": 0.0,
		"energy": 0.0,
		"combo_hits": 0,
		"airborne": false,
		"grounded": true,
		"crouching": false,
		"blocking": false,
		"transform_ticks_left": 0,
		"form_index": 0,
		"hitstun_ticks": 0,
		"knockdown_ticks": 0,
		"invuln_ticks": 0,
		"rounds_won": 0,
	}
	place_at(-SimConst.Arena.START_GAP if index == 0 else SimConst.Arena.START_GAP, 1 if index == 0 else -1)
	_sync_derived()

# --------------------------------------------------------------------------- #
# Data normalization (accepts the CONTRACTS.md JSON shape *and* TS-shaped moves)
# --------------------------------------------------------------------------- #

## Emits the envelope below, preserving every raw key so presentation systems can
## still read style/theme/meta:
##   stats (snake aliases + raw camel keys), moves {id: move}, normal_set,
##   specials (4 ids), ultimate (id), forms (normalized blueprints).
static func normalize_fighter(raw: Dictionary) -> Dictionary:
	var out: Dictionary = raw.duplicate(true)
	var stats_in: Variant = raw.get("stats", {})
	var stats_out: Dictionary = {}
	if stats_in is Dictionary:
		stats_out = (stats_in as Dictionary).duplicate(true)
	var source: Dictionary = stats_in if stats_in is Dictionary else {}
	stats_out["max_health"] = _num_field(source, "maxHealth", "max_health", MAX_HEALTH)
	stats_out["walk_speed"] = _num_field(source, "walkSpeed", "walk_speed", 3.2)
	stats_out["run_speed"] = _num_field(source, "runSpeed", "run_speed", 6.4)
	stats_out["air_speed"] = _num_field(source, "airSpeed", "air_speed", 4.2)
	stats_out["jump_velocity"] = _num_field(source, "jumpVelocity", "jump_velocity",
		_num_field(source, "jumpSpeed", "jump_speed", DEFAULT_JUMP_VELOCITY))
	stats_out["weight"] = _num_field(source, "weight", "weight", 1.0)
	stats_out["damage_multiplier"] = _num_field(source, "damageMultiplier", "damage_multiplier", 1.0)
	stats_out["meter_gain_multiplier"] = _num_field(source, "meterGainMultiplier", "meter_gain_multiplier", 1.0)
	stats_out["energy_regen"] = _num_field(source, "energyRegen", "energy_regen", 0.0)
	out["stats"] = stats_out

	var normal_set := _normalize_normal_set(raw.get("normalSet", raw.get("normal_set", {})))
	out["normal_set"] = normal_set

	var specials := _string_array(raw.get("specials", []))
	while specials.size() < 4:
		specials.append("")
	out["specials"] = specials
	var ultimate_id := str(raw.get("ultimate", ""))
	out["ultimate"] = ultimate_id

	var moves := _normalize_moves(raw.get("moves", []))
	_apply_chain_requirements(moves)
	_apply_slots(moves, normal_set, specials, ultimate_id)
	_fill_move_defaults(moves)
	out["moves"] = moves
	out["forms"] = _normalize_forms(raw.get("forms", []), specials, moves)
	out["id"] = str(raw.get("id", ""))
	out["name"] = str(raw.get("name", raw.get("id", "")))
	return out


static func _normalize_moves(raw_moves: Variant) -> Dictionary:
	var moves: Dictionary = {}
	if raw_moves is Array:
		for entry in raw_moves:
			if not (entry is Dictionary):
				continue
			var move_in: Dictionary = entry
			var move := _normalize_move(move_in, str(move_in.get("id", "")))
			var move_key := str(move.get("id", ""))
			if move_key != "":
				moves[move_key] = move
	elif raw_moves is Dictionary:
		var move_map: Dictionary = raw_moves
		for key in move_map.keys():
			var entry: Variant = move_map[key]
			if not (entry is Dictionary):
				continue
			var move := _normalize_move(entry, str(key))
			var move_key := str(move.get("id", str(key)))
			if move_key == "":
				move_key = str(key)
			move["id"] = move_key
			moves[move_key] = move
	return moves


static func _normalize_move(raw: Dictionary, id_hint: String) -> Dictionary:
	var move: Dictionary = raw.duplicate(true)
	var move_id_value := str(move.get("id", id_hint))
	if move_id_value == "":
		move_id_value = id_hint
	move["id"] = move_id_value
	move["kind"] = str(move.get("kind", "normal"))

	# Startup/active/recovery: authored flat (CONTRACTS schema) or derived from hits.
	var startup := int(move.get("startup", -1))
	var active := int(move.get("active", -1))
	var recovery := int(move.get("recovery", -1))

	var hits_out: Array = []
	var hits_in: Variant = move.get("hits", null)
	if hits_in is Array and not (hits_in as Array).is_empty():
		for hit_value in (hits_in as Array):
			if hit_value is Dictionary:
				hits_out.append(_normalize_hit(hit_value, move))
	if hits_out.is_empty():
		hits_out.append(_synthesize_hit(move, move_id_value, startup, active))
	move["hits"] = hits_out

	var first_start := _min_hit_start(hits_out)
	var last_end := _max_hit_end(hits_out)
	if first_start < 0:
		first_start = 0
	if startup < 0:
		startup = first_start
	if active < 0:
		active = maxi(1, last_end - first_start + 1)
	var duration := int(move.get("duration", 0))
	if duration <= 0:
		duration = last_end + maxi(1, recovery if recovery > 0 else 2)
	duration = maxi(duration, last_end + 1)
	if recovery < 0:
		recovery = maxi(0, duration - last_end)
	move["startup"] = startup
	move["active"] = active
	move["recovery"] = recovery
	move["duration"] = duration

	var cost_value := 0.0
	if move.has("cost"):
		cost_value = float(move["cost"])
	elif move.has("energyCost"):
		cost_value = float(move["energyCost"])
	elif move.has("energy_cost"):
		cost_value = float(move["energy_cost"])
	move["cost"] = cost_value
	var cooldown_value := 0
	if move.has("cooldown"):
		cooldown_value = int(move["cooldown"])
	elif move.has("cooldownTicks"):
		cooldown_value = int(move["cooldownTicks"])
	elif move.has("cooldown_ticks"):
		cooldown_value = int(move["cooldown_ticks"])
	move["cooldown"] = cooldown_value

	# Directional / air flags: only alias when authored, so `_apply_slots` can
	# infer normal-set semantics (forwardHeavy -> requires_forward, etc.).
	if move.has("requiresForward") or move.has("requires_forward"):
		move["requires_forward"] = _flag(move, "requiresForward", "requires_forward", false)
	if move.has("requiresDown") or move.has("requires_down"):
		move["requires_down"] = _flag(move, "requiresDown", "requires_down", false)
	if move.has("airOk") or move.has("air_ok"):
		move["air_ok"] = _flag(move, "airOk", "air_ok", false)
	if move.has("groundOk") or move.has("ground_ok"):
		move["ground_ok"] = _flag(move, "groundOk", "ground_ok", true)
	if move.has("airAttack") or move.has("air_attack"):
		move["air_attack"] = _flag(move, "airAttack", "air_attack", false)

	# Chain list: TS `chain` first, else CONTRACTS `chains: [{target,...}]`.
	var chain_ids: Array = []
	var chain_in: Variant = move.get("chain", null)
	if chain_in is Array:
		for value in (chain_in as Array):
			chain_ids.append(str(value))
	var chains_in: Variant = move.get("chains", [])
	if chains_in is Array:
		for entry in (chains_in as Array):
			if entry is Dictionary:
				var target := str((entry as Dictionary).get("target", ""))
				if target != "":
					chain_ids.append(target)
			elif entry is String:
				chain_ids.append(str(entry))
	move["chain"] = chain_ids

	var window: Array = []
	if move.get("chainWindow") is Array:
		window = _int_pair(move["chainWindow"])
	elif move.get("chain_window") is Array:
		window = _int_pair(move["chain_window"])
	if window.is_empty() and not chain_ids.is_empty():
		# Fallback mirrors the roster Factory: chain opens one tick before startup.
		window = [maxi(1, startup - 1), duration]
	move["chain_window"] = window

	if move.get("lunge") is Dictionary:
		var lunge_in: Dictionary = move["lunge"]
		var lunge_out := {
			"tick": int(lunge_in.get("tick", 1)),
			"speed": float(lunge_in.get("speed", 0.0)),
			"ticks": int(lunge_in.get("ticks", 0)),
		}
		if lunge_in.has("vertical"):
			# `vertical` may be authored as a scalar or as a nested descriptor;
			# only forward it when it is genuinely numeric.
			var vertical_raw: Variant = lunge_in["vertical"]
			if vertical_raw is float or vertical_raw is int:
				lunge_out["vertical"] = float(vertical_raw)
		move["lunge"] = lunge_out

	if move.get("invuln") is Array:
		move["invuln"] = _int_pair(move["invuln"])
	if move.get("counterWindow") is Array:
		move["counter_window"] = _int_pair(move["counterWindow"])
	elif move.get("counter_window") is Array:
		move["counter_window"] = _int_pair(move["counter_window"])

	if move.get("abilityData") is Dictionary:
		move["ability_data"] = (move["abilityData"] as Dictionary).duplicate(true)
	elif move.get("ability_data") is Dictionary:
		move["ability_data"] = (move["ability_data"] as Dictionary).duplicate(true)
	# CONTRACTS.md stores the ability descriptor on `ability`; TS stores a string
	# key there plus an `abilityData` object. Preserve the descriptor for W16.
	var ability_value: Variant = move.get("ability", null)
	if ability_value is Dictionary:
		if not move.has("ability_data"):
			move["ability_data"] = (ability_value as Dictionary).duplicate(true)
		move["ability"] = str((ability_value as Dictionary).get("kind", ""))
	else:
		move["ability"] = str(ability_value) if ability_value != null else ""
	move["animation"] = str(move.get("animation", move.get("motion", "")))
	move["impact"] = str(move.get("impact", ""))
	return move


static func _normalize_hit(raw: Dictionary, move: Dictionary) -> Dictionary:
	var hit: Dictionary = raw.duplicate(true)
	var move_id_value := str(move.get("id", ""))
	hit["id"] = str(hit.get("id", move_id_value + "_hit"))
	hit["start"] = int(hit.get("start", 0))
	hit["end"] = int(hit.get("end", int(hit["start"])))
	hit["offset"] = _triple(hit.get("offset", []), [0.9, 1.0, 0.0])
	hit["radius"] = float(hit.get("radius", _num_field(move, "hitRadius", "hit_radius", 0.4)))
	hit["damage"] = float(hit.get("damage", 10.0))
	hit["hit_level"] = str(hit.get("hit_level", hit.get("hitLevel", "mid")))
	hit["hitstun"] = int(hit.get("hitstun", 18))
	hit["blockstun"] = int(hit.get("blockstun", 10))
	hit["hitstop"] = int(hit.get("hitstop", 5))
	hit["knockback"] = _triple(hit.get("knockback", []), [2.0, 0.0, 0.0])
	hit["launch"] = _flag(hit, "launch", "launch", false)
	hit["ground_bounce"] = _flag(hit, "groundBounce", "ground_bounce", false)
	hit["guard_damage"] = float(hit.get("guard_damage", hit.get("guardDamage", 8.0)))
	hit["impact"] = str(hit.get("impact", "fist"))
	hit["punish_bonus"] = float(hit.get("punish_bonus", hit.get("punishBonus", 1.0)))
	return hit


## Builds a single AttackWindow from the flat CONTRACTS.md move fields.
static func _synthesize_hit(move: Dictionary, move_id_value: String, startup: int, active: int) -> Dictionary:
	var start := startup if startup >= 0 else int(move.get("start", 5))
	var active_ticks := active if active >= 0 else int(move.get("active", 4))
	var offset := [
		_num_field(move, "hitOffsetX", "hit_offset_x", _num_field(move, "reach", "reach", 0.9)),
		_num_field(move, "hitOffsetY", "hit_offset_y", 1.05),
		_num_field(move, "hitOffsetZ", "hit_offset_z", 0.0),
	]
	var knockback := _triple(move.get("knockback", []), [2.2, 0.0, 0.0])
	var hit := {
		"id": move_id_value + "_hit",
		"start": start,
		"end": start + maxi(0, active_ticks - 1),
		"offset": offset,
		"radius": _num_field(move, "hitRadius", "hit_radius", 0.42),
		"damage": float(move.get("damage", 10.0)),
		"hit_level": str(move.get("hit_level", move.get("hitLevel", "mid"))),
		"hitstun": int(move.get("hitstun", 18)),
		"blockstun": int(move.get("blockstun", 10)),
		"hitstop": int(move.get("hitstop", 5)),
		"knockback": knockback,
		"launch": _flag(move, "launch", "launch", false),
		"ground_bounce": _flag(move, "knockdown", "knockdown", false),
		"guard_damage": _num_field(move, "guardDamage", "guard_damage", 8.0),
		"impact": str(move.get("impact", "fist")),
		"punish_bonus": 1.0,
	}
	return hit


static func _normalize_normal_set(raw: Variant) -> Dictionary:
	var set_out := {
		"light_chain": [],
		"heavy": "",
		"forward_heavy": "",
		"down_heavy": "",
		"air_light": "",
		"air_heavy": "",
	}
	if raw is Dictionary:
		var source: Dictionary = raw
		var light_chain := _string_array(source.get("lightChain", source.get("light_chain", [])))
		set_out["light_chain"] = light_chain
		# Keep the JSON spelling available to UI/data consumers.
		set_out["lightChain"] = light_chain.duplicate()
		set_out["heavy"] = str(source.get("heavy", ""))
		set_out["forward_heavy"] = str(source.get("forwardHeavy", source.get("forward_heavy", "")))
		set_out["down_heavy"] = str(source.get("downHeavy", source.get("down_heavy", "")))
		set_out["air_light"] = str(source.get("airLight", source.get("air_light", "")))
		set_out["air_heavy"] = str(source.get("airHeavy", source.get("air_heavy", "")))
	return set_out


static func _normalize_forms(raw: Variant, specials: Array, moves: Dictionary) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for entry in (raw as Array):
		if not (entry is Dictionary):
			continue
		var form: Dictionary = (entry as Dictionary).duplicate(true)
		var mult: Dictionary = {}
		if form.get("multipliers") is Dictionary:
			mult = form["multipliers"]
		form["name"] = str(form.get("name", "Form"))
		form["short_name"] = str(form.get("shortName", form.get("short_name", "")))
		form["aura"] = str(form.get("aura", "#ffffff"))
		form["aura2"] = str(form.get("aura2", ""))
		form["duration"] = int(form.get("duration", form.get("durationTicks", SimConst.Fight.ROUND_END_TICKS * 3)))
		form["damage_multiplier"] = _num_field(form, "damageMultiplier", "damage_multiplier", float(mult.get("damage", 1.0)))
		form["speed_multiplier"] = _num_field(form, "speedMultiplier", "speed_multiplier", float(mult.get("speed", 1.0)))
		form["defense_multiplier"] = _num_field(form, "defenseMultiplier", "defense_multiplier", float(mult.get("defense", 1.0)))
		form["jump_multiplier"] = _num_field(form, "jumpMultiplier", "jump_multiplier", float(mult.get("jump", 1.0)))
		form["upgraded_special_damage_multiplier"] = _num_field(
			form, "upgradedSpecialDamageMultiplier", "upgraded_special_damage_multiplier", 1.2
		)

		var upgrade_index := -1
		if form.has("upgradeSpecialIndex"):
			upgrade_index = int(form["upgradeSpecialIndex"])
		elif form.has("upgrade_special_index"):
			upgrade_index = int(form["upgrade_special_index"])
		elif form.has("upgradedSpecial"):
			upgrade_index = specials.find(str(form["upgradedSpecial"]))
		elif form.has("upgraded_special"):
			upgrade_index = specials.find(str(form["upgraded_special"]))
		form["upgrade_special_index"] = upgrade_index

		var upgrade_name := str(form.get("upgradedSpecialName", form.get("upgraded_special_name", "")))
		if upgrade_name == "" and upgrade_index >= 0 and upgrade_index < specials.size():
			var base_id := str(specials[upgrade_index])
			if moves.has(base_id):
				upgrade_name = str((moves[base_id] as Dictionary).get("name", ""))
		form["upgraded_special_name"] = upgrade_name
		out.append(form)
	return out


static func _apply_chain_requirements(moves: Dictionary) -> void:
	# CONTRACTS stores direction on the chain link; TS stores it on the target.
	for move_key in moves.keys():
		var move: Dictionary = moves[move_key]
		var chains_in: Variant = move.get("chains", [])
		if not (chains_in is Array):
			continue
		for entry in (chains_in as Array):
			if not (entry is Dictionary):
				continue
			var link: Dictionary = entry
			var target := str(link.get("target", ""))
			if not moves.has(target):
				continue
			var target_move: Dictionary = moves[target]
			if _flag(link, "requiresForward", "requires_forward", false) and not target_move.has("requires_forward"):
				target_move["requires_forward"] = true
			if _flag(link, "requiresDown", "requires_down", false) and not target_move.has("requires_down"):
				target_move["requires_down"] = true


static func _apply_slots(moves: Dictionary, normal_set: Dictionary, specials: Array, ultimate_id: String) -> void:
	var light_chain: Array = normal_set.get("light_chain", [])
	for chain_value in light_chain:
		_slot(moves, str(chain_value), "light", false, false, false)
	_slot(moves, str(normal_set.get("heavy", "")), "heavy", false, false, false)
	_slot(moves, str(normal_set.get("forward_heavy", "")), "heavy", true, false, false)
	_slot(moves, str(normal_set.get("down_heavy", "")), "heavy", false, true, false)
	_slot(moves, str(normal_set.get("air_light", "")), "light", false, false, true)
	_slot(moves, str(normal_set.get("air_heavy", "")), "heavy", false, false, true)
	for i in specials.size():
		_slot(moves, str(specials[i]), "special%d" % (i + 1), false, false, false)
	_slot(moves, ultimate_id, "ultimate", false, false, false)


static func _slot(moves: Dictionary, move_id_value: String, button: String, needs_forward: bool, needs_down: bool, air_only: bool) -> void:
	if move_id_value == "" or not moves.has(move_id_value):
		return
	var move: Dictionary = moves[move_id_value]
	if not move.has("button"):
		move["button"] = button
	if not move.has("requires_forward"):
		move["requires_forward"] = needs_forward
	if not move.has("requires_down"):
		move["requires_down"] = needs_down
	if not move.has("air_attack"):
		move["air_attack"] = air_only
	if not move.has("air_ok"):
		move["air_ok"] = air_only
	if not move.has("ground_ok"):
		move["ground_ok"] = not air_only


static func _fill_move_defaults(moves: Dictionary) -> void:
	for move_key in moves.keys():
		var move: Dictionary = moves[move_key]
		var id := str(move_key)
		if not move.has("button"):
			move["button"] = _infer_button(id, str(move.get("kind", "normal")))
		if not move.has("requires_forward"):
			move["requires_forward"] = false
		if not move.has("requires_down"):
			move["requires_down"] = false
		if not move.has("air_attack"):
			move["air_attack"] = false
		var air := bool(move.get("air_attack", false))
		if not move.has("air_ok"):
			move["air_ok"] = air
		if not move.has("ground_ok"):
			move["ground_ok"] = not air
		if not move.has("chain"):
			move["chain"] = []
		if not move.has("chain_window"):
			move["chain_window"] = []


static func _infer_button(move_id_value: String, kind: String) -> String:
	if kind == "ultimate" or move_id_value.ends_with("_ult"):
		return "ultimate"
	var special_pos := move_id_value.rfind("_s")
	if kind == "special" and special_pos >= 0:
		var special_tail := move_id_value.substr(special_pos + 2)
		if special_tail.is_valid_int():
			return "special%d" % (clampi(int(special_tail) + 1, 1, 4))
	var normal_pos := move_id_value.rfind("_n")
	if normal_pos >= 0:
		var normal_tail := move_id_value.substr(normal_pos + 2)
		if normal_tail.is_valid_int():
			var normal_index := int(normal_tail)
			if normal_index <= 2 or normal_index == 6:
				return "light"
			return "heavy"
	return "light" if kind == "normal" else "special1"

# --------------------------------------------------------------------------- #
# Lifecycle
# --------------------------------------------------------------------------- #

func place_at(x_position: float, facing_dir: int) -> void:
	x = clampf(x_position, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	prev_x = x
	y = 0.0
	z = 0.0
	prev_y = 0.0
	prev_z = 0.0
	vx = 0.0
	vy = 0.0
	vz = 0.0
	facing = facing_dir
	air_jump_used = false
	air_dash_used = false
	dash_ticks = 0


## Same-object round reset (Battle reuses the instance between rounds).
## `keep_meter` mirrors TS resetForRound(keepMeter): round 2+ starts at >=20 meter.
func reset_for_round(x_position: float, facing_dir: int, keep_meter: bool = false) -> void:
	health = max_health
	guard = GUARD_MAX
	meter = maxf(meter, 20.0) if keep_meter else 0.0
	place_at(x_position, facing_dir)
	state_name = "intro"
	state_ticks = 0
	state_age = 0
	move = {}
	move_tick = 0
	used_hits.clear()
	counter_used = false
	buffered_press = 0
	buffer_timer = 0
	transformed = false
	transform_ticks_left = 0
	form_index = 0
	available_forms = 0
	pending_form_index = 0
	form_overrides.clear()
	transform_stacks = 0
	parry_cooldown = 0
	block_ticks = 0
	guard_regen_delay = 0
	hitstun_ticks = 0
	blockstun_ticks = 0
	invuln_ticks = 0
	combo_hits = 0
	combo_damage = 0.0
	combo_timer = 0
	max_combo_this_round = 0
	just_landed = false
	ko_at_tick = -1
	events.clear()
	for cooldown_key in cooldowns.keys():
		cooldowns[cooldown_key] = 0
	ultimate_cooldown = 0
	_sync_derived()


## Samples one frame for the tick. `pressed` accumulates in the input buffer.
func observe_input(frame: Dictionary) -> void:
	last_input = frame
	held = int(frame.get("held", 0))
	axis_x = SimInput.dir_x(frame)
	axis_y = SimInput.dir_y(frame)
	var pressed := int(frame.get("pressed", 0))
	if pressed != 0:
		buffered_press = buffered_press | pressed
		buffer_timer = INPUT_BUFFER_TICKS


## Called during hitstop so presses survive the freeze (TS cacheInputOnly).
func cache_input_only(frame: Dictionary) -> void:
	observe_input(frame)


func consume(mask: int) -> void:
	buffered_press = buffered_press & ~mask


func _has_buffered(mask: int) -> bool:
	return (buffered_press & mask) != 0


func gain_meter(amount: float) -> void:
	var gain := amount * float(stats.get("meter_gain_multiplier", 1.0)) * float(modifiers.get("meter_gain_multiplier", 1.0))
	meter = clampf(meter + gain, 0.0, MAX_METER)

# --------------------------------------------------------------------------- #
# Tick
# --------------------------------------------------------------------------- #

func simulate(opponent: FighterSim, _battle: Dictionary = {}) -> void:
	prev_x = x
	prev_y = y
	prev_z = z
	state_age = state_age + 1
	state_ticks += 1
	just_landed = false

	_tick_timers()
	_update_facing(opponent)

	if buffer_timer > 0:
		buffer_timer -= 1
		if buffer_timer <= 0:
			buffered_press = 0

	var fighter_state := state_name
	if fighter_state == "ko" or fighter_state == "cinematic":
		_finish_tick()
		return
	if fighter_state == "intro":
		_finish_tick()
		return
	if fighter_state == "transform":
		if state_ticks >= TRANSFORM_TICKS:
			_complete_transform()
		_finish_tick()
		return
	if fighter_state == "hitstun":
		hitstun_ticks = hitstun_ticks - 1
		if hitstun_ticks <= 0:
			state_name = "idle" if grounded else "air"
			state_ticks = 0
		_finish_tick()
		return
	if fighter_state == "launched":
		hitstun_ticks = hitstun_ticks - 1
		_integrate()
		if grounded and vy <= 0.0:
			_land_from_launcher()
		_sync_derived()
		return
	if fighter_state == "knockdown":
		if state_ticks >= SimConst.Fight.WAKEUP_TICKS:
			state_name = "idle"
			state_ticks = 0
			vz = 0.0
			z = clampf(z, -1.1, 1.1)
			invuln_ticks = maxi(invuln_ticks, SimConst.Fight.WAKEUP_INVULN_TICKS)
			_push_event("wakeup")
		_finish_tick()
		return
	if fighter_state == "win":
		_finish_tick()
		return
	if fighter_state == "attack":
		_simulate_attack(opponent)
		_finish_tick()
		return
	if fighter_state == "dash":
		dash_ticks -= 1
		if dash_ticks <= 0:
			state_name = "idle" if grounded else "air"
			state_ticks = 0
			vx *= 0.35
		_finish_tick()
		return
	if fighter_state == "block":
		_simulate_block()
		_finish_tick()
		return
	_simulate_free()
	_finish_tick()


func _finish_tick() -> void:
	_integrate()
	_sync_derived()


func _tick_timers() -> void:
	for cooldown_key in cooldowns.keys():
		var value := int(cooldowns[cooldown_key])
		if value > 0:
			cooldowns[cooldown_key] = maxi(0, value - 1)
	if ultimate_cooldown > 0:
		ultimate_cooldown -= 1
	if parry_cooldown > 0:
		parry_cooldown -= 1
	if invuln_ticks > 0:
		invuln_ticks = invuln_ticks - 1
	if blockstun_ticks > 0:
		blockstun_ticks -= 1
	if recovery_ticks > 0:
		recovery_ticks -= 1
	if combo_timer > 0:
		combo_timer -= 1
		if combo_timer == 0:
			combo_hits = 0
			combo_damage = 0.0
	if transformed:
		transform_ticks_left = transform_ticks_left - 1
		if transform_ticks_left <= 0:
			transformed = false
			form_index = 0
			# Keys are form-scoped; clearing bounds the cache to one form lifetime.
			form_overrides.clear()
			transform_ticks_left = 0
			_push_event("formEnd")
	if guard < GUARD_MAX:
		if guard_regen_delay > 0:
			guard_regen_delay -= 1
		else:
			guard = minf(GUARD_MAX, guard + GUARD_REGEN_PER_TICK)
	if state_name != "attack" and not move.is_empty():
		move = {}
		used_hits.clear()


func _update_facing(opponent: FighterSim) -> void:
	if FACING_LOCK_STATES.has(state_name):
		return
	if absf(opponent.x - x) < 0.001:
		return
	facing = 1 if opponent.x >= x else -1


func _simulate_free() -> void:
	if _try_ground_actions():
		return
	if state_name == "charge" and (held & SimConst.BTN.CHARGE) == 0:
		state_name = "idle"
		state_ticks = 0
	if grounded and (held & SimConst.BTN.BLOCK) != 0:
		_enter_block()
		return
	if grounded and (held & SimConst.BTN.CHARGE) != 0:
		if state_name != "charge":
			state_name = "charge"
			state_ticks = 0
			vx = 0.0
			_push_event("chargeStart")
		vx = _approach(vx, 0.0, 0.6)
		return
	if state_name == "charge":
		vx = _approach(vx, 0.0, 0.6)
		return

	var down := (held & SimConst.BTN.DOWN) != 0
	var moving := absf(axis_x) > 0.18
	if grounded:
		if down:
			state_name = "crouch"
			vx = _approach(vx, axis_x * CROUCH_SPEED, 25.0 / 60.0)
		elif moving:
			state_name = "run"
			vx = _approach(vx, axis_x * float(stats.get("run_speed", 6.4)) * speed_multiplier
				* float(modifiers.get("mobility_multiplier", 1.0)), 0.62)
		else:
			state_name = "idle"
			vx = _approach(vx, 0.0, 0.9)
	else:
		state_name = "air"
		if moving:
			vx = _approach(vx, axis_x * float(stats.get("air_speed", 4.2)) * speed_multiplier
				* float(modifiers.get("mobility_multiplier", 1.0)), 0.42)


func _try_ground_actions() -> bool:
	var pressed := buffered_press
	if pressed == 0:
		return false
	if (pressed & SimConst.BTN.TRANSFORM) != 0 and can_transform:
		start_transform()
		return true
	if (pressed & SimConst.BTN.DASH) != 0 and dash_cooldown_ticks <= 0:
		if grounded or not air_dash_used:
			start_dash()
			return true
	if (pressed & SimConst.BTN.UP) != 0:
		if grounded:
			start_jump(false)
			return true
		if not air_jump_used:
			start_jump(true)
			return true
	if (pressed & SPECIAL_MASK) != 0:
		if try_special():
			return true
	if (pressed & SimConst.BTN.LIGHT) != 0:
		start_normal("light")
		return true
	if (pressed & SimConst.BTN.HEAVY) != 0:
		start_normal("heavy")
		return true
	return false


func _simulate_block() -> void:
	block_ticks += 1
	vx = _approach(vx, 0.0, 1.2)
	if (held & SimConst.BTN.BLOCK) == 0:
		state_name = "idle"
		block_ticks = 0
		return
	if blockstun_ticks > 0:
		blockstun_ticks -= 1
		return
	# Guard can cancel into a special, never into a normal (drop guard first).
	if _has_buffered(SPECIAL_MASK):
		if try_special():
			return
	if _has_buffered(SimConst.BTN.DASH) and dash_cooldown_ticks <= 0 and grounded:
		start_dash()


func _enter_block() -> void:
	var was_blocking := state_name == "block"
	state_name = "block"
	if not was_blocking:
		block_ticks = 0
		parry_cooldown = 0
		_push_event("blockStart")
	vx = 0.0
	consume(SimConst.BTN.BLOCK)


func _simulate_attack(_opponent: FighterSim) -> void:
	if move.is_empty():
		state_name = "idle" if grounded else "air"
		return
	var current := move
	if _has_buffered(ATTACK_MASK) and _can_chain_now(current):
		var button := "light" if _has_buffered(SimConst.BTN.LIGHT) else "heavy"
		var next_id := _pick_chain(current, button)
		if next_id != "" and _moves.has(next_id):
			start_move(_moves[next_id], "chain")
			return
		# Direction selected no variant: eat the press so it cannot leak into recovery.
		consume(ATTACK_MASK)
	if _has_buffered(SPECIAL_MASK) and _can_chain_now(current):
		if try_special():
			return
	if _has_buffered(SimConst.BTN.DASH) and dash_cooldown_ticks <= 0 and _can_chain_now(current):
		start_dash()
		return

	var lunge_value: Variant = current.get("lunge", null)
	if lunge_value is Dictionary:
		var lunge: Dictionary = lunge_value
		var start := int(lunge.get("tick", 0))
		var end := start + int(lunge.get("ticks", 0))
		if move_tick >= start and move_tick < end:
			vx = float(facing) * float(lunge.get("speed", 0.0))
			if lunge.has("vertical") and move_tick == start:
				vy = float(lunge.get("vertical", 0.0))

	move_tick = move_tick + 1
	if move_tick >= int(current.get("duration", 0)):
		_finish_move()


func _can_chain_now(move_def: Dictionary) -> bool:
	var window: Array = move_def.get("chain_window", [])
	if window.size() < 2:
		return false
	return move_tick >= int(window[0]) and move_tick <= int(window[1])


## Chain candidates under `button`, authored order. Direction is a preference,
## never a lock-out: satisfied variants first, then neutral fallbacks; a variant
## whose direction is not held is skipped rather than substituted.
func chain_options(move_def: Dictionary, button: String) -> Array:
	var chain: Array = move_def.get("chain", [])
	if chain.is_empty():
		return []
	var variants: Array = []
	var neutrals: Array = []
	for chain_value in chain:
		var candidate_id := str(chain_value)
		if not _moves.has(candidate_id):
			continue
		var candidate: Dictionary = _moves[candidate_id]
		if str(candidate.get("button", "")) != button:
			continue
		if bool(candidate.get("air_attack", false)) and grounded:
			continue
		if _contains_id(variants, candidate_id) or _contains_id(neutrals, candidate_id):
			continue
		var directional := bool(candidate.get("requires_forward", false)) or bool(candidate.get("requires_down", false))
		if directional:
			if move_direction_satisfied(candidate):
				variants.append(candidate)
		else:
			neutrals.append(candidate)
	if not variants.is_empty():
		var merged := variants.duplicate()
		merged.append_array(neutrals)
		return merged
	return neutrals


func _pick_chain(move_def: Dictionary, button: String) -> String:
	var options := chain_options(move_def, button)
	if options.is_empty():
		return ""
	return str((options[0] as Dictionary).get("id", ""))


## True when every `requires*` flag on `move` is satisfied by the held direction.
func move_direction_satisfied(move_def: Dictionary) -> bool:
	if bool(move_def.get("requires_forward", false)) and not facing_forward_held:
		return false
	if bool(move_def.get("requires_down", false)) and not facing_down_held:
		return false
	return true


func _finish_move() -> void:
	move = {}
	move_tick = 0
	used_hits.clear()
	state_name = "idle" if grounded else "air"
	state_ticks = 0


func start_normal(button: String) -> void:
	var normal_set := _normal_set
	var move_key := ""
	if not grounded:
		move_key = str(normal_set.get("air_light", "")) if button == "light" else str(normal_set.get("air_heavy", ""))
	elif button == "heavy":
		if (held & SimConst.BTN.DOWN) != 0:
			move_key = str(normal_set.get("down_heavy", ""))
		elif (held & (SimConst.BTN.RIGHT | SimConst.BTN.LEFT)) != 0:
			move_key = str(normal_set.get("forward_heavy", ""))
		else:
			move_key = str(normal_set.get("heavy", ""))
	else:
		var light_chain: Array = normal_set.get("light_chain", [])
		move_key = str(light_chain[0]) if not light_chain.is_empty() else ""
	if move_key == "" or not _moves.has(move_key):
		return
	start_move(_moves[move_key], "starter")
	consume(SimConst.BTN.LIGHT if button == "light" else SimConst.BTN.HEAVY)


func try_special() -> bool:
	for i in SPECIAL_BITS.size():
		var bit: int = SPECIAL_BITS[i]
		if not _has_buffered(bit):
			continue
		var special_move := form_special(i)
		if special_move.is_empty():
			continue
		if not grounded and not bool(special_move.get("air_ok", false)):
			_push_event("invalid")
			continue
		if int(cooldowns.get(str(special_move.get("id", "")), 0)) > 0:
			_push_event("invalid")
			continue
		var cost := maxf(0.0, roundf(float(special_move.get("cost", 0.0))
			* float(modifiers.get("energy_cost_multiplier", 1.0))))
		if meter < cost:
			_push_event("invalid")
			continue
		consume(bit)
		var costed: Dictionary = special_move.duplicate(true)
		costed["cost"] = cost
		start_move(costed, "special")
		return true
	return false


func start_move(move_def: Dictionary, reason: String = "starter") -> void:
	move = move_def
	move_tick = 0
	used_hits.clear()
	counter_used = false
	state_name = "attack"
	state_ticks = 0
	vx = float(facing) * minf(vx, float(stats.get("run_speed", 6.4)))
	if str(move_def.get("kind", "normal")) == "special":
		meter = maxf(0.0, meter - float(move_def.get("cost", 0.0)))
		var cooldown_value := maxf(30.0, roundf(float(move_def.get("cooldown", 0))
			* float(modifiers.get("cooldown_multiplier", 1.0))))
		cooldowns[str(move_def.get("id", ""))] = roundi(cooldown_value)
		gain_meter(0.0)
	buffered_press = 0
	buffer_timer = 0
	_push_event("chain" if reason == "chain" else "attackStart", str(move_def.get("id", "")))
	_sync_derived()


func start_dash() -> void:
	var direction := facing
	if (held & SimConst.BTN.LEFT) != 0:
		direction = -1
	elif (held & SimConst.BTN.RIGHT) != 0:
		direction = 1
	elif axis_x < -0.2:
		direction = -1
	elif axis_x > 0.2:
		direction = 1
	state_name = "dash"
	state_ticks = 0
	dash_ticks = DASH_TICKS_GROUND if grounded else DASH_TICKS_AIR
	dash_cooldown_ticks = DASH_COOLDOWN_TICKS
	vx = float(direction) * DASH_SPEED * (0.85 + speed_multiplier * 0.15)
	if not grounded:
		air_dash_used = true
		vy = minf(vy, 3.2)
		_push_event("airDash")
	else:
		_push_event("dash")
	consume(SimConst.BTN.DASH)


func start_jump(double_jump: bool) -> void:
	y = maxf(y, 0.02)
	var jump_velocity := DOUBLE_JUMP_VELOCITY if double_jump else float(stats.get("jump_velocity", DEFAULT_JUMP_VELOCITY))
	vy = jump_velocity * _form_multiplier("jump_multiplier", 1.0)
	state_name = "air"
	state_ticks = 0
	if double_jump:
		air_jump_used = true
		_push_event("doubleJump")
	else:
		air_jump_used = false
		air_dash_used = false
		_push_event("jump")
	consume(SimConst.BTN.UP)

# --------------------------------------------------------------------------- #
# Forms
# --------------------------------------------------------------------------- #

func set_available_forms(count: int) -> void:
	available_forms = clampi(count, 0, _forms.size())


## Active form blueprint, or {} when untransformed (TS `form` getter).
func form() -> Dictionary:
	if not transformed or form_index <= 0:
		return {}
	var form_position := form_index - 1
	if form_position < 0 or form_position >= _forms.size():
		return {}
	return _forms[form_position]


func _form_multiplier(key: String, fallback: float) -> float:
	var blueprint := form()
	if blueprint.is_empty():
		return fallback
	return float(blueprint.get(key, fallback))


## Special move for button `special_index`, upgraded while the active form swaps it.
func form_special(special_index: int) -> Dictionary:
	if special_index < 0 or special_index >= _specials.size():
		return {}
	var base_id := str(_specials[special_index])
	if not _moves.has(base_id):
		return {}
	var base_move: Dictionary = _moves[base_id]
	var blueprint := form()
	if blueprint.is_empty():
		return base_move
	if int(blueprint.get("upgrade_special_index", -1)) != special_index:
		return base_move
	var upgrade_name := str(blueprint.get("upgraded_special_name", ""))
	if upgrade_name == "":
		return base_move
	var cache_key := "%d:%s" % [form_index, base_id]
	if form_overrides.has(cache_key):
		return form_overrides[cache_key]
	var multiplier := float(blueprint.get("upgraded_special_damage_multiplier", 1.2))
	var upgraded: Dictionary = base_move.duplicate(true)
	upgraded["name"] = upgrade_name
	var upgraded_hits: Array = []
	var base_hits: Array = base_move.get("hits", [])
	for hit_value in base_hits:
		if not (hit_value is Dictionary):
			continue
		var hit_copy: Dictionary = (hit_value as Dictionary).duplicate(true)
		hit_copy["damage"] = roundf(float(hit_copy.get("damage", 0.0)) * multiplier)
		upgraded_hits.append(hit_copy)
	upgraded["hits"] = upgraded_hits
	var ability_value: Variant = upgraded.get("ability_data", null)
	if ability_value is Dictionary:
		var ability: Dictionary = (ability_value as Dictionary).duplicate(true)
		ability["color"] = str(blueprint.get("aura", ability.get("color", "")))
		ability["accent"] = str(blueprint.get("aura2", ability.get("accent", "")))
		upgraded["ability_data"] = ability
	form_overrides[cache_key] = upgraded
	return upgraded


func start_transform() -> void:
	if not can_transform:
		return
	var next_form := (form_index % available_forms) + 1 if transformed else 1
	meter = maxf(0.0, meter - TRANSFORM_METER_COST)
	pending_form_index = next_form
	state_name = "transform"
	state_ticks = 0
	vx = 0.0
	vy = 0.0
	invuln_ticks = 26
	buffered_press = 0
	buffer_timer = 0
	var form_name := ""
	if next_form - 1 >= 0 and next_form - 1 < _forms.size():
		form_name = str((_forms[next_form - 1] as Dictionary).get("name", ""))
	# HUD/move-list read the transform event id as the form banner.
	_push_event("transformStart", form_name)
	_sync_derived()


## Applies the queued form after the wind-up. Also used by KO so `transformed`
## never lags the state. Clamps to available forms so `form` cannot be null.
func _complete_transform() -> void:
	var max_form := available_forms if available_forms > 0 else 1
	var queued := clampi(pending_form_index if pending_form_index > 0 else 1, 1, max_form)
	state_name = "idle" if grounded else "air"
	state_ticks = 0
	transformed = true
	form_index = queued
	transform_ticks_left = int(_form_multiplier_duration())
	transform_stacks += 1
	invuln_ticks = maxi(invuln_ticks, 4)
	_push_event("transformEnd")


func _form_multiplier_duration() -> int:
	var blueprint := form()
	if blueprint.is_empty():
		return SimConst.Fight.ROUND_END_TICKS * 3
	return int(blueprint.get("duration", SimConst.Fight.ROUND_END_TICKS * 3))


## Interrupted wind-up: drop the queued form and refund the 50 meter.
func _resolve_interrupted_transform() -> void:
	if state_name != "transform":
		return
	meter = clampf(meter + TRANSFORM_METER_COST, 0.0, MAX_METER)
	pending_form_index = 0
	state_name = "idle"
	state_ticks = 0

# --------------------------------------------------------------------------- #
# Integration / physics
# --------------------------------------------------------------------------- #

func _integrate() -> void:
	x = x + vx / 60.0
	y = y + vy / 60.0
	z = z + vz / 60.0
	# Depth is a lane, not a runway: damp it or every normal leaves a permanent offset.
	vz = _approach(vz, 0.0, 1.1 if grounded else 0.12)

	if y > 0.0 or vy > 0.0:
		vy += GRAVITY / 60.0

	if y <= 0.0:
		var was_air := y < -0.0001 or state_name == "air" or state_name == "launched"
		y = 0.0
		if vy < 0.0:
			vy = 0.0
		if was_air:
			just_landed = true
			if state_name == "launched":
				_land_from_launcher()
			elif state_name != "ko":
				if state_name == "attack":
					if not move.is_empty() and bool(move.get("air_attack", false)):
						_finish_move()
				if state_name == "air" or state_name == "dash":
					state_name = "idle"
					state_ticks = 0
					recovery_ticks = 4
				_push_event("land")
				air_jump_used = false
				air_dash_used = false
	else:
		if not (state_name == "attack" or state_name == "hitstun" or state_name == "launched" or state_name == "ko"):
			state_name = "air"

	if dash_cooldown_ticks > 0:
		dash_cooldown_ticks -= 1

	if state_name == "charge" and grounded:
		meter = clampf(meter + CHARGE_PER_TICK, 0.0, MAX_METER)
		vx = _approach(vx, 0.0, 1.5)
		if state_age % 8 == 0:
			_push_event("chargeTick")
		if (held & SimConst.BTN.CHARGE) == 0:
			state_name = "idle"
			state_ticks = 0

	x = clampf(x, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	z = clampf(z, ARENA_MIN_Z, ARENA_MAX_Z)


func _land_from_launcher() -> void:
	if state_name == "ko":
		return
	if health <= 0.0:
		_enter_ko()
		return
	state_name = "knockdown"
	state_ticks = 0
	vy = 0.0
	vx *= 0.25
	vz = 0.0
	z = clampf(z, -1.2, 1.2)
	_push_event("knockdown")

# --------------------------------------------------------------------------- #
# Damage / reactions (Battle and AbilitySystem call these)
# --------------------------------------------------------------------------- #

func receive_damage(amount: float) -> void:
	if state_name == "ko":
		return
	health = maxf(0.0, health - amount)
	gain_meter(METER_ON_TAKE_HIT)
	guard_regen_delay = GUARD_REGEN_DELAY_HIT
	if health <= 0.0:
		_enter_ko()
	_sync_derived()


func _enter_ko() -> void:
	if state_name == "ko":
		return
	# A KO during wind-up applies the committed form so death matches the commitment.
	if state_name == "transform":
		_complete_transform()
	health = 0.0
	state_name = "ko"
	state_ticks = 0
	move = {}
	ko_at_tick = state_age
	_push_event("ko")
	_sync_derived()


func enter_ko() -> void:
	_enter_ko()


func set_hitstun(hitstun_value: int, knockback: Variant, launch: bool) -> void:
	if state_name == "ko":
		return
	hitstun_ticks = maxi(1, hitstun_value)
	var push := _triple(knockback, [0.0, 0.0, 0.0])
	vx = push[0]
	vy = push[1]
	vz = push[2]
	state_name = "launched" if launch else "hitstun"
	state_ticks = 0
	if launch:
		y = maxf(y, 0.03)
	block_ticks = 0
	buffered_press = 0
	buffer_timer = 0
	move = {}
	move_tick = 0
	_sync_derived()


func apply_block_push(push: Dictionary, blockstun: int) -> void:
	blockstun_ticks = maxi(blockstun_ticks, blockstun)
	vx = float(push.get("x", 0.0)) * 0.5
	vz = float(push.get("z", 0.0)) * 0.5
	guard_regen_delay = GUARD_REGEN_DELAY_BLOCK


func break_guard() -> void:
	_resolve_interrupted_transform()
	guard = BLOCK_BREAK_GUARD
	hitstun_ticks = BLOCK_BREAK_HITSTUN
	state_name = "hitstun"
	state_ticks = 0
	vx = -float(facing) * 5.0
	vy = 2.0
	_push_event("guardBreak")
	_sync_derived()


func trigger_counter() -> void:
	counter_used = true
	invuln_ticks = maxi(invuln_ticks, 18)
	gain_meter(10.0)
	_sync_derived()


func parry_success() -> void:
	parry_cooldown = SimConst.Fight.PARRY_COOLDOWN_TICKS
	invuln_ticks = 12
	gain_meter(METER_ON_PARRY)
	guard = minf(GUARD_MAX, guard + 8.0)
	_sync_derived()


func parry_stunned(ticks: int = PARRY_STUN_DEFAULT) -> void:
	_resolve_interrupted_transform()
	hitstun_ticks = ticks
	state_name = "hitstun"
	state_ticks = 0
	move = {}
	vx = -float(facing) * 2.5
	vy = 1.5
	buffered_press = 0
	_sync_derived()


## Defender-side application of a CombatArbiter result (W3 owns the attacker
## pipeline: scaling, hitstop, combo meter and events).
## Accepted keys (camelCase aliases in parentheses):
##   damage, chip, blocked (block), parried (parry), countered (counter),
##   critical, hitstun, blockstun, guard_damage (guardDamage),
##   guard_break (guardBreak), launch, knockdown, knockback ({x,y,z}|[x,y,z]).
func take_hit(result: Dictionary) -> void:
	if state_name == "ko":
		return
	if _flag(result, "parried", "parry", false):
		parry_success()
		return
	if _flag(result, "countered", "counter", false) and counter_active:
		trigger_counter()
		return
	var is_blocked := _flag(result, "blocked", "block", false) and state_name == "block" and grounded
	if is_blocked:
		var chip := _num_field(result, "chip", "chip", 0.0)
		if chip > 0.0:
			receive_damage(chip)
		var guard_damage := _num_field(result, "guardDamage", "guard_damage", 8.0)
		guard = maxf(0.0, guard - guard_damage * (0.8 if transformed else 1.0))
		var block_push := _triple(result.get("knockback", []), [0.0, 0.0, 0.0])
		apply_block_push({"x": block_push[0], "z": block_push[2]}, int(_num_field(result, "blockstun", "blockstun", 10.0)))
		gain_meter(METER_ON_BLOCK)
		if _flag(result, "guardBreak", "guard_break", false) or guard <= 0.0:
			break_guard()
		_sync_derived()
		return
	var counter_hit := _flag(result, "critical", "critical", false)
	receive_damage(_num_field(result, "damage", "damage", 0.0))
	if state_name == "ko":
		return
	var hitstun_value := int(_num_field(result, "hitstun", "hitstun", 20.0)) + (4 if counter_hit else 0)
	set_hitstun(hitstun_value, result.get("knockback", []), _flag(result, "launch", "launch", false))
	# Battle granted this extra trickle on the defender side in the TS build.
	gain_meter(METER_ON_TAKE_HIT * 0.5)
	_sync_derived()

# --------------------------------------------------------------------------- #
# Cinematic / round states
# --------------------------------------------------------------------------- #

func begin_cinematic() -> void:
	meter = maxf(0.0, meter - ULTIMATE_COST)
	ultimate_cooldown = ULTIMATE_COOLDOWN
	state_name = "cinematic"
	state_ticks = 0
	move = {}
	vx = 0.0
	vy = 0.0
	buffered_press = 0
	_sync_derived()


func end_cinematic() -> void:
	if state_name != "cinematic":
		return
	state_name = "idle" if grounded else "air"
	state_ticks = 0
	invuln_ticks = maxi(invuln_ticks, 18)
	_sync_derived()


func start_intro() -> void:
	state_name = "intro"
	state_ticks = 0
	move = {}
	vx = 0.0
	vy = 0.0
	buffered_press = 0
	buffer_timer = 0
	_sync_derived()


func enter_win() -> void:
	state_name = "win"
	state_ticks = 0
	vx = 0.0
	vy = 0.0
	move = {}
	buffered_press = 0
	_sync_derived()


func add_combo(damage: float) -> void:
	combo_hits = combo_hits + 1
	combo_damage += damage
	combo_timer = 90
	if combo_hits > max_combo_this_round:
		max_combo_this_round = combo_hits
	_sync_derived()

# --------------------------------------------------------------------------- #
# Queries (AI / abilities / HUD)
# --------------------------------------------------------------------------- #

func get_move(move_id_value: String) -> Dictionary:
	if _moves.has(move_id_value):
		return _moves[move_id_value]
	return {}


func current_move() -> Dictionary:
	return move


## Legality/affordability gate used by abilities that start a move directly.
func can_start(move_def: Dictionary) -> bool:
	if move_def.is_empty() or not fully_actionable:
		return false
	if grounded and not bool(move_def.get("ground_ok", true)):
		return false
	if not grounded and not bool(move_def.get("air_ok", false)):
		return false
	if int(cooldowns.get(str(move_def.get("id", "")), 0)) > 0:
		return false
	if meter < float(move_def.get("cost", 0.0)):
		return false
	return true


## World-space hitbox for the currently active, not-yet-used window, or {}.
## `knockback` stays fighter-local; callers flip x by this fighter's facing.
func hitbox_now() -> Dictionary:
	if state_name != "attack" or move.is_empty():
		return {}
	var hits: Array = move.get("hits", [])
	for hit_value in hits:
		if not (hit_value is Dictionary):
			continue
		var hit: Dictionary = hit_value
		var hit_id := str(hit.get("id", ""))
		if used_hits.has(hit_id):
			continue
		if move_tick < int(hit.get("start", 0)) or move_tick > int(hit.get("end", 0)):
			continue
		var offset := _triple(hit.get("offset", []), [0.9, 1.0, 0.0])
		var knockback := _triple(hit.get("knockback", []), [0.0, 0.0, 0.0])
		return {
			"id": hit_id,
			"x": x + offset[0] * float(facing),
			"y": y + offset[1],
			"z": z + offset[2],
			"radius": float(hit.get("radius", 0.4)),
			"damage": float(hit.get("damage", 0.0)),
			"hit_level": str(hit.get("hit_level", "mid")),
			"hitstun": int(hit.get("hitstun", 18)),
			"blockstun": int(hit.get("blockstun", 10)),
			"hitstop": int(hit.get("hitstop", 5)),
			"knockback": {"x": knockback[0], "y": knockback[1], "z": knockback[2]},
			"launch": bool(hit.get("launch", false)),
			"guard_damage": float(hit.get("guard_damage", 8.0)),
			"impact": str(hit.get("impact", "fist")),
		}
	return {}


func cooldown_info() -> Array:
	var out: Array = []
	for special_value in _specials:
		var special_id := str(special_value)
		if not _moves.has(special_id):
			continue
		var special_move: Dictionary = _moves[special_id]
		var remaining := int(cooldowns.get(special_id, 0))
		out.append({
			"id": special_id,
			"remaining": remaining,
			"total": int(special_move.get("cooldown", 0)),
			"ready": remaining <= 0 and meter >= float(special_move.get("cost", 0.0)),
		})
	return out


## Strict snapshot for tests/debug API (mirrors TS snapshot field names).
func snapshot() -> Dictionary:
	return {
		"index": index,
		"state": state_name,
		"health": health,
		"meter": meter,
		"guard": guard,
		"x": x,
		"y": y,
		"vx": vx,
		"vy": vy,
		"facing": facing,
		"move": move_id,
		"moveTick": move_tick,
		"comboHits": combo_hits,
		"transformed": transformed,
		"roundsWon": rounds_won,
	}


func state_text() -> String:
	var keys: Array = STATE_KEYS.duplicate()
	keys.sort()
	var parts: Array = []
	for key in keys:
		var value: Variant = state.get(key, null)
		if value is float:
			parts.append("%s=%.6f" % [str(key), value])
		else:
			parts.append("%s=%s" % [str(key), str(value)])
	return "|".join(parts)


func set_modifiers(source: Dictionary) -> void:
	modifiers = DEFAULT_MODIFIERS.duplicate(true)
	var aliases := {
		"energy_cost_multiplier": "energyCostMultiplier",
		"cooldown_multiplier": "cooldownMultiplier",
		"defense_multiplier": "defenseMultiplier",
		"mobility_multiplier": "mobilityMultiplier",
		"special_power_multiplier": "specialPowerMultiplier",
		"meter_gain_multiplier": "meterGainMultiplier",
		"combo_capacity": "comboCapacity",
	}
	for key in aliases.keys():
		var alias: String = aliases[key]
		if source.has(key):
			modifiers[key] = source[key]
		elif source.has(alias):
			modifiers[key] = source[alias]

# --------------------------------------------------------------------------- #
# Events / sync / helpers
# --------------------------------------------------------------------------- #

func _push_event(event_type: String, move_id_value: String = "") -> void:
	events.append({
		"type": event_type,
		"x": x,
		"y": y,
		"z": z,
		"facing": facing,
		"move_id": move_id_value,
		# TS payload spelling, so a straight Battle port can read either key.
		"moveId": move_id_value,
	})


## Battle drains these and forwards them as `fighterEvent` bus payloads.
func drain_events() -> Array:
	var out := events
	events = []
	return out


func _sync_derived() -> void:
	state["max_health"] = max_health
	state["move_id"] = move_id
	state["energy"] = float(state.get("meter", 0.0))
	state["grounded"] = grounded
	state["airborne"] = airborne
	state["crouching"] = crouching
	state["blocking"] = blocking
	state["knockdown_ticks"] = knockdown_ticks
	if not transformed:
		state["transform_ticks_left"] = 0


func _held_dir_x() -> float:
	var frame := last_input
	var left_held := SimInput.is_held(frame, SimConst.BTN.LEFT)
	var right_held := SimInput.is_held(frame, SimConst.BTN.RIGHT)
	if left_held and not right_held:
		return -1.0
	if right_held and not left_held:
		return 1.0
	# Both/neither: the analog axis decides (gamepad/touch parity with TS dirX).
	return SimInput.dir_x(frame)


func _held_dir_y() -> float:
	var frame := last_input
	var up_held := SimInput.is_held(frame, SimConst.BTN.UP)
	var down_held_bit := SimInput.is_held(frame, SimConst.BTN.DOWN)
	if down_held_bit and not up_held:
		return 1.0
	if up_held and not down_held_bit:
		return -1.0
	return SimInput.dir_y(frame)


static func _approach(value: float, target: float, delta: float) -> float:
	if value < target:
		return minf(value + delta, target)
	return maxf(value - delta, target)


static func _contains_id(entries: Array, candidate_id: String) -> bool:
	for entry in entries:
		if str((entry as Dictionary).get("id", "")) == candidate_id:
			return true
	return false


static func _min_hit_start(hits: Array) -> int:
	var found := -1
	for hit_value in hits:
		if not (hit_value is Dictionary):
			continue
		var start := int((hit_value as Dictionary).get("start", 0))
		if found < 0 or start < found:
			found = start
	return found


static func _max_hit_end(hits: Array) -> int:
	var found := 0
	for hit_value in hits:
		if not (hit_value is Dictionary):
			continue
		var end := int((hit_value as Dictionary).get("end", 0))
		if end > found:
			found = end
	return found


static func _num_field(source: Dictionary, camel: String, snake: String, fallback: float) -> float:
	if source.has(camel):
		return float(source[camel])
	if source.has(snake):
		return float(source[snake])
	return fallback


static func _flag(source: Dictionary, camel: String, snake: String, fallback: bool) -> bool:
	if source.has(camel):
		return bool(source[camel])
	if source.has(snake):
		return bool(source[snake])
	return fallback


static func _triple(source: Variant, fallback: Array) -> Array:
	var fx := float(fallback[0]) if fallback.size() > 0 else 0.0
	var fy := float(fallback[1]) if fallback.size() > 1 else 0.0
	var fz := float(fallback[2]) if fallback.size() > 2 else 0.0
	if source is Array:
		var values: Array = source
		return [
			float(values[0]) if values.size() > 0 else fx,
			float(values[1]) if values.size() > 1 else fy,
			float(values[2]) if values.size() > 2 else fz,
		]
	if source is Dictionary:
		var values: Dictionary = source
		return [float(values.get("x", fx)), float(values.get("y", fy)), float(values.get("z", fz))]
	if source is Vector3:
		var vector: Vector3 = source
		return [vector.x, vector.y, vector.z]
	return [fx, fy, fz]


static func _int_pair(source: Variant) -> Array:
	if source is Array:
		var values: Array = source
		if values.size() >= 2:
			return [int(values[0]), int(values[1])]
	return []


static func _string_array(source: Variant) -> Array:
	var out: Array = []
	if source is Array:
		for value in (source as Array):
			out.append(str(value))
	elif source is String:
		if source != "":
			out.append(str(source))
	return out
