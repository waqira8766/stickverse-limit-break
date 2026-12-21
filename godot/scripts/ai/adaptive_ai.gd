class_name AdaptiveAI
extends RefCounted
## Adaptive CPU controller — port of src/ai/AdaptiveAI.ts (+ Tracking/MoveKnowledge).
##
## Design contract (unchanged from the TS source):
## - Reads Battle/Fighter state only; never mutates combat, AI or ability state.
## - Emits the same BTN bitmask a human uses. `pressed` here is the derived edge
##   (the TS version latched and let InputManager derive it), so the controller is
##   self-contained: `held`, `pressed`, `dir_x`, `dir_y` (+ `dirX`/`dirY` aliases
##   for SimInput.make()).
## - All timing is integer simulation ticks. The only randomness is this
##   instance's seeded Rng; no randi()/randf()/Time/time reads anywhere.
## - Reaction latency is a ring buffer of enemy snapshots, so the CPU cannot see a
##   jump or a whiff on its first frame.
##
## YUKA SUBSTITUTION
## The TS build planned spacing with Yuka 0.7.8 (Vehicle + ArriveBehavior +
## FleeBehavior + ObstacleAvoidanceBehavior). Godot has no Yuka port and AGENTS.md
## forbids unnecessary dependencies, so `_steer_intent()` reproduces the same
## INTENT analytically and deterministically: an arrive pull toward the desired
## stand-off X (deceleration radius 0.55), a weighted flee push away from the
## nearest wall inside a 1.7-unit margin, and a hard clamp to
## [Arena.MIN_X + 0.35, Arena.MAX_X - 0.35]. The emitted *direction* is
## displacement-driven exactly like the TS `steer()` (0.06 deadband), because the
## arrive deceleration curve made close-range movement crawl. Movement targets are
## clamped to [MIN_X + 0.7, MAX_X - 0.7] in `_movement_dir()`, matching the TS
## stand-off clamp. No world, entity manager or clock exists; nothing runs outside
## the fixed 60 Hz tick.

# Arena / physics values that SimConst does not (yet) expose. ARENA.minZ/maxZ and
# PHYSICS.gravity are identical to src/core/constants.ts.
const ARENA_MIN_X := SimConst.Arena.MIN_X
const ARENA_MAX_X := SimConst.Arena.MAX_X
const ARENA_MIN_Z := -2.6
const ARENA_MAX_Z := 2.6
const GRAVITY := -34.0
const ULTIMATE_COST := SimConst.Fight.ULTIMATE_COST
const WAKEUP_TICKS := SimConst.Fight.WAKEUP_TICKS
const TRANSFORM_COST := SimConst.Fight.TRANSFORM_METER_COST
const ROUND_SECONDS := SimConst.Fight.ROUND_SECONDS

const BTN_LEFT := SimConst.BTN.LEFT
const BTN_RIGHT := SimConst.BTN.RIGHT
const BTN_UP := SimConst.BTN.UP
const BTN_DOWN := SimConst.BTN.DOWN
const BTN_LIGHT := SimConst.BTN.LIGHT
const BTN_HEAVY := SimConst.BTN.HEAVY
const BTN_SPECIAL1 := SimConst.BTN.SPECIAL1
const BTN_BLOCK := SimConst.BTN.BLOCK
const BTN_DASH := SimConst.BTN.DASH
const BTN_CHARGE := SimConst.BTN.CHARGE
const BTN_ULTIMATE := SimConst.BTN.ULTIMATE
const BTN_TRANSFORM := SimConst.BTN.TRANSFORM

const ACTION_BITS := BTN_UP | BTN_LIGHT | BTN_HEAVY | SimConst.BTN.SPECIAL1 | SimConst.BTN.SPECIAL2 \
	| SimConst.BTN.SPECIAL3 | SimConst.BTN.SPECIAL4 | BTN_BLOCK | BTN_DASH | BTN_CHARGE \
	| BTN_ULTIMATE | BTN_TRANSFORM
const DIR_BITS := BTN_LEFT | BTN_RIGHT | BTN_DOWN | BTN_UP
const ALLOWED_BITS := ACTION_BITS | BTN_LEFT | BTN_RIGHT | BTN_DOWN

const WALL_MARGIN := 1.7
const ACTIONABLE_STATES: Array = ["idle", "walk", "run", "crouch", "block", "charge"]
const LOCKED_STATES: Array = ["hitstun", "launched", "transform", "cinematic", "ko", "intro", "win"]

const NO_THREAT := {
	"kind": "none",
	"eta": INF,
	"guard": "stand",
	"key": "",
	"damage": 0.0,
	"launch": false,
}

var side := 0
var difficulty := "standard"
var profile: Dictionary = {}

var _rng: Rng
var _tracker: HabitTracker
var _history: Array = []
var _plan: Dictionary = {}
var _last_raw: Dictionary = {}
var _deferred_press := 0

var _last_world_tick := -1
var _last_round := -1
var _habit_cache: Dictionary = {}
var _reaction_offset := 0
var _next_reaction_roll := 0
var _next_think_tick := 0

var _ultimate_ready_tick := -1
var _ultimate_wait_target := 40
var _last_transform_attempt := -999
var _last_special_tick := -999
var _ultimate_imminent := false
var _blocked_streak := 0

var _defended_threat_key := ""
var _defense_roll: Dictionary = {"block": true, "parry": false, "mistake": false}
var _enemy_attack_serial := 0
var _last_enemy_attack_move := ""
var _last_enemy_was_attacking := false

var _wakeup_handled := false
var _wakeup_pressed := false
var _wakeup_press_at := 0
var _wakeup_press_mask := 0
var _wakeup_reversal := false
var _was_knockdown := false

var _round_timer_ticks := ROUND_SECONDS * 60

var _active_book: Dictionary = {}
var _self_def: Dictionary = {}
var _enemy_def: Dictionary = {}
var _self_book: Dictionary = {}
var _enemy_book: Dictionary = {}

# Re-anchored steering state (the Yuka Vehicle's place in the TS build).
var _steer_vx := 0.0


# ---------------------------------------------------------------------------
# Construction / lifecycle
# ---------------------------------------------------------------------------

## TS signature: (side, difficulty, rngOrSeed, profileOverrides).
func _init(
	p_side: int = 0,
	p_difficulty: String = "standard",
	rng_or_seed: Variant = null,
	overrides: Dictionary = {},
) -> void:
	side = 0 if p_side == 0 else 1
	difficulty = p_difficulty if AiProfiles.has_profile(p_difficulty) else "standard"
	profile = AiProfiles.with_overrides(difficulty, overrides)
	if rng_or_seed is Rng:
		_rng = rng_or_seed
	elif rng_or_seed == null:
		_rng = Rng.new("ai:%d:%s" % [side, difficulty])
	else:
		_rng = Rng.new(rng_or_seed)
	_tracker = HabitTracker.new()
	_habit_cache = _tracker.summary()
	_last_raw = _neutral()
	_round_timer_ticks = ROUND_SECONDS * 60


func label() -> String:
	return "CPU %s" % str(profile.get("label", "Standard"))


## Learned player habits (fresh copy; safe for HUD/debug readback).
func habits() -> Dictionary:
	return _tracker.summary()


func current_plan_kind() -> String:
	return str(_plan.get("kind", "")) if not _plan.is_empty() else ""


## Supply fighter definitions (godot/data/fighters/*.json dicts). Optional: the
## AI also reads `battle["definitions"]`, `self_state["definition"]` and
## `enemy_state["definition"]`, and falls back to a generic kit so it never
## crashes during early integration.
func set_definitions(self_definition: Dictionary, enemy_definition: Dictionary) -> void:
	_self_def = self_definition
	_enemy_def = enemy_definition
	_self_book = MoveKnowledge.build(_self_def)
	_enemy_book = MoveKnowledge.build(_enemy_def)


## New match: clears plan, observation history and learned habits.
func reset() -> void:
	_plan = {}
	_history = []
	_last_raw = _neutral()
	_deferred_press = 0
	_last_world_tick = -1
	_last_round = -1
	_reaction_offset = 0
	_next_reaction_roll = 0
	_next_think_tick = 0
	_ultimate_ready_tick = -1
	_ultimate_wait_target = 40
	_last_transform_attempt = -999
	_last_special_tick = -999
	_ultimate_imminent = false
	_blocked_streak = 0
	_defended_threat_key = ""
	_defense_roll = {"block": true, "parry": false, "mistake": false}
	_enemy_attack_serial = 0
	_last_enemy_attack_move = ""
	_last_enemy_was_attacking = false
	_wakeup_handled = false
	_wakeup_pressed = false
	_wakeup_press_at = 0
	_wakeup_press_mask = 0
	_wakeup_reversal = false
	_was_knockdown = false
	_round_timer_ticks = ROUND_SECONDS * 60
	_steer_vx = 0.0
	_tracker.reset()
	_habit_cache = _tracker.summary()


func _begin_round(battle: Dictionary, self_state: Dictionary) -> void:
	_last_round = _b_int(battle, ["round"], 1)
	_plan = {}
	_history = []
	_tracker.begin_round()
	_next_think_tick = _b_int(battle, ["tick"], 0)
	_ultimate_ready_tick = -1
	_ultimate_wait_target = 40
	_last_transform_attempt = -999
	_last_special_tick = -999
	_ultimate_imminent = false
	_blocked_streak = 0
	_defended_threat_key = ""
	_defense_roll = {"block": true, "parry": false, "mistake": false}
	_enemy_attack_serial = 0
	_last_enemy_attack_move = ""
	_last_enemy_was_attacking = false
	_wakeup_handled = false
	_wakeup_pressed = false
	_wakeup_press_at = 0
	_wakeup_press_mask = 0
	_wakeup_reversal = false
	_was_knockdown = false
	_round_timer_ticks = _b_int(battle, ["round_timer_ticks", "roundTimerTicks"], ROUND_SECONDS * 60)
	_deferred_press = 0
	_last_raw = _neutral()
	_steer_vx = 0.0
	_reanchor_steering(float(self_state.get("x", 0.0)))


# ---------------------------------------------------------------------------
# Tick entry point
# ---------------------------------------------------------------------------

## Call exactly once per fixed 60 Hz tick. `battle` supplies tick/phase/round/
## round timer/projectiles/zones; `self_state` and `enemy_state` are FighterSim
## public state Dictionaries (see CONTRACTS.md for the key list).
func tick(battle: Dictionary, self_state: Dictionary, enemy_state: Dictionary) -> Dictionary:
	var now := _b_int(battle, ["tick"], 0)
	if now < _last_world_tick:
		reset()
	if now == _last_world_tick and _last_world_tick >= 0:
		return _last_raw.duplicate()
	_last_world_tick = now

	_resolve_definitions(battle, self_state, enemy_state)

	if not _b_bool(battle, ["fighters_ready", "fightersReady"], true):
		return _commit_neutral()

	var cinematic: Variant = battle.get("cinematic", null)
	var has_cinematic := false
	if cinematic is Dictionary:
		var cinematic_dict: Dictionary = cinematic
		has_cinematic = not cinematic_dict.is_empty()
	elif cinematic is bool:
		has_cinematic = bool(cinematic)
	var phase := _b_str(battle, ["phase"], "fight")
	var self_state_name := _state_of(self_state)
	if phase != "fight" or has_cinematic \
		or self_state_name == "ko" or self_state_name == "win" or self_state_name == "intro":
		_plan = {}
		_history = []
		_wakeup_handled = false
		_was_knockdown = false
		return _commit_neutral()

	if _last_round != _b_int(battle, ["round"], 1):
		_begin_round(battle, self_state)

	_refresh_reaction_delay(now)

	_round_timer_ticks = _b_int(battle, ["round_timer_ticks", "roundTimerTicks"], ROUND_SECONDS * 60)
	var self_v := _view(self_state, _self_book, _self_def, side)
	var enemy_v := _view(enemy_state, _enemy_book, _enemy_def, 1 - side)
	_ultimate_imminent = _is_ultimate_imminent(battle, self_v, enemy_v)
	_push_snapshot(now, self_v, enemy_v, battle)
	_tracker.observe(self_v, enemy_v, now)
	_habit_cache = _tracker.summary()

	var delayed := _delayed_snapshot()
	return _think(battle, self_v, enemy_v, delayed, now)


func _resolve_definitions(battle: Dictionary, self_state: Dictionary, enemy_state: Dictionary) -> void:
	if not _self_book.is_empty() and not _enemy_book.is_empty():
		return
	var defs: Array = []
	var raw_defs: Variant = battle.get("definitions", battle.get("fighter_definitions", null))
	if raw_defs is Array:
		defs = raw_defs
	if defs.size() >= 2:
		set_definitions(
			defs[side] if (defs[side] is Dictionary) else MoveKnowledge.fallback_definition(),
			defs[1 - side] if (defs[1 - side] is Dictionary) else MoveKnowledge.fallback_definition(),
		)
		return
	var own: Variant = self_state.get("definition", null)
	var other: Variant = enemy_state.get("definition", null)
	if own is Dictionary and other is Dictionary:
		set_definitions(own, other)
		return
	# Keep whatever half is known and fill the rest with the generic kit.
	if _self_book.is_empty():
		_self_def = own if own is Dictionary else MoveKnowledge.fallback_definition()
		_self_book = MoveKnowledge.build(_self_def)
	if _enemy_book.is_empty():
		_enemy_def = other if other is Dictionary else MoveKnowledge.fallback_definition()
		_enemy_book = MoveKnowledge.build(_enemy_def)
	set_definitions(_self_def, _enemy_def)


# ---------------------------------------------------------------------------
# Perception
# ---------------------------------------------------------------------------

func _refresh_reaction_delay(now: int) -> void:
	if now < _next_reaction_roll and _next_reaction_roll > 0:
		return
	var jitter := maxi(0, int(profile.get("reaction_jitter", 0)))
	_reaction_offset = _rng.int_in(-jitter, jitter + 1) if jitter > 0 else 0
	_next_reaction_roll = now + 90 + _rng.int_in(0, 90)


func _push_snapshot(tick_now: int, self_v: Dictionary, enemy_v: Dictionary, battle: Dictionary) -> void:
	var my_index := int(self_v["index"])
	var projectiles: Array = []
	for p in _b_arr(battle, ["projectiles", "projectile_list"]):
		if not (p is Dictionary):
			continue
		var projectile: Dictionary = p
		if int(projectile.get("owner", -1)) == my_index:
			continue
		projectiles.append({
			"id": int(projectile.get("id", 0)),
			"x": float(projectile.get("x", 0.0)),
			"y": float(projectile.get("y", 0.0)),
			"z": float(projectile.get("z", 0.0)),
			"vx": float(projectile.get("vx", 0.0)),
			"radius": float(projectile.get("radius", 0.3)),
			"life": float(projectile.get("life", 0.0)),
		})
	var zones: Array = []
	for z in _b_arr(battle, ["zones", "zone_list"]):
		if not (z is Dictionary):
			continue
		var zone: Dictionary = z
		if int(zone.get("owner", -1)) == my_index:
			continue
		zones.append({
			"id": int(zone.get("id", 0)),
			"x": float(zone.get("x", 0.0)),
			"y": float(zone.get("y", 0.0)),
			"radius": float(zone.get("radius", 1.0)),
			"age": float(zone.get("age", 0.0)),
			"delay": float(zone.get("delay", 1.0)),
		})
	_history.append({
		"tick": tick_now,
		"self": self_v,
		"enemy": enemy_v,
		"distance": absf(float(enemy_v["x"]) - float(self_v["x"])),
		"projectiles": projectiles,
		"zones": zones,
	})
	var max_history := maxi(48, int(profile.get("reaction_ticks", 19)) + int(profile.get("reaction_jitter", 5)) + 10)
	while _history.size() > max_history:
		_history.pop_front()


func _delayed_snapshot() -> Dictionary:
	if _history.is_empty():
		return {}
	var last: Dictionary = _history[_history.size() - 1]
	var delay := int(clampi(int(profile.get("reaction_ticks", 19)) + _reaction_offset, 0, _history.size() - 1))
	var picked: Dictionary = _history[_history.size() - 1 - delay]
	return picked if not picked.is_empty() else last


# ---------------------------------------------------------------------------
# Decision flow
# ---------------------------------------------------------------------------

func _think(battle: Dictionary, self_v: Dictionary, current_enemy: Dictionary, delayed: Dictionary, now: int) -> Dictionary:
	var book := _self_book
	var enemy_book := _enemy_book
	_active_book = book
	if delayed.is_empty():
		return _commit_neutral()
	var delayed_enemy: Dictionary = delayed["enemy"]

	# Track each new enemy swing so defence rolls are not re-rolled every tick
	# of the same attack.
	var enemy_attacking := str(delayed_enemy["state"]) == "attack"
	if enemy_attacking and (not _last_enemy_was_attacking or str(delayed_enemy["move_id"]) != _last_enemy_attack_move):
		_enemy_attack_serial += 1
	_last_enemy_was_attacking = enemy_attacking
	_last_enemy_attack_move = str(delayed_enemy["move_id"])

	var self_state_name := str(self_v["state"])
	if _is_locked_state(self_state_name):
		_plan = {}
		return _commit_neutral()

	if self_state_name == "knockdown":
		_plan = {}
		_was_knockdown = true
		if not _wakeup_handled:
			_wakeup_pressed = false
		return _wakeup_input(self_v, current_enemy, now)

	if _was_knockdown:
		_was_knockdown = false
		_wakeup_handled = false
		_wakeup_pressed = false
		# Guard the first few actionable ticks after a wakeup; a held button is
		# not enough because FighterSim only enters block on a fresh press.
		if _plan.is_empty() and self_state_name == "idle" and absf(float(current_enemy["x"]) - float(self_v["x"])) < 3.2:
			_plan = _block_plan(self_v, now, _guard_against_habits(), 10, false)

	if self_state_name == "attack" and (_plan.is_empty() or (str(_plan.get("kind", "")) != "attack" and str(_plan.get("kind", "")) != "special")):
		_plan = {}
		return _commit_neutral()
	if self_state_name == "dash" and _plan.is_empty():
		return _commit_neutral()
	if self_state_name == "block" and not _plan.is_empty() \
		and str(_plan.get("kind", "")) != "block" and str(_plan.get("kind", "")) != "guard_drop":
		_plan = {}
		return _commit_neutral()

	if not _plan.is_empty():
		_update_plan_state(self_v, delayed)

	if not _plan.is_empty() and not _is_plan_complete(_plan, self_v, now):
		var threat := _assess_threat(self_v, delayed, enemy_book, now)
		if str(threat["kind"]) != "none" and _can_interrupt_plan(_plan, self_v, now, threat):
			var defense := _choose_defense(self_v, delayed, threat, now)
			if not defense.is_empty():
				_plan = defense
		var plan_raw := _synthesize(self_v, delayed, now, book)
		_update_plan_state(self_v, delayed)
		return plan_raw

	if not _plan.is_empty():
		_finish_plan(now)
	if now < _next_think_tick:
		return _commit_neutral()

	var chosen := _choose_plan(battle, self_v, current_enemy, delayed, book, enemy_book, now)
	_plan = chosen
	if chosen.is_empty():
		return _commit_neutral()
	var raw := _synthesize(self_v, delayed, now, book)
	_update_plan_state(self_v, delayed)
	return raw


func _choose_plan(
	battle: Dictionary,
	self_v: Dictionary,
	current_enemy: Dictionary,
	delayed: Dictionary,
	book: Dictionary,
	enemy_book: Dictionary,
	now: int,
) -> Dictionary:
	var enemy: Dictionary = delayed["enemy"]
	var distance := absf(float(enemy["x"]) - float(self_v["x"]))
	var threat := _assess_threat(self_v, delayed, enemy_book, now)

	if str(threat["kind"]) != "none" and float(threat["eta"]) <= 14.0:
		var defense := _choose_defense(self_v, delayed, threat, now)
		if not defense.is_empty():
			return defense
		return _make_plan("neutral", now, {"expires_tick": now + 4, "note": "read"})

	if float(self_v["meter"]) < float(ULTIMATE_COST) or int(self_v["ultimate_cooldown"]) > 0:
		_ultimate_ready_tick = -1

	# A dropped guard cannot start normals. Spend a couple of ticks releasing the
	# button so the next decision can act.
	if bool(self_v["blocking"]):
		return _make_plan("guard_drop", now, {"expires_tick": now + 2, "note": "release guard"})

	var self_state_name := str(self_v["state"])
	if self_state_name == "attack" or self_state_name == "dash":
		return {}

	var preserving_ultimate := _ultimate_imminent and float(self_v["meter"]) >= float(ULTIMATE_COST)

	var ultimate := _maybe_ultimate(battle, self_v, current_enemy, now)
	if not ultimate.is_empty():
		return ultimate

	var transform := _maybe_transform(self_v, current_enemy, delayed, distance, preserving_ultimate, enemy_book, now)
	if not transform.is_empty():
		return transform

	# Wakeup meaty / combo continuation around a knocked-down or stunned foe.
	if str(current_enemy["state"]) == "knockdown" and str(enemy["state"]) == "knockdown":
		var meaty := _meaty_or_respect_reversal(self_v, current_enemy, book, now)
		if not meaty.is_empty():
			return meaty
	if (str(current_enemy["state"]) == "hitstun" or str(current_enemy["state"]) == "launched") \
		and not bool(current_enemy["invulnerable"]) \
		and distance <= float(book["heavy"]["reach"]) + 0.4:
		var follow: Dictionary = book["heavy"]
		if _lane_safe(book["fastest_punish"], self_v, enemy) and _can_connect(book["fastest_punish"], self_v, enemy, 1):
			follow = book["fastest_punish"]
		if _lane_safe(follow, self_v, enemy) and _can_connect(follow, self_v, enemy, 1) \
			and _rng.chance(0.55 + float(profile["aggression"]) * 0.4):
			return _attack_plan(self_v, follow, now, 1, "combo", book)

	var punish := _find_punish(self_v, enemy, distance, book, enemy_book, now)
	if not punish.is_empty() and _rng.chance(_punish_chance()):
		return punish

	if bool(enemy["airborne"]) and float(enemy["y"]) > 0.12 and float(enemy["y"]) < 2.5 and bool(self_v["grounded"]):
		var anti_air_chance := _anti_air_chance()
		if distance <= float(book["anti_air"]["reach"]) + 0.45 \
			and _lane_safe(book["anti_air"], self_v, enemy) \
			and _can_connect(book["anti_air"], self_v, enemy, 0) \
			and _rng.chance(anti_air_chance):
			return _attack_plan(self_v, book["anti_air"], now, 0, "anti-air", book)
		# Stay under the jump arc; ace/limit react to the landing point.
		if distance > float(book["anti_air"]["reach"]) and distance < 5.5:
			return _make_plan("spacing", now, {"expires_tick": now + 10, "rel_dir": 1, "note": "track jump"})

	# Neutral guard: a human does not press a button every few frames. Hold guard
	# for a beat when the opponent is close and not already punishable; this is
	# where most blocks/parries come from.
	if bool(self_v["grounded"]) and distance < 2.6 \
		and str(enemy["state"]) != "hitstun" and str(enemy["state"]) != "launched" \
		and str(enemy["state"]) != "knockdown" and not bool(enemy["invulnerable"]):
		var pressure := maxf(0.0, float(_habit_cache["aggression"]) - 0.45) * 0.4 * float(profile["adaptation"])
		var stance_chance := clampf(float(profile["defensive_bias"]) * 0.3 + pressure - float(profile["aggression"]) * 0.04, 0.0, 1.0)
		if _rng.chance(stance_chance):
			var guard := str(threat["guard"]) if str(threat["kind"]) == "melee" else _guard_against_habits()
			return _block_plan(self_v, now, guard, _rng.int_in(12, 24), false)

	var projectile := _maybe_projectile(self_v, enemy, distance, book, preserving_ultimate, now)
	if not projectile.is_empty():
		return projectile

	var special := _maybe_special(self_v, enemy, delayed, distance, book, preserving_ultimate, now)
	if not special.is_empty():
		return special

	var charge := _maybe_charge(self_v, enemy, distance, enemy_book, preserving_ultimate, now)
	if not charge.is_empty():
		return charge

	if bool(self_v["airborne"]):
		var air_attack := _choose_air_attack(self_v, enemy, distance, book)
		if not air_attack.is_empty():
			return _attack_plan(self_v, air_attack, now, 0, "air", book)
		return _make_plan("spacing", now, {"expires_tick": now + 10, "rel_dir": 1, "note": "air drift"})

	var melee := _maybe_melee(self_v, enemy, distance, book, now)
	if not melee.is_empty():
		return melee

	var jump_in := _maybe_jump_in(self_v, enemy, distance, now)
	if not jump_in.is_empty():
		return jump_in

	var dash_in := _maybe_dash_in(self_v, enemy, distance, now)
	if not dash_in.is_empty():
		return dash_in

	return _spacing_plan(self_v, enemy, distance, book, now)


# ---------------------------------------------------------------------------
# Threat assessment / defence
# ---------------------------------------------------------------------------

func _assess_threat(self_v: Dictionary, delayed: Dictionary, enemy_book: Dictionary, now: int) -> Dictionary:
	var enemy: Dictionary = delayed["enemy"]
	var distance := absf(float(enemy["x"]) - float(self_v["x"]))
	# The snapshot is a perception-delayed observation; eta must be counted from
	# the real elapsed time, otherwise every block is late by the full reaction
	# delay and quick attacks become unblockable to the CPU.
	var perceived_lag := float(maxi(0, now - int(delayed["tick"])))
	var best: Dictionary = NO_THREAT.duplicate(true)
	var self_x := float(self_v["x"])
	var enemy_x := float(enemy["x"])

	if str(enemy["state"]) == "attack" and str(enemy["move_id"]) != "":
		var enemy_by_id: Dictionary = enemy_book["by_id"]
		var facts: Dictionary = enemy_by_id.get(str(enemy["move_id"]), {})
		if not facts.is_empty():
			var closing := float(enemy["vx"]) * (1.0 if self_x >= enemy_x else -1.0)
			for window_v in facts["windows"]:
				var window: Dictionary = window_v
				var raw_eta := float(int(window["start"]) - int(enemy["move_tick"]))
				if raw_eta < -4.0 or raw_eta > 32.0:
					continue
				var eta := maxf(0.0, raw_eta - perceived_lag)
				var projected := distance - maxf(0.0, closing) * (eta / 60.0)
				if projected > float(window["reach"]) + 0.45:
					continue
				if float(self_v["y"]) > 1.8 and float(window["max_y"]) < 1.4:
					continue
				var guard := "crouch" if str(window["hit_level"]) == "low" else "stand"
				if eta < float(best["eta"]):
					best = {
						"kind": "melee",
						"eta": eta,
						"guard": guard,
						"key": "melee:%s:%d" % [str(enemy["move_id"]), _enemy_attack_serial],
						"damage": float(window["damage"]),
						"launch": bool(window["launch"]),
					}
			# End per-window loop

	for p_v in delayed["projectiles"]:
		var p: Dictionary = p_v
		if absf(float(p["vx"])) < 0.1:
			continue
		var t := (self_x - float(p["x"])) / float(p["vx"])
		if t < -2.0 or t > 50.0:
			continue
		if absf(float(p["y"]) - (float(self_v["y"]) + 1.1)) > 1.8:
			continue
		var eta_p := maxf(0.0, t - perceived_lag)
		if eta_p < float(best["eta"]):
			best = {
				"kind": "projectile", "eta": eta_p, "guard": "stand",
				"key": "projectile:%d" % int(p["id"]), "damage": 90.0, "launch": false,
			}

	for z_v in delayed["zones"]:
		var zone: Dictionary = z_v
		if float(zone["age"]) >= float(zone["delay"]):
			continue
		if absf(self_x - float(zone["x"])) > float(zone["radius"]) * 1.15:
			continue
		var eta_z := maxf(0.0, float(zone["delay"]) - float(zone["age"]) - perceived_lag)
		if eta_z < float(best["eta"]):
			best = {
				"kind": "zone", "eta": eta_z, "guard": "stand",
				"key": "zone:%d" % int(zone["id"]), "damage": 72.0, "launch": true,
			}

	return best


func _choose_defense(self_v: Dictionary, delayed: Dictionary, threat: Dictionary, now: int) -> Dictionary:
	if not bool(self_v["grounded"]):
		return {}

	var threat_key := str(threat["key"])
	if _defended_threat_key != threat_key:
		_defended_threat_key = threat_key
		_defense_roll = {
			"block": _rng.chance(_block_chance()),
			"parry": float(self_v["parry_cooldown"]) <= 0.0 and _rng.chance(_parry_chance()),
			"mistake": _rng.chance(float(profile["mistake_rate"])),
		}

	var roll := _defense_roll
	var guard := str(threat["guard"])
	if bool(roll.get("mistake", false)):
		guard = "stand" if guard == "crouch" else "crouch"

	var self_x := float(self_v["x"])
	var enemy: Dictionary = delayed["enemy"]
	var eta := float(threat["eta"])

	if str(threat["kind"]) == "zone":
		if eta <= 18.0:
			# Ground explosion: leave the circle or jump over it. A cornered AI
			# jumps through the opponent rather than eating the burst.
			var away_screen := -1 if float(enemy["x"]) >= self_x else 1
			var facing := int(self_v["facing"])
			var away_relative := away_screen * facing
			var jump_dir := away_relative if _retreat_allowed(self_v, away_screen) else -away_relative
			return _make_plan("escape", now, {
				"expires_tick": now + 45,
				"press_at": now,
				"rel_dir": jump_dir,
				"initial_press": BTN_UP,
				"note": "zone escape",
			})
		return {}

	# A read with an invulnerable/counter special is a deliberate ace/limit
	# option, not a reaction to the hit itself.
	if str(threat["kind"]) == "melee" and eta >= 5.0 and eta <= 24.0:
		if _rng.chance(float(profile["special_chance"]) * 0.55):
			var counter := _ready_special(self_v, _counter_special(), now)
			if not counter.is_empty():
				return _special_plan(self_v, counter, now, "counter read")
			var teleport := _ready_special(self_v, _teleport_special(), now)
			if not teleport.is_empty():
				return _special_plan(self_v, teleport, now, "phase read")

	if str(threat["kind"]) == "projectile" and eta > 5.0 and eta < 34.0:
		if _rng.chance(float(profile["special_chance"]) * 0.6):
			var blink := _ready_special(self_v, _teleport_special(), now)
			if not blink.is_empty():
				return _special_plan(self_v, blink, now, "projectile phase")

	if bool(roll.get("parry", false)) and eta <= 4.0:
		return _block_plan(self_v, now, guard, maxi(10, int(eta) + 12), true)
	if eta > 9.0:
		return {}

	if not bool(roll.get("block", true)) and not bool(roll.get("parry", false)):
		if eta > 4.0 and _rng.chance(0.5):
			var out := _backdash_plan(self_v, now)
			if not out.is_empty():
				return out
		if eta <= 2.0:
			return _block_plan(self_v, now, guard, 12, false)
		return _make_plan("neutral", now, {"expires_tick": now + 2, "note": "late guard"})

	return _block_plan(self_v, now, guard, maxi(10, int(eta) + 12 + _rng.int_in(0, 8)), false)


func _block_plan(self_v: Dictionary, now: int, guard: String, duration: int, parry: bool) -> Dictionary:
	var hold := BTN_BLOCK | (BTN_DOWN if guard == "crouch" else 0)
	var initial_press := 0 if bool(self_v["blocking"]) else hold
	return _make_plan("block", now, {
		"expires_tick": now + duration,
		"hold": hold,
		"initial_press": initial_press,
		"guard": guard,
		"parry_attempt": parry,
		"note": "parry timing" if parry else "block",
	})


func _can_interrupt_plan(plan: Dictionary, self_v: Dictionary, now: int, threat: Dictionary) -> bool:
	var kind := str(plan.get("kind", ""))
	if kind == "block":
		return str(plan.get("guard", "stand")) != str(threat["guard"])
	if kind == "attack" and now < int(plan.get("press_at", now)) and str(self_v["state"]) != "attack":
		return true
	if kind == "attack" or kind == "special":
		return false
	if kind == "jump_in" or kind == "dash_in" or kind == "dash_out" or kind == "escape":
		return false
	if kind == "transform" or kind == "ultimate":
		return false
	return bool(self_v["fully_actionable"])


# ---------------------------------------------------------------------------
# Offence choices
# ---------------------------------------------------------------------------

## True when an ultimate window is actually open right now. While this holds, meter
## is reserved (specials stand down); outside of it a full meter must NOT starve
## specials — against a healthy, defensive opponent the window can stay shut for
## an entire round.
func _is_ultimate_imminent(battle: Dictionary, self_v: Dictionary, enemy: Dictionary) -> bool:
	if not bool(self_v["can_ultimate"]) or bool(enemy["invulnerable"]):
		return false
	var cinematic: Variant = battle.get("cinematic", null)
	if cinematic is Dictionary:
		var cinematic_dict: Dictionary = cinematic
		if not cinematic_dict.is_empty():
			return false
	var enemy_state := str(enemy["state"])
	var vulnerable_state := enemy_state == "hitstun" or enemy_state == "launched" \
		or enemy_state == "knockdown" or enemy_state == "block"
	var clutch := _round_timer_ticks < 20 * 60 \
		or int(self_v["rounds_won"]) < int(enemy["rounds_won"]) \
		or float(self_v["health_ratio"]) + 0.08 < float(enemy["health_ratio"])
	return float(enemy["health_ratio"]) <= 0.58 or vulnerable_state or clutch


func _maybe_ultimate(battle: Dictionary, self_v: Dictionary, enemy: Dictionary, now: int) -> Dictionary:
	if not _is_ultimate_imminent(battle, self_v, enemy):
		return {}
	if _ultimate_ready_tick < 0:
		_ultimate_ready_tick = now
		_ultimate_wait_target = 24 + _rng.int_in(0, 40)
	var waited := now - _ultimate_ready_tick
	if waited < _ultimate_wait_target:
		return {}
	if not _rng.chance(float(profile["ultimate_chance"])):
		return {}
	_ultimate_ready_tick = -1
	return _make_plan("ultimate", now, {
		"expires_tick": now + 4,
		"initial_press": BTN_ULTIMATE,
		"note": "limit break",
	})


func _maybe_charge(
	self_v: Dictionary,
	enemy: Dictionary,
	distance: float,
	enemy_book: Dictionary,
	preserving_ultimate: bool,
	now: int,
) -> Dictionary:
	if preserving_ultimate or not bool(self_v["fully_actionable"]) or not bool(self_v["grounded"]):
		return {}
	if float(self_v["meter"]) >= 88.0:
		return {}
	# Charge from a distance, or against an opponent who is not a threat: an
	# idle/crouching/downed foe gives the startup window for free.
	var enemy_state := str(enemy["state"])
	var passive_enemy := enemy_state == "idle" or enemy_state == "crouch" or enemy_state == "knockdown"
	if distance < 3.4 and not (passive_enemy and (float(_habit_cache["stationary_ratio"]) > 0.55 or enemy_state == "knockdown")):
		return {}
	if enemy_state == "attack" or enemy_state == "dash" or enemy_state == "charge":
		return {}
	# Don't charge into an opponent who is already walking us down, and respect a
	# ready projectile.
	if float(enemy["vx"]) * float(enemy["facing"]) > 2.0 and distance < 6.0:
		return {}
	var enemy_projectile: Dictionary = enemy_book.get("projectile", {})
	if not enemy_projectile.is_empty() and _enemy_special_ready(enemy, enemy_projectile):
		return {}
	if not _rng.chance(float(profile["charge_chance"])):
		return {}
	return _make_plan("charge", now, {
		"expires_tick": now + _rng.int_in(24, 52),
		"hold": BTN_CHARGE,
		"initial_press": BTN_CHARGE,
		"note": "safe charge",
	})


func _maybe_transform(
	self_v: Dictionary,
	enemy: Dictionary,
	delayed: Dictionary,
	distance: float,
	preserving_ultimate: bool,
	enemy_book: Dictionary,
	now: int,
) -> Dictionary:
	if not bool(self_v["can_transform"]) or preserving_ultimate:
		return {}
	if float(self_v["meter"]) < 50.0 or (float(self_v["meter"]) >= 95.0 and int(self_v["ultimate_cooldown"]) <= 0):
		return {}
	if now - _last_transform_attempt < 150:
		return {}
	if _rng.chance(float(profile["mistake_rate"]) * 0.5):
		return {}

	var enemy_state := str(enemy["state"])
	var enemy_danger := enemy_state == "attack" or enemy_state == "dash" or enemy_state == "charge"
	var projectile_facts: Dictionary = enemy_book.get("projectile", {})
	var punish_risk := not projectile_facts.is_empty() and _enemy_special_ready(enemy, projectile_facts)
	var delayed_enemy: Dictionary = delayed["enemy"]
	var safe := (not enemy_danger and not punish_risk and distance > 3.2 and str(delayed_enemy["state"]) != "attack") \
		or enemy_state == "knockdown" or enemy_state == "hitstun" or enemy_state == "launched"
	var advantageous := float(self_v["health_ratio"]) >= float(enemy["health_ratio"]) - 0.12 or float(self_v["meter"]) >= 70.0
	if not safe or not advantageous:
		return {}
	if not _rng.chance(float(profile["transform_chance"])):
		return {}
	_last_transform_attempt = now
	return _make_plan("transform", now, {
		"expires_tick": now + 10,
		"initial_press": BTN_TRANSFORM,
		"note": "transform",
	})


func _meaty_or_respect_reversal(self_v: Dictionary, enemy: Dictionary, book: Dictionary, now: int) -> Dictionary:
	var distance := absf(float(enemy["x"]) - float(self_v["x"]))
	var ticks := int(enemy["state_ticks"])
	var respects_reversal := float(_habit_cache["reversal_frequency"]) > 0.18
	if respects_reversal and distance < float(book["max_normal_reach"]) + 0.9 and ticks >= 28:
		return _block_plan(self_v, now, _guard_against_habits(), 24, false)
	var light_chain: Array = book["light_chain"]
	var light: Dictionary = light_chain[0] if not light_chain.is_empty() else book["fastest_punish"]
	if distance <= float(light["reach"]) + 0.55 and ticks >= 30 and ticks <= 52:
		var delay := _rng.int_in(2, 7)
		var meaty := light
		if _lane_safe(meaty, self_v, enemy) and _can_connect(meaty, self_v, enemy, delay):
			return _attack_plan(self_v, meaty, now, delay, "meaty", book)
	if distance > 3.4:
		if _rng.chance(float(profile["charge_chance"])):
			return _make_plan("charge", now, {
				"expires_tick": now + _rng.int_in(24, 50),
				"hold": BTN_CHARGE,
				"initial_press": BTN_CHARGE,
				"note": "safe charge",
			})
	return {}


func _find_punish(
	self_v: Dictionary,
	enemy: Dictionary,
	distance: float,
	book: Dictionary,
	enemy_book: Dictionary,
	now: int,
) -> Dictionary:
	var enemy_roster: Dictionary = enemy_book["by_id"]
	var enemy_facts: Dictionary = enemy_roster.get(str(enemy["move_id"]), {})
	if str(enemy["state"]) == "attack" and not enemy_facts.is_empty():
		var last_end := int(enemy_facts["duration"]) - int(enemy_facts["recovery"])
		if int(enemy["move_tick"]) <= last_end:
			return {}
		var remaining := int(enemy_facts["duration"]) - int(enemy["move_tick"])
		if remaining <= 1:
			return {}

		var rush := _ready_special(self_v, book.get("rush", {}), now)
		if not rush.is_empty() and distance <= float(rush["reach"]) + 0.6 and remaining >= int(rush["startup"]) + 1:
			if _rng.chance(float(profile["whiff_punish_chance"])):
				return _special_plan(self_v, rush, now, "rush punish")

		var heavy: Dictionary = book["heavy"]
		var punish_with: Dictionary = heavy if (bool(heavy["launch"]) and _lane_safe(heavy, self_v, enemy)) else book["fastest_punish"]
		if distance <= float(punish_with["reach"]) + 0.35 \
			and remaining >= int(punish_with["startup"]) + 2 \
			and _lane_safe(punish_with, self_v, enemy) \
			and _can_connect(punish_with, self_v, enemy, 0):
			return _attack_plan(self_v, punish_with, now, 0, "whiff punish", book)
		var fastest: Dictionary = book["fastest_punish"]
		if distance <= float(fastest["reach"]) + 0.35 \
			and remaining >= int(fastest["startup"]) + 1 \
			and _lane_safe(fastest, self_v, enemy) \
			and _z_safe(fastest) \
			and _can_connect(fastest, self_v, enemy, 0):
			return _attack_plan(self_v, fastest, now, 0, "whiff punish", book)
		if distance > 2.2 and distance <= 8.5 and remaining >= 18:
			var dash := _maybe_dash_in(self_v, enemy, distance, now)
			if not dash.is_empty():
				return dash
		var shot := _ready_special(self_v, book.get("projectile", {}), now)
		if not shot.is_empty() and distance > 3.0 and remaining >= int(shot["startup"]) + 4:
			return _special_plan(self_v, shot, now, "recovery shot")

	if str(enemy["state"]) == "charge":
		var charge_rush := _ready_special(self_v, book.get("rush", {}), now)
		if not charge_rush.is_empty() and _rng.chance(float(profile["whiff_punish_chance"])):
			return _special_plan(self_v, charge_rush, now, "charge punish")
		var fastest_charge: Dictionary = book["fastest_punish"]
		if distance <= float(fastest_charge["reach"]) + 0.3 \
			and _lane_safe(fastest_charge, self_v, enemy) \
			and _can_connect(fastest_charge, self_v, enemy, 0):
			return _attack_plan(self_v, fastest_charge, now, 0, "charge punish", book)
	return {}


func _maybe_projectile(
	self_v: Dictionary,
	enemy: Dictionary,
	distance: float,
	book: Dictionary,
	preserving_ultimate: bool,
	now: int,
) -> Dictionary:
	if preserving_ultimate:
		return {}
	var projectile := _ready_special(self_v, book.get("projectile", {}), now)
	if projectile.is_empty() or not bool(self_v["grounded"]):
		return {}

	# Lane scrub: a projectile hit or block zeroes the victim's vz without any
	# pushbox grind, so while the lane is offset a zoning shot is always worth
	# firing — it stops the slow walk that ends up splitting the plane.
	var shot_ticks := float(int(projectile["startup"])) + 12.0 + distance / 12.0
	var drift := shot_ticks / 60.0
	var gap_at_impact := absf(
		float(enemy["z"]) + float(enemy["vz"]) * drift - (float(self_v["z"]) + float(self_v["vz"]) * drift)
	)
	if _lane_danger(self_v, enemy) and gap_at_impact < 0.6 and distance <= 9.5 and _rng.chance(0.9):
		_last_special_tick = now
		return _special_plan(self_v, projectile, now, "lane scrub shot")

	# Point-blank shots waste the startup while a normal would do; hold them for
	# true spacing.
	if distance < 1.6:
		return {}
	if now - _last_special_tick < 30:
		return {}

	var passive := float(_habit_cache["stationary_ratio"]) > 0.4 \
		or float(_habit_cache["block_frequency"]) > 0.45 \
		or float(_habit_cache["projectile_frequency"]) > 0.35
	var retreating := float(enemy["vx"]) * float(enemy["facing"]) < -0.4
	var whiffed := float(_habit_cache["whiff_rate"]) > 0.34 and str(enemy["state"]) != "attack"
	var passed := distance > 4.0 and str(enemy["state"]) != "attack" and absf(float(enemy["vx"])) < 2.4
	var enemy_state := str(enemy["state"])
	var punishable := enemy_state == "block" or enemy_state == "crouch" or enemy_state == "idle" or enemy_state == "run"

	if punishable and (passive or retreating or whiffed or passed):
		var chance := float(profile["projectile_chance"]) * (0.65 + float(_habit_cache["stationary_ratio"]))
		if _rng.chance(clampf(chance, 0.0, 1.0)):
			_last_special_tick = now
			return _special_plan(self_v, projectile, now, "projectile")
	return {}


func _maybe_special(
	self_v: Dictionary,
	enemy: Dictionary,
	delayed: Dictionary,
	distance: float,
	book: Dictionary,
	preserving_ultimate: bool,
	now: int,
) -> Dictionary:
	if preserving_ultimate:
		return {}
	# In the lane danger band only a landed or blocked special re-rolls the
	# victim's vz, so drop the per-decision gating and let cooldowns pace them.
	var scrubbing := _lane_danger(self_v, enemy)
	if not scrubbing:
		if now - _last_special_tick < 35:
			return {}
		if not _rng.chance(float(profile["special_chance"])):
			return {}

	# Teleport: answer projectiles and long whiffs, or escape a corner.
	var teleport := _ready_special(self_v, book.get("teleport", {}), now)
	if not teleport.is_empty():
		var incoming := false
		for p_v in delayed["projectiles"]:
			var p: Dictionary = p_v
			var vx := float(p["vx"])
			var t := (float(self_v["x"]) - float(p["x"])) / (vx if absf(vx) > 0.001 else 1.0)
			if t > 2.0 and t < 36.0:
				incoming = true
				break
		var cornered := _is_cornered(self_v, enemy)
		var whiff_recovery := str(enemy["state"]) == "attack" \
			and int(enemy["move_tick"]) > int(enemy["move_duration"]) - 20
		if incoming or cornered or whiff_recovery:
			_last_special_tick = now
			return _special_plan(self_v, teleport, now, "phase projectile" if incoming else "teleport")

	var rush := _ready_special(self_v, book.get("rush", {}), now)
	if not rush.is_empty() and distance <= 8.4:
		# A blocked lunge grinds the pushbox and ratchets the lane apart, so
		# blockers are answered with projectiles, never with rushes.
		var lane_offset := absf(float(enemy["z"]) - float(self_v["z"]))
		var enemy_state := str(enemy["state"])
		var good_state := enemy_state == "idle" or enemy_state == "crouch" or enemy_state == "run" \
			or (enemy_state == "attack" and int(enemy["move_tick"]) > int(enemy["move_duration"]) - 26)
		var rush_chance := 0.9 if lane_offset > 0.15 else 0.7
		if good_state and _lane_safe(rush, self_v, enemy) and _can_connect(rush, self_v, enemy, 0) \
			and _rng.chance(rush_chance):
			_last_special_tick = now
			return _special_plan(self_v, rush, now, "rush scrub" if lane_offset > 0.15 else "rush")

	var zone := _ready_special(self_v, book.get("zone", {}), now)
	if not zone.is_empty() and distance >= 2.5 and distance <= 7.5:
		var zone_state := str(enemy["state"])
		var static_target := zone_state == "block" or zone_state == "idle" or zone_state == "crouch"
		# Zones spawn at the victim's own position: the one attack that connects
		# at ANY lane offset.
		var lane_dead := absf(float(enemy["z"]) - float(self_v["z"])) >= 0.8
		if lane_dead or scrubbing or (static_target and float(_habit_cache["stationary_ratio"]) > 0.35):
			_last_special_tick = now
			return _special_plan(self_v, zone, now, "zone siege" if lane_dead else ("zone scrub" if scrubbing else "zone"))

	var dive := _ready_special(self_v, book.get("dive", {}), now)
	if not dive.is_empty() and distance >= 1.5 and distance <= 6.5:
		# Slam/meteor specials rise several units before falling: with the jump
		# arc modelled in _can_connect they only connect against airborne targets,
		# which is exactly their anti-air role.
		var jump_target := bool(enemy["airborne"]) and float(enemy["y"]) > 1.2 and float(enemy["y"]) < 4.6
		if jump_target and _can_connect(dive, self_v, enemy, 0) and _rng.chance(0.5):
			_last_special_tick = now
			return _special_plan(self_v, dive, now, "dive")

	var counter := _ready_special(self_v, book.get("counter", {}), now)
	if not counter.is_empty() and distance <= 2.5 and float(_habit_cache["aggression"]) > 0.55:
		if _rng.chance(0.45):
			_last_special_tick = now
			return _special_plan(self_v, counter, now, "counter read")

	return {}


func _choose_air_attack(self_v: Dictionary, enemy: Dictionary, distance: float, book: Dictionary) -> Dictionary:
	var prefer_overhead := bool(enemy["crouching"]) or bool(enemy["blocking"]) \
		or float(_habit_cache["crouch_block_ratio"]) > 0.55
	var heavy: Dictionary = book["air_heavy"]
	var light: Dictionary = book["air_light"]
	if distance <= float(heavy["reach"]) + 0.5 and _lane_safe(heavy, self_v, enemy) \
		and (prefer_overhead or _rng.chance(0.45)) and _can_connect(heavy, self_v, enemy, 0):
		return heavy
	if distance <= float(light["reach"]) + 0.4 and _lane_safe(light, self_v, enemy) and _can_connect(light, self_v, enemy, 0):
		return light
	return {}


func _maybe_melee(self_v: Dictionary, enemy: Dictionary, distance: float, book: Dictionary, now: int) -> Dictionary:
	var crouch_guard := bool(enemy["crouching"]) or (bool(enemy["blocking"]) and float(_habit_cache["crouch_block_ratio"]) > 0.55)
	var standing_guard := bool(enemy["blocking"]) and not crouch_guard
	var mixup := float(_habit_cache["block_frequency"]) > 0.45 or _blocked_streak >= 1

	if _blocked_streak >= 2:
		var guard_break: Dictionary = book["best_guard_break"]
		if str(guard_break["kind"]) == "special" and _special_ready(self_v, guard_break, now) \
			and distance <= float(guard_break["reach"]) + 0.4:
			if _can_connect(guard_break, self_v, enemy, 0):
				return _special_plan(self_v, guard_break, now, "guard break")
		var guard_damage := _try_attack(self_v, enemy, book["heavy"], now, 0, "guard damage", book)
		if not guard_damage.is_empty():
			return guard_damage

	if standing_guard:
		var low := _try_attack(self_v, enemy, book["low"], now, 0, "low vs stand", book)
		if not low.is_empty():
			return low
		var stand_heavy := _try_attack(self_v, enemy, book["heavy"], now, 0, "guard damage", book)
		if not stand_heavy.is_empty():
			return stand_heavy

	if crouch_guard:
		var overhead := _try_attack(self_v, enemy, book["overhead"], now, 0, "overhead vs crouch", book)
		if not overhead.is_empty():
			return overhead
		var jump_overhead := _air_overhead_plan(self_v, enemy, distance, book, now)
		if not jump_overhead.is_empty():
			return jump_overhead
		var crouch_heavy := _try_attack(self_v, enemy, book["heavy"], now, 0, "guard damage", book)
		if not crouch_heavy.is_empty():
			return crouch_heavy

	if bool(enemy["crouching"]) and _rng.chance(0.55):
		var read_overhead := _try_attack(self_v, enemy, book["overhead"], now, 0, "crouch read", book)
		if not read_overhead.is_empty():
			return read_overhead
		var read_jump := _air_overhead_plan(self_v, enemy, distance, book, now)
		if not read_jump.is_empty():
			return read_jump

	var attack_chance := clampf(
		0.52 + float(profile["aggression"]) * 0.42 + (0.08 if mixup else 0.0) + (-0.12 if _blocked_streak > 0 else 0.0),
		0.0, 1.0)
	if not _rng.chance(attack_chance):
		return {}

	# Among the moves the current spacing can start, prefer the smallest
	# projected lane push; lunge attacks also grind the pushbox while the lane is
	# offset, so they carry a small extra cost.
	var light_chain: Array = book["light_chain"]
	var light: Dictionary = light_chain[0] if not light_chain.is_empty() else book["fastest_punish"]
	var candidates: Array = [
		[light, "pressure" if mixup else "poke"],
		[book["forward_heavy"], "lunge launcher"],
		[book["heavy"], "heavy launcher"],
		[book["safe_poke"], "poke"],
	]
	var gap := float(enemy["z"]) - float(self_v["z"])
	var scrubbing := _lane_danger(self_v, enemy)
	var best: Dictionary = {}
	var best_lane := INF
	for pair in candidates:
		var facts: Dictionary = pair[0]
		var note := str(pair[1])
		if not best.is_empty() and str(facts["id"]) == str(best.get("move_id", "")):
			continue
		var bait := _parry_bait_delay() if mixup else 0
		if not _can_connect(facts, self_v, enemy, bait):
			continue
		var lunge_facts: Dictionary = facts["lunge"]
		# While scrubbing a lane-drifted opponent, non-lunge attacks may fire even
		# when _lane_safe refuses them; lunges would grind the pushbox.
		if not _lane_safe(facts, self_v, enemy) and not (scrubbing and lunge_facts.is_empty()):
			continue
		var lane_cost := absf(gap + float(facts["knockback_z_signed"]) * 0.75) + (0.0 if lunge_facts.is_empty() else 0.08)
		if lane_cost >= best_lane:
			continue
		var plan := _attack_plan(self_v, facts, now, bait, note, book)
		if not plan.is_empty():
			best = plan
			best_lane = lane_cost
	if not best.is_empty():
		return best

	# Danger band fallback: landing ANY connectable attack re-rolls the victim's
	# vz (a blocked hit zeroes it), which beats passivity.
	if scrubbing:
		var fallbacks: Array = [light, book["heavy"], book["safe_poke"]]
		for fallback_v in fallbacks:
			var fallback: Dictionary = fallback_v
			var plan := _try_attack_unfiltered(self_v, enemy, fallback, now, "lane pressure", book)
			if not plan.is_empty():
				return plan

	return {}


func _try_attack(
	self_v: Dictionary, enemy: Dictionary, facts: Dictionary, now: int, delay: int, note: String, book: Dictionary,
) -> Dictionary:
	if not _lane_safe(facts, self_v, enemy) or not _can_connect(facts, self_v, enemy, delay):
		return {}
	return _attack_plan(self_v, facts, now, delay, note, book)


func _try_attack_unfiltered(
	self_v: Dictionary, enemy: Dictionary, facts: Dictionary, now: int, note: String, book: Dictionary,
) -> Dictionary:
	if not _grind_safe(facts, self_v, enemy) or not _can_connect(facts, self_v, enemy, 0):
		return {}
	return _attack_plan(self_v, facts, now, 0, note, book)


func _air_overhead_plan(self_v: Dictionary, enemy: Dictionary, distance: float, book: Dictionary, now: int) -> Dictionary:
	if not bool(book["overhead"].get("air_attack", false)):
		return {}
	if not bool(self_v["grounded"]) or distance < 2.2 or distance > 5.8:
		return {}
	if not _lane_safe(book["overhead"], self_v, enemy):
		return {}
	return _make_plan("jump_in", now, {
		"expires_tick": now + 60,
		"rel_dir": 1,
		"initial_press": BTN_UP,
		"note": "overhead jump",
	})


func _maybe_jump_in(self_v: Dictionary, enemy: Dictionary, distance: float, now: int) -> Dictionary:
	if not bool(self_v["grounded"]) or str(self_v["state"]) == "block":
		return {}
	if distance < 2.4 or distance > 6.4:
		return {}
	if str(enemy["state"]) == "attack" or str(enemy["state"]) == "dash":
		return {}
	# A jump-in drifts across the opponent's x and ratchets the lane apart on any
	# offset; keep aerial mixups for aligned lanes.
	if absf(float(enemy["z"]) - float(self_v["z"])) > 0.15 and distance < 5.5:
		return {}
	var chance := float(profile["aggression"]) * 0.34 + (0.1 if float(_habit_cache["block_frequency"]) > 0.4 else 0.0)
	if not _rng.chance(chance):
		return {}
	return _make_plan("jump_in", now, {
		"expires_tick": now + 68,
		"rel_dir": 1,
		"initial_press": BTN_UP,
		"note": "jump in",
	})


func _maybe_dash_in(self_v: Dictionary, enemy: Dictionary, distance: float, now: int) -> Dictionary:
	if not bool(self_v["grounded"]) or str(self_v["state"]) == "block" or int(self_v["dash_cooldown"]) > 0:
		return {}
	if distance < 2.3 or distance > 8.5:
		return {}
	if str(enemy["state"]) == "attack" and int(enemy["move_tick"]) < int(enemy["move_duration"]) - 12:
		return {}
	# A dash covers ~3 units: below that it crosses into the pushbox and the
	# overlap gets resolved along Z, ratcheting the lane apart.
	if absf(float(enemy["z"]) - float(self_v["z"])) > 0.15 and distance < 4.4:
		return {}
	if not _rng.chance(0.35 + float(profile["aggression"]) * 0.4):
		return {}
	return _make_plan("dash_in", now, {
		"expires_tick": now + 26,
		"rel_dir": 1,
		"initial_press": BTN_DASH,
		"note": "dash in",
	})


func _spacing_plan(self_v: Dictionary, enemy: Dictionary, distance: float, book: Dictionary, now: int) -> Dictionary:
	var ideal := _ideal_range(book)
	var cornered := _is_cornered(self_v, enemy)
	var retreat_dir := -1 if float(enemy["x"]) >= float(self_v["x"]) else 1

	if distance < ideal - 0.35:
		if _retreat_allowed(self_v, retreat_dir) and not cornered:
			return _make_plan("retreat", now, {
				"expires_tick": now + _rng.int_in(5, 10),
				"rel_dir": retreat_dir,
				"note": "retreat",
			})
		# Backed into a corner: block or jump over the opponent instead of walking
		# into the wall.
		if _rng.chance(0.45):
			return _make_plan("jump_in", now, {
				"expires_tick": now + 55,
				"rel_dir": 1,
				"initial_press": BTN_UP,
				"note": "corner escape",
			})
		return _block_plan(self_v, now, _guard_against_habits(), 14, false)

	if distance > ideal + 0.25:
		var baiting := float(_habit_cache["whiff_rate"]) > 0.36 \
			and distance > float(_habit_cache["preferred_range"]) - 0.2
		if baiting and _rng.chance(0.25):
			return _make_plan("bait", now, {
				"expires_tick": now + _rng.int_in(5, 10),
				"rel_dir": retreat_dir,
				"note": "bait whiff",
			})
		return _make_plan("approach", now, {
			"expires_tick": now + _rng.int_in(5, 11),
			"rel_dir": 1,
			"note": "approach",
		})

	return _make_plan("spacing", now, {"expires_tick": now + _rng.int_in(4, 9), "rel_dir": 0, "note": "spacing"})


# ---------------------------------------------------------------------------
# Lane safety (2.5D hit-plane stability), ported verbatim
# ---------------------------------------------------------------------------

## Lane-only safety: a move whose knockback cannot push the victim out of the
## shared 2.5D hit plane. FighterSim does not damp Z knockback velocity, so a
## landed hit with non-zero vz makes the victim drift forever and, once the lane
## gap exceeds the hurtbox sum, every attack in the match whiffs.
func _z_safe(facts: Dictionary) -> bool:
	return float(facts["knockback_z"]) < 0.05


## Lane-aware gate for attacks: lane-neutral moves are always fine, a victim
## pinned at the arena clamp absorbs drift, corrective drift is welcome, and
## beyond that only corrective or lane-neutral attacks may fire.
func _lane_safe(facts: Dictionary, self_v: Dictionary, enemy: Dictionary) -> bool:
	if not _grind_safe(facts, self_v, enemy):
		return false
	var kbz := float(facts["knockback_z_signed"])
	var gap := float(enemy["z"]) - float(self_v["z"])
	var abs_gap := absf(gap)
	if _z_safe(facts):
		return true
	# A victim pinned at the arena clamp absorbs the drift.
	if kbz > 0.0 and float(enemy["z"]) >= ARENA_MAX_Z - 0.02:
		return true
	if kbz <= 0.0 and float(enemy["z"]) <= ARENA_MIN_Z + 0.02:
		return true
	# Corrective: the induced drift closes the gap and reconnects melee.
	if kbz * gap < -0.015:
		return true
	if abs_gap > 0.15:
		if absf(float(enemy["vz"])) <= 0.02:
			return abs_gap + absf(kbz) * 1.2 < 0.6
		return absf(kbz) < absf(float(enemy["vz"])) - 0.005
	# Near-aligned: a fresh drift is fine while one second of it stays inside the
	# scrub tolerance.
	return abs_gap + absf(kbz) * 1.2 < 0.6


## Lane offset in the band where drift must be actively scrubbed.
func _lane_danger(self_v: Dictionary, enemy: Dictionary) -> bool:
	var gap := absf(float(enemy["z"]) - float(self_v["z"]))
	return gap > 0.15 and gap < 0.8


## Pushbox grind gate: while the lane is offset, the active frames must be
## reachable from OUTSIDE the push radius, counting lunge travel.
func _grind_safe(facts: Dictionary, self_v: Dictionary, enemy: Dictionary) -> bool:
	var zgap := absf(float(enemy["z"]) - float(self_v["z"]))
	if zgap <= 0.01:
		return true
	var travel := 0.0
	var lunge: Dictionary = facts["lunge"]
	if not lunge.is_empty():
		for hit_v in facts["windows"]:
			var hit: Dictionary = hit_v
			travel = maxf(travel, _lunge_travel_at(lunge, int(hit["end"])))
	var distance := absf(float(enemy["x"]) - float(self_v["x"]))
	return distance - travel >= 1.2


## Exact hitbox prediction using the combat geometry port. Uses the delayed enemy
## observation plus observed velocities, so it is no more information than a
## human reading spacing and movement.
func _can_connect(facts: Dictionary, self_v: Dictionary, enemy: Dictionary, extra_delay: int = 0) -> bool:
	var windows: Array = facts["windows"]
	if windows.is_empty():
		return false
	var lunge: Dictionary = facts["lunge"]
	var run_speed := float(self_v["run_speed"])
	var facing := int(self_v["facing"])
	for window_v in windows:
		var window: Dictionary = window_v
		var samples := [
			int(window["start"]),
			int(floor((float(window["start"]) + float(window["end"])) * 0.5)),
			int(window["end"]),
		]
		for sample in samples:
			var tick_now := int(sample)
			var eta := float(maxi(0, tick_now + extra_delay))
			var t := eta / 60.0
			var lunge_offset := _lunge_travel_at(lunge, tick_now)
			var self_vx := clampf(float(self_v["vx"]), -run_speed, run_speed)
			var self_x := float(self_v["x"]) + self_vx * t + float(facing) * lunge_offset
			var self_y := float(self_v["y"])
			if not bool(self_v["grounded"]):
				self_y = self_y + float(self_v["vy"]) * t + 0.5 * GRAVITY * t * t
			# Jumping specials (slam/meteor) rise from the lunge start; without
			# modelling the arc every dive looks like it hits a standing foe.
			var vertical := _lunge_vertical(lunge)
			if absf(vertical) > 0.0001 and tick_now >= _as_int(lunge.get("tick", 0), 0):
				var dt := float(tick_now - _as_int(lunge.get("tick", 0), 0)) / 60.0
				self_y = maxf(0.0, float(self_v["y"]) + vertical * dt + 0.5 * GRAVITY * dt * dt)
			var enemy_x := float(enemy["x"]) + float(enemy["vx"]) * t
			var enemy_y := float(enemy["y"])
			if not bool(enemy["grounded"]):
				enemy_y = maxf(0.0, enemy_y + float(enemy["vy"]) * t + 0.5 * GRAVITY * t * t)

			# Battle.separate_fighters keeps a ~0.56 pushbox gap. Without modelling
			# it, a running jab would predict itself crossing through the opponent
			# and be scored as a whiff at point-blank range.
			if absf(self_y - enemy_y) < 2.2:
				if facing == 1 and self_x > enemy_x - 0.56:
					self_x = enemy_x - 0.56
				if facing == -1 and self_x < enemy_x + 0.56:
					self_x = enemy_x + 0.56

			var hurt := {
				"x": enemy_x,
				"y": enemy_y,
				"z": float(enemy["z"]),
				"crouching": bool(enemy["crouching"]),
				"airborne": bool(enemy["airborne"]),
				"knockdown": str(enemy["state"]) == "knockdown",
			}
			var attacker := {"x": self_x, "y": maxf(0.0, self_y), "z": float(self_v["z"]), "facing": facing}
			if MoveKnowledge.test_attack(window, attacker, hurt):
				return true
	return false


## Tolerant numeric readers for authored data: the roster emits `null` for
## unused optional fields (e.g. `lunge.vertical`), and float(null) is a hard
## runtime error in GDScript.
static func _as_num(value: Variant, fallback: float) -> float:
	if value is int or value is float:
		return float(value)
	return fallback


static func _as_int(value: Variant, fallback: int) -> int:
	if value is int or value is float:
		return int(value)
	return fallback


## Authored lunge rise/fall speed. Accepts a scalar or a nested descriptor and
## treats null (the common case) as "no vertical arc".
static func _lunge_vertical(lunge: Dictionary) -> float:
	var value: Variant = lunge.get("vertical", 0.0)
	if value is int or value is float:
		return float(value)
	if value is Dictionary:
		var nested: Dictionary = value
		for key in ["speed", "value", "offset", "y", "velocity"]:
			var inner: Variant = nested.get(key, null)
			if inner is int or inner is float:
				return float(inner)
	return 0.0


func _lunge_travel_at(lunge: Dictionary, tick_now: int) -> float:
	if lunge.is_empty():
		return 0.0
	var start := _as_int(lunge.get("tick", 0), 0)
	var span := _as_int(lunge.get("ticks", 0), 0)
	var elapsed := mini(maxi(tick_now - start, 0), span)
	return _as_num(lunge.get("speed", 0.0), 0.0) * float(elapsed) / 60.0


func _ideal_range(book: Dictionary) -> float:
	var ideal := float(book["ideal_range"])
	var h := _habit_cache
	var adapt := float(profile["adaptation"])
	if float(h["whiff_rate"]) > 0.42:
		ideal = clampf(maxf(ideal, float(h["preferred_range"]) - 0.05), 1.1, 2.3)
	if float(h["jump_frequency"]) > 0.35:
		ideal = clampf(minf(ideal, float(book["anti_air"]["reach"]) - 0.35), 1.1, 1.8)
	if float(h["block_frequency"]) > 0.45:
		ideal = maxf(1.0, ideal - 0.15)
	if float(h["aggression"]) > 0.65:
		ideal += 0.1 * adapt
	if float(h["stationary_ratio"]) > 0.55:
		ideal = minf(ideal, 1.8)
	return clampf(ideal, 1.0, 2.4)


func _guard_against_habits() -> String:
	return "crouch" if float(_habit_cache["crouch_block_ratio"]) > 0.55 else "stand"


# ---------------------------------------------------------------------------
# Input synthesis
# ---------------------------------------------------------------------------

func _synthesize(self_v: Dictionary, delayed: Dictionary, now: int, book: Dictionary) -> Dictionary:
	if _plan.is_empty():
		return _commit_neutral()
	var plan := _plan

	var hold := int(plan.get("hold", 0))
	var press := 0
	var screen_dir := 0
	var kind := str(plan.get("kind", ""))
	var guard := str(plan.get("guard", "stand"))

	var delayed_enemy: Dictionary = delayed["enemy"]
	match kind:
		"block":
			hold = BTN_BLOCK | (BTN_DOWN if guard == "crouch" else 0)
		"charge":
			hold = BTN_CHARGE
		"attack", "special":
			press |= _combo_press(self_v, delayed_enemy, plan, book)
		"jump_in":
			screen_dir = int(self_v["facing"])
			if not bool(plan.get("jump_attack_fired", false)) and bool(self_v["airborne"]) and float(self_v["y"]) > 0.45:
				var air_distance := absf(float(delayed_enemy["x"]) - float(self_v["x"]))
				var air := _choose_air_attack(self_v, delayed_enemy, air_distance, book)
				if not air.is_empty() and str(self_v["state"]) != "attack":
					press |= int(air["button_mask"])
					plan["jump_attack_fired"] = true
		"dash_in":
			screen_dir = int(self_v["facing"])
			if not bool(plan.get("dash_attack_fired", false)) and now >= int(plan.get("press_at", now)) + 12 \
				and str(self_v["state"]) != "dash":
				var dash_distance := absf(float(delayed_enemy["x"]) - float(self_v["x"]))
				var chain: Array = book["light_chain"]
				var dash_light: Dictionary = chain[0] if not chain.is_empty() else book["safe_poke"]
				if dash_distance <= float(dash_light["reach"]) + 0.55 \
					and _lane_safe(dash_light, self_v, delayed_enemy) \
					and _can_connect(dash_light, self_v, delayed_enemy, 0):
					press |= int(dash_light["button_mask"])
					plan["dash_attack_fired"] = true
		"dash_out":
			screen_dir = -1 if int(self_v["facing"]) == 1 else 1
		"escape":
			screen_dir = int(plan.get("rel_dir", 0)) * int(self_v["facing"])
		"approach", "spacing", "retreat", "bait":
			screen_dir = _movement_dir(self_v, delayed, plan, book)
		_:
			pass

	if kind == "attack" and now < int(plan.get("press_at", now)) and str(self_v["state"]) != "attack":
		screen_dir = 0

	if screen_dir != 0:
		hold |= BTN_RIGHT if screen_dir > 0 else BTN_LEFT

	if not bool(plan.get("initial_fired", false)) and now >= int(plan.get("press_at", now)):
		press |= int(plan.get("initial_press", 0))
		plan["initial_fired"] = true
	# Direction/Down requirements are part of the press mask; hold them for the
	# press tick so requiresForward/requiresDown select the right normal.
	hold |= press & DIR_BITS
	hold |= press & ACTION_BITS
	return _commit_raw(hold, press, screen_dir)


func _combo_press(self_v: Dictionary, enemy: Dictionary, plan: Dictionary, book: Dictionary) -> int:
	if not bool(plan.get("continue_combo", false)) or bool(plan.get("blocked", false)) or not bool(plan.get("connected", false)):
		return 0
	if str(self_v["state"]) != "attack" or str(self_v["move_id"]) == "":
		return 0
	if str(self_v["move_id"]) == str(plan.get("last_chained_from", "")):
		return 0

	var by_id: Dictionary = book["by_id"]
	var facts: Dictionary = by_id.get(str(self_v["move_id"]), {})
	if facts.is_empty():
		return 0
	var chain_window: Array = facts["chain_window"]
	var chain: Array = facts["chain"]
	if chain_window.is_empty() or chain.is_empty():
		return 0
	var move_tick := int(self_v["move_tick"])
	if move_tick < int(chain_window[0]) - 1 or move_tick > int(chain_window[1]) - 1:
		return 0

	# A light press buffered when a string is interrupted starts a fresh light
	# chain opener. If that opener carries Z knockback, one leaked press
	# permanently drifts the 2.5D hit plane, so only allow light presses when the
	# light starter is z-safe.
	var light_chain: Array = book["light_chain"]
	var light_starter: Dictionary = light_chain[0] if not light_chain.is_empty() else {}
	var unsafe_light := float(light_starter.get("knockback_z", 0.0)) >= 0.05

	var candidates: Array = []
	for id in chain:
		var candidate: Dictionary = by_id.get(str(id), {})
		if candidate.is_empty():
			continue
		var button := str(candidate["button"])
		if button != "light" and button != "heavy":
			continue
		if bool(candidate["requires_down"]) or bool(candidate["requires_forward"]):
			continue
		if unsafe_light and button == "light":
			continue
		if not _lane_safe(candidate, self_v, enemy):
			continue
		candidates.append(candidate)
	if candidates.is_empty():
		return 0

	var prefer_heavy := int(self_v["combo_hits"]) - int(plan.get("combo_start_hits", 0)) >= 2 \
		or float(self_v["health_ratio"]) < 0.3 or _rng.chance(0.25)
	var target: Dictionary = {}
	for candidate in candidates:
		if str(candidate["button"]) == ("heavy" if prefer_heavy else "light"):
			target = candidate
			break
	if target.is_empty():
		target = candidates[0]
	if not _can_connect(target, self_v, enemy, 1):
		return 0
	plan["last_chained_from"] = str(self_v["move_id"])
	return int(target["button_mask"])


func _movement_dir(self_v: Dictionary, delayed: Dictionary, plan: Dictionary, book: Dictionary) -> int:
	var enemy: Dictionary = delayed["enemy"]
	var forward := 1 if float(enemy["x"]) >= float(self_v["x"]) else -1
	var ideal := _ideal_range(book)
	var self_x := float(self_v["x"])
	var target := float(enemy["x"]) - float(forward) * ideal

	# Battle.separate_fighters resolves pushbox overlap (2D distance < 1.12)
	# along the (x,z) normal: with a small lane offset the shove is almost pure Z
	# and Z never recovers. Widen the requested x-gap so the 2D distance never
	# drops under the push radius, absorbing one tick of steering overshoot.
	var zgap := absf(float(enemy["z"]) - float(self_v["z"]))
	var push_gap := 0.0 if zgap >= 1.1 else sqrt(maxf(0.0, 1.12 * 1.12 - zgap * zgap))
	var min_gap := push_gap + 0.18
	if absf(float(enemy["x"]) - self_x) < min_gap:
		target = self_x - float(forward) * min_gap

	var kind := str(plan.get("kind", ""))
	if kind == "retreat":
		target = self_x - float(forward) * 2.1
	if kind == "bait":
		target = self_x - float(forward) * 1.1
	if kind == "approach":
		target = float(enemy["x"]) - float(forward) * maxf(ideal, min_gap)

	# Keep the target inside the arena; the steering layer also applies a wall
	# flee force and clamps its planner position.
	target = clampf(target, ARENA_MIN_X + 0.7, ARENA_MAX_X - 0.7)
	# Near-wall avoidance (the Yuka FleeBehavior's intent): never plan a step that
	# deepens penetration into the wall margin. Stepping back toward the centre
	# stays allowed, so a cornered CPU can still walk out or jump over.
	if self_x - ARENA_MIN_X < WALL_MARGIN and target < self_x and target < ARENA_MIN_X + 0.7:
		target = self_x
	elif ARENA_MAX_X - self_x < WALL_MARGIN and target > self_x and target > ARENA_MAX_X - 0.7:
		target = self_x
	var speed := float(self_v["air_speed"]) if bool(self_v["airborne"]) else float(self_v["run_speed"])
	_steer_intent(self_x, target, speed)
	if absf(target - self_x) < 0.08:
		return 0
	return 1 if target > self_x else -1


## Planned steering velocity (world units/s), exposed for debug overlays/tests.
## The Yuka replacement computes it even though the emitted direction stays
## displacement-driven (see _steer_intent).
func steering_velocity() -> float:
	return _steer_vx


## Yuka substitution (see file header): arrive + flee + boundary clamp computed
## analytically. The planner velocity is re-anchored to the fighter every tick,
## exactly like the TS Vehicle; the returned intent is still displacement-driven
## so close-range approaches do not crawl.
func _steer_intent(self_x: float, target_x: float, max_speed: float) -> void:
	var speed := clampf(max_speed, 1.0, 12.0)
	var max_force := speed * 6.0
	var anchor := clampf(self_x, ARENA_MIN_X, ARENA_MAX_X)
	var wanted := clampf(target_x, ARENA_MIN_X + 0.45, ARENA_MAX_X - 0.45)
	var delta := wanted - anchor

	# Arrive: decelerate inside 0.55 units, otherwise full speed toward target.
	var desired := 0.0
	if absf(delta) <= 0.0001:
		desired = 0.0
	elif absf(delta) < 0.55:
		desired = signf(delta) * speed * (absf(delta) / 0.55)
	else:
		desired = signf(delta) * speed

	# Flee: inside the wall margin the boundary push outweighs the arrive pull.
	var flee_force := 0.0
	var left_gap := anchor - ARENA_MIN_X
	var right_gap := ARENA_MAX_X - anchor
	if left_gap < WALL_MARGIN:
		flee_force = 2.6 * clampf((WALL_MARGIN + 0.7 - left_gap) / (WALL_MARGIN + 0.7), 0.0, 1.0) * speed
	elif right_gap < WALL_MARGIN:
		flee_force = -2.6 * clampf((WALL_MARGIN + 0.7 - right_gap) / (WALL_MARGIN + 0.7), 0.0, 1.0) * speed

	var force := clampf((desired - _steer_vx), -max_force, max_force) + flee_force
	_steer_vx = clampf(_steer_vx + force * SimConst.FIXED_DT, -speed, speed)
	# The fighter is the source of truth; never let the planner drift through a
	# boundary even for a single tick.
	_steer_vx = clampf(_steer_vx, ARENA_MIN_X + 0.35 - anchor, ARENA_MAX_X - 0.35 - anchor)


func _reanchor_steering(self_x: float) -> void:
	_steer_vx = 0.0
	if self_x < ARENA_MIN_X or self_x > ARENA_MAX_X:
		_steer_vx = 0.0


# ---------------------------------------------------------------------------
# Plan helpers
# ---------------------------------------------------------------------------

func _neutral() -> Dictionary:
	return {
		"held": 0, "pressed": 0, "latch": 0,
		"dirX": 0.0, "dirY": 0.0, "dir_x": 0.0, "dir_y": 0.0,
	}


func _make_plan(kind: String, now: int, overrides: Dictionary = {}) -> Dictionary:
	var plan := {
		"kind": kind,
		"created_tick": now,
		"press_at": now,
		"expires_tick": now + 12,
		"rel_dir": 0,
		"hold": 0,
		"initial_press": 0,
		"initial_fired": false,
		"move_id": "",
		"combo_start_hits": 0,
		"continue_combo": false,
		"connected": false,
		"blocked": false,
		"guard": "stand",
		"parry_attempt": false,
		"last_chained_from": "",
		"jump_attack_fired": false,
		"dash_attack_fired": false,
		"note": "",
	}
	for key in overrides.keys():
		plan[key] = overrides[key]
	return plan


func _is_locked_state(state: String) -> bool:
	# Knockdown is deliberately NOT locked: it routes into _wakeup_input().
	return LOCKED_STATES.has(state)


func _update_plan_state(self_v: Dictionary, delayed: Dictionary) -> void:
	if _plan.is_empty():
		return
	var kind := str(_plan.get("kind", ""))
	if kind != "attack" and kind != "special":
		return
	if str(self_v["state"]) == "attack":
		if int(self_v["combo_hits"]) > int(_plan.get("combo_start_hits", 0)):
			_plan["connected"] = true
		var enemy: Dictionary = delayed["enemy"]
		if str(enemy["state"]) == "block" or int(enemy["blockstun_ticks"]) > 0:
			_plan["blocked"] = true


func _is_plan_complete(plan: Dictionary, self_v: Dictionary, now: int) -> bool:
	if now >= int(plan.get("expires_tick", now)):
		return true
	var kind := str(plan.get("kind", ""))
	var created := int(plan.get("created_tick", now))
	match kind:
		"attack", "special":
			return now > int(plan.get("press_at", now)) + 2 and str(self_v["state"]) != "attack"
		"dash_in":
			return now > created + 15 and str(self_v["state"]) != "dash"
		"jump_in":
			return (bool(self_v["grounded"]) and now > created + 8) or now >= int(plan.get("expires_tick", now))
		"charge":
			return str(self_v["state"]) != "charge" and now > created + 3
		"transform":
			return str(self_v["state"]) != "transform" and now > created + 80
		"ultimate":
			return now > created + 3
		"escape":
			return (bool(self_v["grounded"]) and now > created + 8) or now >= int(plan.get("expires_tick", now))
		_:
			return now >= int(plan.get("expires_tick", now))


func _finish_plan(now: int) -> void:
	var plan := _plan
	_plan = {}
	if plan.is_empty():
		return
	var kind := str(plan.get("kind", ""))
	if kind == "attack" or kind == "special":
		if bool(plan.get("connected", false)):
			_blocked_streak = 0
			_next_think_tick = now + _rng.int_in(0, 4)
		elif bool(plan.get("blocked", false)):
			_blocked_streak += 1
			_next_think_tick = now + _rng.int_in(8, 18)
		else:
			_blocked_streak = 0
			_next_think_tick = now + _rng.int_in(2, 8)
		return
	_next_think_tick = now + 1


func _is_startable_normal(facts: Dictionary, self_v: Dictionary, book: Dictionary) -> bool:
	if str(facts.get("kind", "")) != "normal":
		return true
	var air_light: Dictionary = book["air_light"]
	var air_heavy: Dictionary = book["air_heavy"]
	if bool(facts.get("air_attack", false)):
		return bool(self_v["airborne"]) and (str(facts["id"]) == str(air_light["id"]) or str(facts["id"]) == str(air_heavy["id"]))
	if bool(self_v["airborne"]):
		return false
	var light_chain: Array = book["light_chain"]
	var starter := str(light_chain[0]["id"]) if not light_chain.is_empty() else ""
	var button := str(facts.get("button", ""))
	if button == "light":
		return str(facts["id"]) == starter
	if button == "heavy":
		return str(facts["id"]) == str(book["heavy"]["id"]) \
			or str(facts["id"]) == str(book["forward_heavy"]["id"]) \
			or str(facts["id"]) == str(book["down_heavy"]["id"])
	return false


func _attack_plan(
	self_v: Dictionary,
	facts: Dictionary,
	now: int,
	delay: int,
	note: String,
	book: Dictionary,
) -> Dictionary:
	if not _is_startable_normal(facts, self_v, book):
		# A fresh Light press always starts light_chain[0]; a fresh Heavy press
		# can only reach the neutral/forward/down heavies. Never spend a plan on a
		# mid-chain normal the button cannot actually start.
		return {}
	var press := int(facts["button_mask"])
	if bool(facts["requires_forward"]):
		press |= BTN_RIGHT if int(self_v["facing"]) == 1 else BTN_LEFT
	if bool(facts["requires_down"]):
		press |= BTN_DOWN

	var delay_ticks := maxi(0, delay)
	var combo_roll := _rng.chance(clampf(
		float(profile["combo_chance"]) + (-0.15 if float(_habit_cache["block_frequency"]) > 0.5 else 0.0),
		0.0, 1.0))

	return _make_plan("attack", now, {
		"press_at": now + delay_ticks,
		"expires_tick": now + delay_ticks + int(facts["duration"]) + 8,
		"initial_press": press,
		"move_id": str(facts["id"]),
		"combo_start_hits": int(self_v["combo_hits"]),
		"continue_combo": combo_roll,
		"note": note,
	})


func _parry_bait_delay() -> int:
	if float(_habit_cache["parry_rate"]) < 0.24:
		return 0
	var lead := float(_habit_cache["parry_timing"])
	if lead <= 2.0:
		return 0
	return int(clampi(int(roundf(lead - 3.0)), 1, 10))


func _special_plan(self_v: Dictionary, facts: Dictionary, now: int, note: String) -> Dictionary:
	return _make_plan("special", now, {
		"expires_tick": now + int(facts["duration"]) + 8,
		"initial_press": int(facts["button_mask"]),
		"move_id": str(facts["id"]),
		"combo_start_hits": int(self_v["combo_hits"]),
		"note": note,
	})


func _backdash_plan(self_v: Dictionary, now: int) -> Dictionary:
	if int(self_v["dash_cooldown"]) > 0 or not bool(self_v["grounded"]):
		return {}
	var dir := -1 if int(self_v["facing"]) == 1 else 1
	if not _retreat_allowed(self_v, dir):
		return {}
	return _make_plan("dash_out", now, {
		"expires_tick": now + 18,
		"rel_dir": dir,
		"initial_press": BTN_DASH,
		"note": "backdash",
	})


func _ready_special(self_v: Dictionary, facts: Dictionary, now: int) -> Dictionary:
	if facts.is_empty():
		return {}
	if not bool(self_v["grounded"]) and not bool(facts["air_ok"]):
		return {}
	if float(self_v["meter"]) < float(facts["cost"]):
		return {}
	var cooldowns: Dictionary = self_v["cooldowns"]
	if _as_num(cooldowns.get(str(facts["id"]), 0), 0.0) > 0.0:
		return {}
	if now - _last_special_tick < 8:
		return {}
	# While an ultimate window is open the meter is reserved for it.
	if _ultimate_imminent:
		return {}
	return facts


func _special_ready(self_v: Dictionary, facts: Dictionary, now: int) -> bool:
	return not _ready_special(self_v, facts, now).is_empty()


func _counter_special() -> Dictionary:
	return _active_book.get("counter", {})


func _teleport_special() -> Dictionary:
	return _active_book.get("teleport", {})


func _enemy_special_ready(enemy: Dictionary, facts: Dictionary) -> bool:
	if facts.is_empty():
		return false
	var cooldowns: Dictionary = enemy["cooldowns"]
	return _as_num(cooldowns.get(str(facts["id"]), 0), 0.0) <= 0.0 and float(enemy["meter"]) >= float(facts["cost"])


func _retreat_allowed(self_v: Dictionary, dir: int) -> bool:
	var target := float(self_v["x"]) + float(dir) * 1.4
	return target > ARENA_MIN_X + 0.9 and target < ARENA_MAX_X - 0.9


func _is_cornered(self_v: Dictionary, enemy: Dictionary) -> bool:
	var self_x := float(self_v["x"])
	var left := self_x - ARENA_MIN_X < 1.5
	var right := ARENA_MAX_X - self_x < 1.5
	return (left and float(enemy["x"]) > self_x) or (right and float(enemy["x"]) < self_x)


func _wakeup_input(self_v: Dictionary, enemy: Dictionary, now: int) -> Dictionary:
	var book := _active_book
	if not _wakeup_handled:
		_wakeup_handled = true
		var reversal_chance := float(profile["wakeup_discipline"]) * 0.45
		var special: Dictionary = book.get("teleport", {}) if not book.is_empty() else {}
		if special.is_empty() and not book.is_empty():
			special = book.get("counter", {})
		if not special.is_empty() and _rng.chance(reversal_chance) and float(enemy["x"]) - float(self_v["x"]) != 0.0:
			if _special_ready(self_v, special, now):
				_wakeup_reversal = true
				_wakeup_press_mask = int(special["button_mask"])
				_wakeup_press_at = WAKEUP_TICKS - 4
		if not _wakeup_reversal:
			var guard := _guard_against_habits()
			_wakeup_press_mask = BTN_BLOCK | (BTN_DOWN if guard == "crouch" else 0)
			_wakeup_press_at = WAKEUP_TICKS - 4 + _rng.int_in(-2, 3)
			_wakeup_press_at = int(clampi(_wakeup_press_at, WAKEUP_TICKS - 7, WAKEUP_TICKS - 1))

	if int(self_v["state_ticks"]) >= _wakeup_press_at:
		var mask := _wakeup_press_mask
		if not _wakeup_pressed:
			_wakeup_pressed = true
			return _commit_raw(mask, mask, 0)
		return _commit_raw(mask, 0, 0)
	return _commit_neutral()


# ---------------------------------------------------------------------------
# Chance helpers (habits bend the base profile)
# ---------------------------------------------------------------------------

func _block_chance() -> float:
	var h := _habit_cache
	return clampf(
		float(profile["block_chance"])
		+ (float(h["aggression"]) - 0.5) * 0.28 * float(profile["adaptation"])
		- (0.05 if float(h["block_frequency"]) > 0.55 else 0.0),
		0.0, 1.0)


func _parry_chance() -> float:
	var h := _habit_cache
	return clampf(
		float(profile["parry_chance"])
		+ (float(h["aggression"]) - 0.5) * 0.2 * float(profile["adaptation"])
		+ (0.05 if float(h["attack_frequency"]) > 5.0 else 0.0),
		0.0, 1.0)


func _anti_air_chance() -> float:
	var h := _habit_cache
	return clampf(
		float(profile["anti_air_chance"]) + (float(h["jump_frequency"]) - 0.35) * 0.55 * float(profile["adaptation"]),
		0.0, 1.0)


func _punish_chance() -> float:
	var h := _habit_cache
	return clampf(
		float(profile["whiff_punish_chance"]) + (float(h["whiff_rate"]) - 0.25) * 0.3 * float(profile["adaptation"]),
		0.0, 1.0)


# ---------------------------------------------------------------------------
# Raw input emission
# ---------------------------------------------------------------------------

func _commit_neutral() -> Dictionary:
	_deferred_press = 0
	_last_raw = _neutral()
	return _last_raw


func _commit_raw(held: int, pressed: int, screen_dir: int) -> Dictionary:
	var hold := held & ALLOWED_BITS
	var press := (pressed | _deferred_press) & ALLOWED_BITS
	_deferred_press = 0

	# A human cannot generate a fresh press without releasing first. If a
	# requested action button is still down from the previous tick, release it
	# this tick and fire the press next tick.
	var conflicts := press & ACTION_BITS & int(_last_raw.get("held", 0))
	if conflicts != 0:
		press &= ~conflicts
		_deferred_press |= conflicts
		hold &= ~conflicts

	var dir_from_hold := 1 if (hold & BTN_RIGHT) != 0 else (-1 if (hold & BTN_LEFT) != 0 else 0)
	var dir_x := int(clampi(screen_dir if screen_dir != 0 else dir_from_hold, -1, 1))
	var dir_y := 1 if (hold & BTN_DOWN) != 0 else (-1 if (hold & BTN_UP) != 0 else 0)
	var raw := {
		"held": hold,
		"pressed": press,
		# `latch` mirrors the TS RawInput so an InputManager that derives pressed
		# from held-edges + latch produces the same edge the AI already computed.
		"latch": press,
		"dirX": float(dir_x),
		"dirY": float(dir_y),
		# CONTRACTS InputFrame aliases, kept in lockstep with the camelCase keys
		# above so either consumer reads the same frame.
		"dir_x": float(dir_x),
		"dir_y": float(dir_y),
	}
	_last_raw = raw
	return raw


# ---------------------------------------------------------------------------
# Battle adapter (W3 `Battle` object or a prebuilt Dictionary)
# ---------------------------------------------------------------------------

## Build the Dictionary view `tick()` reads from either the W3 `Battle` object
## (duck-typed: no parse-time dependency on battle.gd) or a Dictionary that is
## already shaped like it (returned as-is).
static func battle_view(source: Variant) -> Dictionary:
	if source is Dictionary:
		var given: Dictionary = source
		return given
	var view: Dictionary = {}
	if not (source is Object):
		return view
	var obj: Object = source
	view["tick"] = int(_object_get(obj, "tick_count", 0))
	view["phase"] = str(_object_get(obj, "phase", "fight"))
	view["round"] = int(_object_get(obj, "round_number", 1))
	view["round_timer_ticks"] = int(_object_get(obj, "round_timer_ticks", ROUND_SECONDS * 60))
	view["cinematic"] = bool(_object_get(obj, "cinematic_active", false))
	view["fighters_ready"] = bool(obj.call("fighters_ready")) if obj.has_method("fighters_ready") else true
	view["projectiles"] = _object_get(obj, "projectiles", [])
	view["zones"] = _object_get(obj, "zones", [])
	var definitions: Array = []
	var fighters: Variant = _object_get(obj, "fighters", [])
	if fighters is Array:
		var list: Array = fighters
		for entry in list:
			if entry is Dictionary:
				var state: Dictionary = entry
				definitions.append(state.get("definition", null))
	view["definitions"] = definitions
	return view


## One-call integration for the fixed step:
##   var frame := ai.sample(battle, 1)          # W3 Battle object
##   var frame := ai.sample(view, 1, states)    # prebuilt Dictionary + states
## Returns a legal InputFrame Dictionary every call.
func sample(battle_source: Variant, side_index: int, states: Array = []) -> Dictionary:
	if side_index < 0 or side_index > 1:
		return _commit_neutral()
	var view := battle_view(battle_source)
	var pair: Array = states
	if pair.size() < 2 and battle_source is Object:
		var obj: Object = battle_source
		var fighters: Variant = _object_get(obj, "fighters", [])
		if fighters is Array:
			pair = fighters
	if pair.size() < 2:
		return _commit_neutral()
	var own: Dictionary = pair[side_index]
	var other: Dictionary = pair[1 - side_index]
	return tick(view, own, other)


static func _object_get(obj: Object, property: String, fallback: Variant) -> Variant:
	var value: Variant = obj.get(property)
	return fallback if value == null else value


# ---------------------------------------------------------------------------
# State views
# ---------------------------------------------------------------------------

func _view(s: Dictionary, book: Dictionary, definition: Dictionary, idx: int) -> Dictionary:
	var stats: Dictionary = definition.get("stats", {}) if definition.has("stats") else {}
	var move_id := _s_str(s, ["move_id", "moveId"], "")
	var by_id: Dictionary = book.get("by_id", {})
	var facts: Dictionary = by_id.get(move_id, {})
	var health := _s_float(s, ["health"], 1000.0)
	var max_health := _s_float(s, ["max_health", "maxHealth"], float(stats.get("maxHealth", 1000.0)))
	var state_name := _state_of(s)
	var meter := _s_float(s, ["meter"], 0.0)
	var ultimate_cooldown := _s_int(s, ["ultimate_cooldown", "ultimateCooldown"], 0)
	var parry_cooldown := _s_int(s, ["parry_cooldown", "parryCooldown"], 0)
	var invuln_ticks := _s_int(s, ["invuln_ticks", "invulnTicks"], 0)
	var forms: Array = definition.get("forms", []) if definition.get("forms") is Array else []
	var transform_left := _s_int(s, ["transform_ticks_left", "transformTicksLeft"], 0)
	return {
		"index": idx,
		"x": _s_float(s, ["x"], 0.0),
		"y": _s_float(s, ["y"], 0.0),
		"z": _s_float(s, ["z"], 0.0),
		"vx": _s_float(s, ["vx"], 0.0),
		"vy": _s_float(s, ["vy"], 0.0),
		"vz": _s_float(s, ["vz"], 0.0),
		"facing": _s_int(s, ["facing"], 1 if idx == 0 else -1),
		"state": state_name,
		"health": health,
		"health_ratio": clampf(health / maxf(1.0, max_health), 0.0, 1.0),
		"meter": meter,
		"guard": _s_float(s, ["guard"], 100.0),
		"grounded": _s_bool(s, ["grounded"], true),
		"airborne": _s_bool(s, ["airborne"], false),
		"crouching": _s_bool(s, ["crouching"], false),
		"blocking": _s_bool(s, ["blocking"], state_name == "block"),
		"fully_actionable": _s_bool(s, ["fully_actionable", "fullyActionable"], ACTIONABLE_STATES.has(state_name)),
		"transformed": _s_bool(s, ["transformed"], _s_int(s, ["form_index", "formIndex"], 0) > 0),
		"move_id": move_id,
		"move_tick": _s_int(s, ["move_tick", "moveTick"], 0),
		"move_startup": int(facts.get("startup", 0)),
		"move_kind": str(facts.get("kind", "")),
		"move_ability": str(facts.get("ability", "")),
		"move_duration": int(facts.get("duration", 0)),
		"state_ticks": _s_int(s, ["state_age", "stateAge", "state_ticks", "stateTicks"], 0),
		"hitstun_ticks": _s_int(s, ["hitstun_ticks", "hitstunTicks"], 0),
		"blockstun_ticks": _s_int(s, ["blockstun_ticks", "blockstunTicks", "blockstun"], 0),
		"block_ticks": _s_int(s, ["block_ticks", "blockTicks"], 0),
		"parry_cooldown": parry_cooldown,
		"invuln_ticks": invuln_ticks,
		"invulnerable": _s_bool(s, ["invulnerable"], invuln_ticks > 0),
		"can_parry": _s_bool(s, ["can_parry", "canParry"], parry_cooldown <= 0),
		"can_ultimate": _s_bool(s, ["can_ultimate", "canUltimate"], meter >= float(ULTIMATE_COST) and ultimate_cooldown <= 0),
		"can_transform": _s_bool(s, ["can_transform", "canTransform"], (not forms.is_empty()) and meter >= float(TRANSFORM_COST) and transform_left <= 0),
		"dash_cooldown": _s_int(s, ["dash_cooldown", "dashCooldownTicks", "dash_cooldown_ticks"], 0),
		"air_jump_used": _s_bool(s, ["air_jump_used", "airJumpUsed"], false),
		"air_dash_used": _s_bool(s, ["air_dash_used", "airDashUsed"], false),
		"combo_hits": _s_int(s, ["combo_hits", "comboHits"], 0),
		"held": _s_int(s, ["held"], 0),
		"ultimate_cooldown": ultimate_cooldown,
		"rounds_won": _s_int(s, ["rounds_won", "roundsWon"], 0),
		"run_speed": _s_float(s, ["run_speed", "runSpeed"], float(stats.get("runSpeed", stats.get("run_speed", 6.4)))),
		"air_speed": _s_float(s, ["air_speed", "airSpeed"], float(stats.get("airSpeed", stats.get("air_speed", 4.2)))),
		"cooldowns": s.get("cooldowns", {}) if s.get("cooldowns") is Dictionary else {},
	}


static func _state_of(s: Dictionary) -> String:
	var v: Variant = s.get("state", "idle")
	return str(v) if (v is String or v is StringName) else "idle"


# ---------------------------------------------------------------------------
# Tolerant readers for raw battle/state dictionaries
# ---------------------------------------------------------------------------

static func _s_float(s: Dictionary, keys: Array, fallback: float) -> float:
	for key in keys:
		if s.has(key) and s[key] != null and (s[key] is int or s[key] is float):
			return float(s[key])
	return fallback


static func _s_int(s: Dictionary, keys: Array, fallback: int) -> int:
	for key in keys:
		if s.has(key) and s[key] != null and (s[key] is int or s[key] is float):
			return int(s[key])
	return fallback


static func _s_str(s: Dictionary, keys: Array, fallback: String) -> String:
	for key in keys:
		if s.has(key) and s[key] != null and (s[key] is String or s[key] is StringName):
			return str(s[key])
	return fallback


static func _s_bool(s: Dictionary, keys: Array, fallback: bool) -> bool:
	for key in keys:
		if s.has(key) and s[key] != null:
			var v: Variant = s[key]
			if v is bool:
				return v
			if v is int or v is float:
				return float(v) != 0.0
	return fallback


static func _b_int(s: Dictionary, keys: Array, fallback: int) -> int:
	return _s_int(s, keys, fallback)


static func _b_bool(s: Dictionary, keys: Array, fallback: bool) -> bool:
	return _s_bool(s, keys, fallback)


static func _b_str(s: Dictionary, keys: Array, fallback: String) -> String:
	return _s_str(s, keys, fallback)


static func _b_arr(s: Dictionary, keys: Array) -> Array:
	for key in keys:
		if s.has(key) and s[key] is Array:
			return s[key]
	return []
