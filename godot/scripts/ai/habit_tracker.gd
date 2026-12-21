class_name HabitTracker
extends RefCounted
## Player-habit model — port of src/ai/Tracking.ts.
##
## The CPU never reads the player's private inputs. It learns from observable
## state transitions (blocking, jumping, attack starts/ends, wakeup actions) and
## keeps exponentially weighted windows so adaptation is visible inside a single
## round without becoming a perfect one-frame download of the player.
##
## Units (all fields exposed by summary(), snake_case per CONTRACTS):
## - aggression / block_frequency / whiff_rate / stationary_ratio: 0..1
## - jump_frequency / attack_frequency / projectile_frequency: events per 100 ticks
## - preferred_range: world units (fighter-centre distance)
## - parry_timing: average ticks the player guards before our attack becomes
##   active; positive = early, negative = late
## - reversal_frequency: 0..1, share of knockdown wakeups followed by an attack
## - confidence: 0..1, saturates after ~4 s of observations
##
## Window lengths are the exponential alphas from the TS source (roughly 1.5-3 s
## of visible adaptation), so behaviour changes within a round but never snaps.
##
## reset() = new match: habits are cleared. begin_round() = round transition:
## transition memory is dropped, learned rates are preserved.

const ALPHA_AGGRESSION := 1.0 / 90.0
const ALPHA_BLOCK := 1.0 / 120.0
const ALPHA_CROUCH_BLOCK := 1.0 / 120.0
const ALPHA_STATIONARY := 1.0 / 180.0
const ALPHA_EVENT_RATE := 1.0 / 130.0
const ALPHA_RANGE := 0.18
const ALPHA_WHIFF := 0.16
const ALPHA_PARRY_TIMING := 0.18
const ALPHA_PARRY_RATE := 0.14
const ALPHA_REVERSAL := 0.28

const BTN_DOWN := SimConst.BTN.DOWN
const BTN_BLOCK := SimConst.BTN.BLOCK

## Tick counters and learned rates. Private: read through summary().
var _ticks := 0
var _prev: Dictionary = {}
var _enemy_attack: Dictionary = {}
var _our_attack: Dictionary = {}
var _enemy_knockdown_end_tick := -1
var _pending_reversal_check_tick := -1
var _reversal_detected := false

var _aggression := 0.5
var _block := 0.28
var _crouch_block := 0.45
var _stationary := 0.3
var _jump_rate := 0.004
var _attack_rate := 0.02
var _projectile_rate := 0.002
var _range := 2.3
var _whiff := 0.25
var _parry_timing := 5.0
var _parry_rate := 0.08
var _reversal := 0.08


# ---------------------------------------------------------------------------
# Tolerant state readers (FighterSim state Dictionaries, camelCase or snake)
# ---------------------------------------------------------------------------

static func _read(src: Dictionary, keys: Array, fallback: Variant) -> Variant:
	for key in keys:
		if src.has(key) and src[key] != null:
			return src[key]
	return fallback


static func _rf(src: Dictionary, keys: Array, fallback: float) -> float:
	var v: Variant = _read(src, keys, null)
	if v is int or v is float:
		return float(v)
	return fallback


static func _ri(src: Dictionary, keys: Array, fallback: int) -> int:
	var v: Variant = _read(src, keys, null)
	if v is int or v is float:
		return int(v)
	return fallback


static func _rs(src: Dictionary, keys: Array, fallback: String) -> String:
	var v: Variant = _read(src, keys, null)
	if v is String or v is StringName:
		return str(v)
	return fallback


static func _rb(src: Dictionary, keys: Array, fallback: bool) -> bool:
	var v: Variant = _read(src, keys, null)
	if v is bool:
		return v
	if v is int or v is float:
		return float(v) != 0.0
	return fallback


static func _is_struck(state: String) -> bool:
	return state == "hitstun" or state == "launched" or state == "knockdown"


# ---------------------------------------------------------------------------
# Observation
# ---------------------------------------------------------------------------

## Feed exactly one observation per simulation tick, before the AI decides.
## `self_state` / `enemy_state` are FighterSim public state Dictionaries.
func observe(self_state: Dictionary, enemy_state: Dictionary, tick: int) -> void:
	_ticks += 1
	var prev := _prev

	var enemy_state_name := _rs(enemy_state, ["state"], "idle")
	var enemy_vx := _rf(enemy_state, ["vx"], 0.0)
	var enemy_facing := int(_rf(enemy_state, ["facing"], 1.0))
	var enemy_grounded := _rb(enemy_state, ["grounded"], true)
	var enemy_crouching := _rb(enemy_state, ["crouching"], false)
	var enemy_move_id := _rs(enemy_state, ["move_id", "moveId"], "")
	var enemy_held := _ri(enemy_state, ["held"], 0)
	var enemy_ability := _rs(enemy_state, ["move_ability", "moveAbility", "ability"], "")
	var enemy_move_kind := _rs(enemy_state, ["move_kind", "moveKind", "kind"], "")
	var self_health := _rf(self_state, ["health"], 1000.0)
	var self_state_name := _rs(self_state, ["state"], "idle")
	var self_move_id := _rs(self_state, ["move_id", "moveId"], "")
	var self_move_tick := _ri(self_state, ["move_tick", "moveTick"], 0)
	var self_move_startup := _ri(self_state, ["move_startup", "moveStartup"], 0)
	var self_blockstun := _ri(self_state, ["blockstun_ticks", "blockstunTicks", "blockstun"], 0)
	var self_parry_cd := _ri(self_state, ["parry_cooldown", "parryCooldown"], 0)
	var enemy_parry_cd := _ri(enemy_state, ["parry_cooldown", "parryCooldown"], 0)
	var enemy_vz := _rf(enemy_state, ["vz"], 0.0)
	var offset_x := _rf(enemy_state, ["x"], 0.0) - _rf(self_state, ["x"], 0.0)
	var distance := absf(offset_x)
	var self_struck := _is_struck(self_state_name)
	var prev_self_struck := _is_struck(_rs(prev, ["self_state"], "")) if not prev.is_empty() else false

	# --- aggression / guard / passivity ------------------------------------
	var advancing := enemy_vx * float(enemy_facing) > 0.5
	var attacking := enemy_state_name == "attack" or enemy_state_name == "dash" or enemy_state_name == "charge"
	var aggressive_now := 1.0 if (advancing or attacking) else 0.0
	_aggression += (aggressive_now - _aggression) * ALPHA_AGGRESSION

	var blocking := enemy_state_name == "block"
	_block += ((1.0 if blocking else 0.0) - _block) * ALPHA_BLOCK
	if blocking:
		var crouching := enemy_crouching or (enemy_held & BTN_DOWN) != 0
		_crouch_block += ((1.0 if crouching else 0.0) - _crouch_block) * ALPHA_CROUCH_BLOCK

	var stationary := (enemy_state_name == "idle" or enemy_state_name == "crouch") and absf(enemy_vx) < 0.25
	_stationary += ((1.0 if stationary else 0.0) - _stationary) * ALPHA_STATIONARY

	var prev_enemy_grounded := _rb(prev, ["enemy_grounded"], false)
	var prev_enemy_state := _rs(prev, ["enemy_state"], "")
	var prev_enemy_move_id := _rs(prev, ["enemy_move_id"], "")
	var jump_started := (not prev.is_empty()) and prev_enemy_grounded and (not enemy_grounded) \
		and enemy_state_name != "launched" and enemy_state_name != "hitstun"
	_jump_rate += ((1.0 if jump_started else 0.0) - _jump_rate) * ALPHA_EVENT_RATE

	var attack_started := enemy_state_name == "attack" \
		and (prev.is_empty() or prev_enemy_state != "attack" or prev_enemy_move_id != enemy_move_id)
	_attack_rate += ((1.0 if attack_started else 0.0) - _attack_rate) * ALPHA_EVENT_RATE

	var fired_projectile := attack_started and MoveKnowledge.is_projectile_ability(enemy_ability)
	_projectile_rate += ((1.0 if fired_projectile else 0.0) - _projectile_rate) * ALPHA_EVENT_RATE

	if attack_started:
		# A chain keeps the attacker in the attack state; close the previous
		# swing's whiff sample before opening the next one.
		if not _enemy_attack.is_empty() and str(_enemy_attack.get("move_id", "")) != enemy_move_id:
			if not bool(_enemy_attack.get("projectile", false)):
				_sample_whiff(not bool(_enemy_attack.get("connected", false)))
		_enemy_attack = {"move_id": enemy_move_id, "connected": false, "projectile": fired_projectile}

		# Projectiles and ultimates say little about neutral spacing.
		var is_neutral_attack := enemy_move_kind == "normal" or (enemy_move_kind == "special" and enemy_ability == "")
		if is_neutral_attack:
			_range += (clampf(distance, 0.5, 8.0) - _range) * ALPHA_RANGE

	if not _enemy_attack.is_empty() and not prev.is_empty():
		var prev_self_health := _rf(prev, ["self_health"], self_health)
		var prev_self_blockstun := _ri(prev, ["self_blockstun"], 0)
		var prev_self_parry := _ri(prev, ["self_parry_cd"], 0)
		var health_drop := self_health < prev_self_health
		var blockstun_rise := self_blockstun > prev_self_blockstun
		var entered_stun := self_struck and not prev_self_struck
		var we_parried := self_parry_cd > prev_self_parry + 10
		if health_drop or blockstun_rise or entered_stun or we_parried:
			_enemy_attack["connected"] = true

	if not prev.is_empty() and prev_enemy_state == "attack" and enemy_state_name != "attack":
		if not _enemy_attack.is_empty():
			if not bool(_enemy_attack.get("projectile", false)):
				_sample_whiff(not bool(_enemy_attack.get("connected", false)))
			_enemy_attack = {}

	# --- Our attacks: guard timing and parry rate ---------------------------
	var our_attack_started := self_state_name == "attack" \
		and (prev.is_empty() or _rs(prev, ["self_state"], "") != "attack" or _rs(prev, ["self_move_id"], "") != self_move_id)
	var our_attack_ended := not _our_attack.is_empty() \
		and (self_state_name != "attack" or self_move_id != str(_our_attack.get("move_id", "")))

	if our_attack_ended:
		_parry_rate += ((1.0 if bool(_our_attack.get("parried", false)) else 0.0) - _parry_rate) * ALPHA_PARRY_RATE
		_our_attack = {}

	var prev_enemy_parry := _ri(prev, ["enemy_parry_cd"], enemy_parry_cd)
	var enemy_parried := (not prev.is_empty()) and enemy_parry_cd > prev_enemy_parry + 10
	if enemy_parried and not _our_attack.is_empty():
		_our_attack["parried"] = true
		# A parry implies near-perfect defensive timing; nudge the habit toward
		# "tight" without discarding the observed guard-lead history.
		_parry_timing += (1.0 - _parry_timing) * (ALPHA_PARRY_TIMING * 0.5)

	if our_attack_started:
		_our_attack = {"move_id": self_move_id, "startup": self_move_startup, "parried": false}

	if not _our_attack.is_empty() and not prev.is_empty() \
		and _rs(prev, ["enemy_state"], "") != "block" and enemy_state_name == "block":
		var lead := float(int(_our_attack.get("startup", 0)) - self_move_tick)
		_parry_timing += (clampf(lead, -8.0, 20.0) - _parry_timing) * ALPHA_PARRY_TIMING

	# --- Wakeup reversals --------------------------------------------------
	if not prev.is_empty() and prev_enemy_state == "knockdown" and enemy_state_name != "knockdown":
		_enemy_knockdown_end_tick = _ticks
		_pending_reversal_check_tick = _ticks + 12
		_reversal_detected = false
	if enemy_state_name == "attack" and _enemy_knockdown_end_tick >= 0 and _ticks - _enemy_knockdown_end_tick <= 12:
		_reversal_detected = true
	if _pending_reversal_check_tick >= 0 and _ticks >= _pending_reversal_check_tick:
		_reversal += ((1.0 if _reversal_detected else 0.0) - _reversal) * ALPHA_REVERSAL
		_pending_reversal_check_tick = -1

	_prev = {
		"tick": tick,
		"self_state": self_state_name,
		"self_move_id": self_move_id,
		"self_health": self_health,
		"self_blockstun": self_blockstun,
		"self_parry_cd": self_parry_cd,
		"enemy_state": enemy_state_name,
		"enemy_move_id": enemy_move_id,
		"enemy_grounded": enemy_grounded,
		"enemy_y": _rf(enemy_state, ["y"], 0.0),
		"enemy_vx": enemy_vx,
		"enemy_vz": enemy_vz,
		"enemy_parry_cd": enemy_parry_cd,
	}


func _sample_whiff(whiffed: bool) -> void:
	_whiff += ((1.0 if whiffed else 0.0) - _whiff) * ALPHA_WHIFF


## Clear per-round transition memory while preserving learned rates.
func begin_round() -> void:
	_prev = {}
	_enemy_attack = {}
	_our_attack = {}
	_enemy_knockdown_end_tick = -1
	_pending_reversal_check_tick = -1
	_reversal_detected = false


## New match: everything, including learned habits, goes back to priors.
func reset() -> void:
	_ticks = 0
	_aggression = 0.5
	_block = 0.28
	_crouch_block = 0.45
	_stationary = 0.3
	_jump_rate = 0.004
	_attack_rate = 0.02
	_projectile_rate = 0.002
	_range = 2.3
	_whiff = 0.25
	_parry_timing = 5.0
	_parry_rate = 0.08
	_reversal = 0.08
	begin_round()


## Fresh copy; safe for HUD/debug readback (never mutate the tracker's state).
func summary() -> Dictionary:
	return {
		"ticks": _ticks,
		"aggression": clampf(_aggression, 0.0, 1.0),
		"block_frequency": clampf(_block, 0.0, 1.0),
		"jump_frequency": clampf(_jump_rate * 100.0, 0.0, 20.0),
		"preferred_range": clampf(_range, 0.5, 8.0),
		"whiff_rate": clampf(_whiff, 0.0, 1.0),
		"parry_timing": clampf(_parry_timing, -8.0, 20.0),
		"parry_rate": clampf(_parry_rate, 0.0, 1.0),
		"attack_frequency": clampf(_attack_rate * 100.0, 0.0, 20.0),
		"crouch_block_ratio": clampf(_crouch_block, 0.0, 1.0),
		"stationary_ratio": clampf(_stationary, 0.0, 1.0),
		"projectile_frequency": clampf(_projectile_rate * 100.0, 0.0, 20.0),
		"reversal_frequency": clampf(_reversal, 0.0, 1.0),
		"confidence": clampf(float(_ticks) / 240.0, 0.0, 1.0),
	}
