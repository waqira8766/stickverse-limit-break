class_name Battle
extends RefCounted
## Deterministic 60 Hz match driver — port of src/combat/Battle.ts.
##
## Owns the match state machine (intro → fight → roundEnd → matchEnd), the round
## timer, hitstop, projectiles/zones, pushbox separation, KO detection and the
## event stream. Fighters are plain Dictionaries keyed by the CONTRACTS state
## keys, so HUD/AI/views read them directly and replays compare cheaply.
##
## Seams (orchestrator/W4/W16 wire these; battle works standalone for tests):
##   fighter_step: Callable   → fighter_step.call(state, opponent_state, frame, battle)
##                              when unset, _fallback_step() advances locomotion.
##   move_source: Callable    → move_source.call(state, move_id) -> MoveDef
##                              when a fighter only carries move_id in its state.
##   ability_resolver: Callable → ability_resolver.call(&verb, battle[, index])
##                              verbs: "update", "update_projectiles",
##                              "update_zones", "round_reset", "ultimate_start",
##                              "cinematic_tick". W16 owns the implementation.
##
## Battle writes these fighter keys (in addition to reading the CONTRACTS set):
##   guard, block_ticks, blockstun_ticks, parry_cooldown, guard_regen_delay,
##   combo_damage, combo_timer, counter_used, transformed, invuln_ticks,
##   ultimate_cooldown, max_combo_this_round, buffered_press, buffer_timer,
##   events (queued FighterEvent dicts), move (MoveDef), used_hits (Array).

const Arbiter := preload("res://scripts/combat/arbiter.gd")
const RngCore := preload("res://scripts/core/rng.gd")
const InputFrame := preload("res://scripts/core/input_frame.gd")

const PHASE_INTRO := "intro"
const PHASE_FIGHT := "fight"
const PHASE_ROUND_END := "roundEnd"
const PHASE_MATCH_END := "matchEnd"

## FIGHT.introTicks (src/core/constants.ts); SimConst does not carry it yet.
const INTRO_TICKS := 100
## PHYSICS.gravity / pushRadius * 2 (2.5D pushbox resolves on the screen axis).
const GRAVITY := -34.0
const PUSH_MIN_GAP := 0.56 * 2.0
const AIR_GAP := 2.2
const INPUT_BUFFER_TICKS := 9
const DEFAULT_SEED := 0x571cab1e

## Event names mirroring src/core/Events.ts (SvcEvents.Names covers most).
const EV_ANNOUNCE := &"announce"
const EV_HIT := &"hit"
const EV_BLOCK := &"block"
const EV_PARRY := &"parry"
const EV_COMBO := &"combo"
const EV_ROUND_START := &"roundStart"
const EV_ROUND_END := &"roundEnd"
const EV_MATCH_END := &"matchEnd"
const EV_ULTIMATE_START := &"ultimateStart"
const EV_ULTIMATE_END := &"ultimateEnd"
const EV_TRANSFORM := &"transform"
const EV_SHAKE := &"shake"
const EV_FLASH := &"flash"
const EV_SLOWMO := &"slowmo"
const EV_LETTERBOX := &"letterbox"
const EV_SPEEDLINES := &"speedlines"
const EV_IMPACT_FRAME := &"impactFrame"
const EV_SFX := &"sfx"
const EV_HITSTOP := &"hitstop"
const EV_VFX := &"vfx"
const EV_FIGHTER_EVENT := &"fighterEvent"
const EV_TOAST := &"toast"


## Silent bus used when SvcEvents is unavailable (headless `-s` test runs).
class NoopBus:
	extends RefCounted

	func emit_event(_name: StringName, _payload: Dictionary = {}) -> void:
		pass

	func subscribe(_name: StringName, _handler: Callable) -> Callable:
		return Callable()

	func unsubscribe(_name: StringName, _handler: Callable) -> void:
		pass


var event_bus: Object = null
var rng: Rng = null
var fighters: Array[Dictionary] = []
## Optional W4 FighterSim instances, index-aligned with `fighters`. When bound,
## `fighters[i]` is that sim's authoritative `state` dictionary and battle
## delegates mutations to the sim methods (single source of truth).
var sims: Array = []
## Optional W16 AbilitySystem (resolve/tick) and CinematicUltimate director.
var ability_system: Object = null
var cinematic_director: Object = null
var phase: String = PHASE_INTRO
var round_number: int = 1
var phase_ticks: int = 0
var tick_count: int = 0
var round_timer_ticks: int = 0
var hitstop_ticks: int = 0
var projectiles: Array = []
var zones: Array = []
## -1 mirrors the TS `null` winner (draw).
var winner: int = -1
var match_winner: int = -1
var last_inputs: Array = [null, null]
var options: Dictionary = {}
var fighter_step: Callable = Callable()
var move_source: Callable = Callable()
var ability_resolver: Callable = Callable()
var cinematic_active: bool = false

var _shake_counter: float = 0.0
var _ability_ctx: Dictionary = {}


func _init(bus: Object = null, opts: Dictionary = {}) -> void:
	options = opts.duplicate(true)
	event_bus = bus if bus != null else _default_bus()
	var seed_value: Variant = options.get("seed", DEFAULT_SEED)
	rng = RngCore.new(seed_value)
	round_timer_ticks = SimConst.Fight.ROUND_SECONDS * SimConst.FIXED_HZ


func _default_bus() -> Object:
	# Resolve the SvcEvents autoload through the SceneTree instead of the bare
	# global identifier: a bare autoload name fails to compile in headless
	# `-s` test runs, which made Battle unusable outside the running game.
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var root_node := (loop as SceneTree).root
		if root_node != null:
			var bus: Node = root_node.get_node_or_null(^"SvcEvents")
			if bus != null:
				return bus
	return NoopBus.new()


# ---------------------------------------------------------------------------
# Match lifecycle
# ---------------------------------------------------------------------------

## a/b are fighter definitions (CONTRACTS JSON envelope as Dictionary, or an
## object exposing the same fields). Pass `{"sims": [FighterSim, FighterSim]}`
## to drive real W4 sims (their `state` dicts become `fighters`), or
## `{"ability_system": AbilitySystem, ...}` for W16 specials.
func start_match(a: Variant, b: Variant, opts: Dictionary = {}) -> void:
	for key in opts.keys():
		options[key] = opts[key]
	fighters.clear()
	sims = []
	fighters.append(_make_fighter_state(a, 0))
	fighters.append(_make_fighter_state(b, 1))
	var provided_sims: Variant = options.get("sims", null)
	if provided_sims is Array and (provided_sims as Array).size() == 2:
		for i in 2:
			bind_fighter_sim(i, (provided_sims as Array)[i])
	var provided_abilities: Variant = options.get("ability_system", null)
	if provided_abilities is Object:
		ability_system = provided_abilities
	reset_fighter(0, -SimConst.Arena.START_GAP, 1, false)
	reset_fighter(1, SimConst.Arena.START_GAP, -1, false)
	_apply_loadout(0)
	_apply_loadout(1)
	round_number = 1
	phase = PHASE_INTRO
	phase_ticks = 0
	tick_count = 0
	round_timer_ticks = SimConst.Fight.ROUND_SECONDS * SimConst.FIXED_HZ
	hitstop_ticks = 0
	projectiles = []
	zones = []
	_ability_ctx = {}
	cinematic_active = false
	cinematic_director = null
	winner = -1
	match_winner = -1
	_shake_counter = 0.0
	_emit(EV_ROUND_START, {"round": 1})
	_emit(EV_ANNOUNCE, {"text": "ROUND 1", "sub": "LIMIT BREAK PROTOCOL", "tone": "neutral", "ticks": 75})


## Attach a W4 FighterSim: `fighters[index]` becomes the sim's state dict and
## the sim's contract keys are mirrored for HUD/AI/VFX readers.
func bind_fighter_sim(index: int, sim: Variant) -> void:
	if index < 0 or index > 1:
		return
	if not (sim is Object) or not (sim as Object).has_method("simulate"):
		return
	var sim_state: Variant = (sim as Object).get("state")
	if not (sim_state is Dictionary):
		return
	while sims.size() <= index:
		sims.append(null)
	sims[index] = sim
	fighters[index] = sim_state
	fighters[index]["sim"] = sim
	fighters[index]["index"] = index
	fighters[index]["definition"] = (sim as Object).get("definition")
	var meta: Variant = (sim as Object).get("meta")
	var meta_dict: Dictionary = meta if meta is Dictionary else {}
	fighters[index]["id"] = str(meta_dict.get("id", "fighter_%d" % index))
	fighters[index]["name"] = str(meta_dict.get("name", "Fighter %d" % index))
	fighters[index]["energy_color"] = _definition_energy(fighters[index]["definition"])



func rematch() -> void:
	if fighters.is_empty():
		return
	start_match(fighters[0].get("definition"), fighters[1].get("definition"), options)


func fighters_ready() -> bool:
	return fighters.size() == 2


func round_time_seconds() -> int:
	return ceili(float(round_timer_ticks) / 60.0)


func is_fighting() -> bool:
	return phase == PHASE_FIGHT and not cinematic_active


func screen_shake_scale() -> float:
	return _shake_counter


func debug_snapshot() -> Dictionary:
	return {"tick": tick_count, "phase": phase, "round": round_number}


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

## Advance exactly one 60 Hz tick. Input frames are Dictionaries from
## SimInput.make(); the simulation never reads wall-clock time or delta.
func tick(p1_frame: Dictionary, p2_frame: Dictionary, is_cpu: bool = false) -> void:
	var _unused := is_cpu  # Never branch on input origin (determinism rule).
	if not fighters_ready():
		return
	tick_count += 1
	last_inputs = [p1_frame, p2_frame]

	if phase == PHASE_INTRO:
		phase_ticks += 1
		_step_fighter(0, InputFrame.EMPTY)
		_step_fighter(1, InputFrame.EMPTY)
		_drain_fighter_events()
		if phase_ticks >= INTRO_TICKS:
			_begin_fight()
		return

	if cinematic_active:
		if cinematic_director != null and cinematic_director.has_method("update"):
			cinematic_director.call("update", ability_context())
		if ability_resolver.is_valid():
			ability_resolver.call(&"cinematic_tick", self)
		_drain_fighter_events()
		return

	if phase == PHASE_ROUND_END:
		phase_ticks += 1
		_step_fighter(0, InputFrame.EMPTY)
		_step_fighter(1, InputFrame.EMPTY)
		_drain_fighter_events()
		if phase_ticks >= SimConst.Fight.ROUND_END_TICKS:
			next_round_or_match()
		return

	if phase == PHASE_MATCH_END:
		return

	# Fight phase.
	if hitstop_ticks > 0:
		# Hitstop freezes fighter/attack/projectile ticks; inputs stay buffered.
		for i in 2:
			var frozen := fighters[i]
			var frozen_sim := _sim_of(frozen)
			if frozen_sim != null and frozen_sim.has_method("cache_input_only"):
				frozen_sim.call("cache_input_only", p1_frame if i == 0 else p2_frame)
			else:
				_observe_input(frozen, p1_frame if i == 0 else p2_frame)
		hitstop_ticks -= 1
		return

	_observe_for_tick(fighters[0], p1_frame)
	_observe_for_tick(fighters[1], p2_frame)

	for i in 2:
		var state := fighters[i]
		if can_ultimate(state) and (_buffered_press(state) & SimConst.BTN.ULTIMATE) != 0:
			start_ultimate(i)
			_drain_fighter_events()
			return

	_step_fighter(0, p1_frame)
	_step_fighter(1, p2_frame)
	_update_abilities()
	_drain_fighter_events()

	_resolve_melee_hits()
	if ability_resolver.is_valid():
		ability_resolver.call(&"update_projectiles", self, 1)
		ability_resolver.call(&"update_zones", self, 1)
	separate_fighters()

	if round_timer_ticks > 0:
		round_timer_ticks -= 1
	check_round_end()
	if _shake_counter > 0.0:
		_shake_counter = maxf(0.0, _shake_counter - 1.0)


func _begin_fight() -> void:
	phase = PHASE_FIGHT
	phase_ticks = 0
	round_timer_ticks = SimConst.Fight.ROUND_SECONDS * SimConst.FIXED_HZ
	for state: Dictionary in fighters:
		# Contract keys are backed by FighterSim property accessors when bound,
		# so writing the dict updates the sim's state name + age as well.
		state["state"] = "idle"
		state["state_ticks"] = 0
		state["state_age"] = 0
		state["blocking"] = false
	_emit(EV_ROUND_START, {"round": round_number})
	_emit(EV_ANNOUNCE, {"text": "FIGHT!", "sub": "", "tone": "danger", "ticks": 54})
	_emit(EV_SFX, {"id": "fight_call"})
	if ability_resolver.is_valid():
		ability_resolver.call(&"round_reset", self)


# ---------------------------------------------------------------------------
# Fighter construction / reset
# ---------------------------------------------------------------------------

func _make_fighter_state(definition: Variant, index: int) -> Dictionary:
	var stats: Variant = Arbiter._field(definition, ["stats"], {})
	var style: Variant = Arbiter._field(definition, ["style"], {})
	var palette: Variant = Arbiter._field(style, ["palette"], {})
	var max_health := maxf(1.0, Arbiter._field(stats, ["maxHealth", "max_health"], 1000.0))
	var energy := Arbiter._field(style, ["energy"], null)
	if energy == null:
		energy = Arbiter._field(palette, ["energy"], "#ffcf5c")
	var state := {
		"id": str(Arbiter._field(definition, ["id"], "fighter_%d" % index)),
		"name": str(Arbiter._field(definition, ["name"], "Fighter %d" % index)),
		"index": index,
		"definition": definition,
		"energy_color": str(energy),
		# Position / velocity (x = screen axis, z = cosmetic depth).
		"x": 0.0, "y": 0.0, "z": 0.0,
		"prev_x": 0.0, "prev_y": 0.0, "prev_z": 0.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0,
		"facing": 1,
		# Vitals.
		"health": max_health, "max_health": max_health,
		"meter": 0.0, "energy": 0.0,
		"guard": Arbiter.Tuning.GUARD_METER_MAX,
		"rounds_won": 0,
		# State machine.
		"state": "intro", "state_age": 0, "state_ticks": 0,
		"move": null, "move_id": "", "move_tick": 0, "used_hits": [],
		"hitstun_ticks": 0, "blockstun_ticks": 0, "invuln_ticks": 0, "knockdown_ticks": 0,
		"airborne": false, "grounded": true, "crouching": false, "blocking": false,
		"combo_hits": 0, "combo_damage": 0.0, "combo_timer": 0,
		"max_combo_this_round": 0,
		"transform_ticks_left": 0, "form_index": 0, "available_forms": 0,
		"transformed": false,
		"buffered_press": 0, "buffer_timer": 0,
		"parry_cooldown": 0, "block_ticks": 0, "guard_regen_delay": 0,
		"counter_used": false, "ultimate_cooldown": 0,
		"modifiers": {},
		"walk_speed": Arbiter._field(stats, ["walkSpeed", "walk_speed"], 3.2),
		"run_speed": Arbiter._field(stats, ["runSpeed", "run_speed"], 6.4),
		"energy_regen": Arbiter._field(stats, ["energyRegen", "energy_regen"], 0.05),
		"input": InputFrame.EMPTY,
		"held": 0, "pressed": 0,
		"events": [],
	}
	return state


## reset_for_round per FighterSim.ts. W4's FighterSim owns this method; when a
## sim object is attached under "sim" we delegate and still mirror the dict keys
## the HUD/AI read.
func reset_fighter(index: int, x: float, facing: int, keep_meter: bool) -> void:
	if index < 0 or index >= fighters.size():
		return
	var state := fighters[index]
	var sim: Variant = state.get("sim", null)
	if sim is Object and (sim as Object).has_method("reset_for_round"):
		sim.call("reset_for_round", x, facing, keep_meter)
		var sim_state: Variant = (sim as Object).get("state")
		if sim_state is Dictionary:
			fighters[index] = sim_state
			state = fighters[index]
		state["sim"] = sim
		state["index"] = index
		state["definition"] = (sim as Object).get("definition")
		state["id"] = str(state.get("id", "fighter_%d" % index))
		state["name"] = str(state.get("name", "Fighter %d" % index))
		state["energy_color"] = _definition_energy(state["definition"])
	var max_health := float(state.get("max_health", 1000.0))
	var meter := float(state.get("meter", 0.0))
	state["health"] = max_health
	state["guard"] = Arbiter.Tuning.GUARD_METER_MAX
	state["meter"] = maxf(meter, 20.0) if keep_meter else 0.0
	state["energy"] = state["meter"]
	state["x"] = clampf(x, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	state["prev_x"] = state["x"]
	state["y"] = 0.0
	state["z"] = 0.0
	state["prev_y"] = 0.0
	state["prev_z"] = 0.0
	state["vx"] = 0.0
	state["vy"] = 0.0
	state["vz"] = 0.0
	state["facing"] = facing
	state["state"] = "intro"
	state["state_ticks"] = 0
	state["state_age"] = 0
	state["move"] = null
	state["move_id"] = ""
	state["move_tick"] = 0
	var sim_used: Variant = sim.get("used_hits") if sim is Object else null
	if sim_used is Dictionary:
		# Share W4's retired-window set so arbiter and sim agree on hit-once.
		state["used_hits"] = sim_used
	else:
		state["used_hits"] = []
	state["counter_used"] = false
	state["buffered_press"] = 0
	state["buffer_timer"] = 0
	state["transformed"] = false
	state["transform_ticks_left"] = 0
	state["form_index"] = 0
	state["available_forms"] = 0
	state["parry_cooldown"] = 0
	state["block_ticks"] = 0
	state["guard_regen_delay"] = 0
	state["hitstun_ticks"] = 0
	state["blockstun_ticks"] = 0
	state["invuln_ticks"] = 0
	state["knockdown_ticks"] = 0
	state["combo_hits"] = 0
	state["combo_damage"] = 0.0
	state["combo_timer"] = 0
	state["max_combo_this_round"] = 0
	state["airborne"] = false
	state["grounded"] = true
	state["crouching"] = false
	state["blocking"] = false
	state["ultimate_cooldown"] = 0
	state["events"] = []
	state["input"] = InputFrame.EMPTY
	state["held"] = 0
	state["pressed"] = 0


## Form availability and loadout modifiers must survive round transitions
## (Battle.ts applyLoadout comments) — challenge data, not combat state.
func _apply_loadout(index: int) -> void:
	var state := fighters[index]
	var form_levels: Variant = options.get("form_levels", null)
	var definition: Variant = state.get("definition")
	var forms: Variant = Arbiter._field(definition, ["forms"], [])
	var available := 0
	if forms is Array:
		available = (forms as Array).size()
	if form_levels is Array and (form_levels as Array).size() > index:
		available = int((form_levels as Array)[index])
	state["available_forms"] = maxi(0, available)
	var modifiers: Variant = options.get("modifiers", null)
	if modifiers is Array and (modifiers as Array).size() > index:
		state["modifiers"] = (modifiers as Array)[index]
	var sim: Variant = state.get("sim", null)
	if sim is Object:
		if (sim as Object).has_method("set_available_forms"):
			sim.call("set_available_forms", state["available_forms"])
		if (sim as Object).has_method("set_modifiers"):
			sim.call("set_modifiers", state.get("modifiers", {}))


# ---------------------------------------------------------------------------
# Fighter stepping (W4 seam + deterministic fallback)
# ---------------------------------------------------------------------------

func _observe_input(state: Dictionary, frame: Dictionary) -> void:
	state["input"] = frame
	state["held"] = int(frame.get("held", 0))
	state["pressed"] = int(frame.get("pressed", 0))
	var pressed := int(frame.get("pressed", 0))
	if pressed != 0:
		state["buffered_press"] = int(state.get("buffered_press", 0)) | pressed
		state["buffer_timer"] = INPUT_BUFFER_TICKS


## Routes one input frame to the sim when bound (sim owns the input buffer).
func _observe_for_tick(state: Dictionary, frame: Dictionary) -> void:
	var sim := _sim_of(state)
	if sim != null:
		sim.call("observe_input", frame)
		return
	_observe_input(state, frame)


func _step_fighter(index: int, frame: Dictionary) -> void:
	var state := fighters[index]
	var opponent := fighters[1 - index]
	if fighter_step.is_valid():
		# Integration harness (MatchController) owns dict↔sim sync + stepping.
		fighter_step.call(state, opponent, frame, self)
		return
	var sim := _sim_of(state)
	var opponent_sim := _sim_of(opponent)
	if sim != null and opponent_sim != null and sim.has_method("simulate"):
		# W4 owns the per-tick fighter state machine; battle passes the ability
		# context so specials can read projectiles without a hard dependency.
		sim.call("observe_input", frame)
		sim.call("simulate", opponent_sim, ability_context())
		_mirror_sim(state, sim)
		return
	_observe_input(state, frame)
	_fallback_step(state, opponent, frame)
	state["meter"] = clampf(float(state.get("meter", 0.0)), 0.0, Arbiter.Tuning.METER_MAX)
	state["energy"] = state["meter"]


## The optional W4 FighterSim bound to a fighter state dict ("sim" key).
func _sim_of(state: Dictionary) -> Variant:
	var sim: Variant = state.get("sim", null)
	if sim is Object and (sim as Object).has_method("simulate"):
		return sim
	return null


## Copy non-contract sim internals the HUD reads (guard/block/combo) into the
## shared state dict. Contract keys are already written by FighterSim itself.
func _mirror_sim(state: Dictionary, sim: Variant) -> void:
	# Health/stun must flow back too, otherwise the next dict→sim sync in
	# MatchController overwrites the sim's damage with the stale dict value.
	state["health"] = float((sim as Object).get("health"))
	state["hitstun_ticks"] = int((sim as Object).get("hitstun_ticks"))
	state["state"] = str((sim as Object).get("state_name"))
	state["guard"] = float((sim as Object).get("guard"))
	state["block_ticks"] = int((sim as Object).get("block_ticks"))
	state["blockstun_ticks"] = int((sim as Object).get("blockstun_ticks"))
	state["combo_damage"] = float((sim as Object).get("combo_damage"))
	state["combo_timer"] = int((sim as Object).get("combo_timer"))
	state["parry_cooldown"] = int((sim as Object).get("parry_cooldown"))
	state["counter_used"] = bool((sim as Object).get("counter_used"))
	state["guard_regen_delay"] = int((sim as Object).get("guard_regen_delay"))
	state["form_index"] = int((sim as Object).get("form_index"))
	state["transformed"] = bool((sim as Object).get("transformed"))
	state["ultimate_cooldown"] = int((sim as Object).get("ultimate_cooldown"))
	var move_value: Variant = (sim as Object).get("move")
	state["move"] = move_value if move_value is Dictionary and not (move_value as Dictionary).is_empty() else null
	state["move_id"] = str((sim as Object).get("move_id"))
	state["meter"] = clampf(float(state.get("meter", 0.0)), 0.0, Arbiter.Tuning.METER_MAX)
	state["energy"] = state["meter"]


func _buffered_press(state: Dictionary) -> int:
	var sim := _sim_of(state)
	if sim != null:
		return int((sim as Object).get("buffered_press"))
	return int(state.get("buffered_press", 0))


## Fighter move data: dict state `move` (fallback path) or the sim's MoveDef
## dictionary (W4 keeps `move` outside `state`).
func _move_of(state: Dictionary) -> Variant:
	var move: Variant = state.get("move", null)
	if move is Dictionary and (move as Dictionary).is_empty():
		move = null
	if move == null:
		var sim := _sim_of(state)
		if sim != null:
			var sim_move: Variant = (sim as Object).get("move")
			if sim_move is Dictionary and not (sim_move as Dictionary).is_empty():
				move = sim_move
	if move == null:
		var move_id := str(state.get("move_id", ""))
		if move_id != "" and move_source.is_valid():
			move = move_source.call(state, move_id)
	return move


func _definition_energy(definition: Variant) -> String:
	var style: Variant = Arbiter._field(definition, ["style"], {})
	var palette: Variant = Arbiter._field(style, ["palette"], {})
	var energy: Variant = Arbiter._field(style, ["energy"], null)
	if energy == null:
		energy = Arbiter._field(palette, ["energy"], "#ffcf5c")
	return str(energy)



## Placeholder locomotion/state advance used until W4 wires fighter_step. It is
## intentionally minimal: walk/block/crouch, attack windows, timers, gravity and
## knockdown recovery — enough for headless battle tests, never a redesign.
func _fallback_step(state: Dictionary, opponent: Dictionary, frame: Dictionary) -> void:
	_tick_timers(state)
	state["state_age"] = int(state.get("state_age", 0)) + 1
	state["state_ticks"] = int(state.get("state_ticks", 0)) + 1
	var current := str(state.get("state", "idle"))
	var held := int(frame.get("held", 0))
	var locked := _is_locked(current)
	if not locked and current != "attack":
		state["facing"] = 1 if float(state.get("x", 0.0)) <= float(opponent.get("x", 0.0)) else -1
	if current == "attack":
		state["move_tick"] = int(state.get("move_tick", 0)) + 1
		var move: Variant = state.get("move", null)
		if move == null or int(state.get("move_tick", 0)) >= Arbiter.move_duration(move):
			_end_move(state)
	elif current == "knockdown":
		if int(state.get("knockdown_ticks", 0)) <= 0 and _is_grounded(state):
			state["state"] = "idle"
			state["state_age"] = 0
			state["invuln_ticks"] = maxi(int(state.get("invuln_ticks", 0)), SimConst.Fight.WAKEUP_INVULN_TICKS)
			_fighter_event(state, "wakeup")
	elif not locked:
		var grounded_now := _is_grounded(state)
		if grounded_now and (held & SimConst.BTN.DOWN) != 0:
			state["state"] = "crouch"
			state["crouching"] = true
			state["blocking"] = false
			state["vx"] = 0.0
		elif grounded_now and (held & SimConst.BTN.BLOCK) != 0:
			if current != "block":
				state["state"] = "block"
				state["state_age"] = 0
				state["block_ticks"] = 0
				_fighter_event(state, "blockStart")
			state["block_ticks"] = int(state.get("block_ticks", 0)) + 1
			state["blocking"] = true
			state["crouching"] = (held & SimConst.BTN.DOWN) != 0
			state["vx"] = 0.0
		else:
			state["blocking"] = false
			state["crouching"] = false
			var dir := 0.0
			if (held & SimConst.BTN.RIGHT) != 0 and (held & SimConst.BTN.LEFT) == 0:
				dir = 1.0
			elif (held & SimConst.BTN.LEFT) != 0 and (held & SimConst.BTN.RIGHT) == 0:
				dir = -1.0
			var speed := float(state.get("walk_speed", 3.2))
			state["vx"] = dir * speed
			state["state"] = "walk" if dir != 0.0 else "idle"
	# Integrate velocities in tick units; gravity pulls airborne fighters down.
	var vx := float(state.get("vx", 0.0))
	var vy := float(state.get("vy", 0.0))
	var vz := float(state.get("vz", 0.0))
	state["x"] = clampf(float(state.get("x", 0.0)) + vx / float(SimConst.FIXED_HZ), SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	state["z"] = clampf(float(state.get("z", 0.0)) + vz / float(SimConst.FIXED_HZ), -2.6, 2.6)
	state["y"] = float(state.get("y", 0.0)) + vy / float(SimConst.FIXED_HZ)
	if float(state["y"]) > 0.0 or vy > 0.0:
		state["vy"] = vy + GRAVITY / float(SimConst.FIXED_HZ)
		state["airborne"] = true
		state["grounded"] = false
		if current == "air" or current == "idle" or current == "walk":
			state["state"] = "air"
	elif float(state["y"]) < 0.0:
		state["y"] = 0.0
		state["vy"] = 0.0
		state["airborne"] = false
		state["grounded"] = true
		if current == "launched":
			if float(state.get("health", 0.0)) <= 0.0:
				_enter_ko(state)
			else:
				state["state"] = "knockdown"
				state["state_age"] = 0
				state["knockdown_ticks"] = SimConst.Fight.WAKEUP_TICKS
				state["vx"] = vx * 0.25
				state["vz"] = 0.0
				_fighter_event(state, "knockdown")
		elif current == "air":
			state["state"] = "idle"
			state["state_age"] = 0
			state["vx"] = 0.0
			_fighter_event(state, "land")
	else:
		state["grounded"] = true
		state["airborne"] = false


func _tick_timers(state: Dictionary) -> void:
	if int(state.get("invuln_ticks", 0)) > 0:
		state["invuln_ticks"] = int(state["invuln_ticks"]) - 1
	if int(state.get("parry_cooldown", 0)) > 0:
		state["parry_cooldown"] = int(state["parry_cooldown"]) - 1
	if int(state.get("ultimate_cooldown", 0)) > 0:
		state["ultimate_cooldown"] = int(state["ultimate_cooldown"]) - 1
	if int(state.get("blockstun_ticks", 0)) > 0:
		state["blockstun_ticks"] = int(state["blockstun_ticks"]) - 1
	if int(state.get("knockdown_ticks", 0)) > 0:
		state["knockdown_ticks"] = int(state["knockdown_ticks"]) - 1
	if int(state.get("buffer_timer", 0)) > 0:
		state["buffer_timer"] = int(state["buffer_timer"]) - 1
	if int(state.get("combo_timer", 0)) > 0:
		state["combo_timer"] = int(state["combo_timer"]) - 1
		if int(state["combo_timer"]) == 0:
			state["combo_hits"] = 0
			state["combo_damage"] = 0.0
	if int(state.get("guard_regen_delay", 0)) > 0:
		state["guard_regen_delay"] = int(state["guard_regen_delay"]) - 1
	elif float(state.get("guard", Arbiter.Tuning.GUARD_METER_MAX)) < Arbiter.Tuning.GUARD_METER_MAX:
		state["guard"] = minf(Arbiter.Tuning.GUARD_METER_MAX, float(state["guard"]) + 0.22)
	if int(state.get("transform_ticks_left", 0)) > 0:
		state["transform_ticks_left"] = int(state["transform_ticks_left"]) - 1
		if int(state["transform_ticks_left"]) == 0:
			state["transformed"] = false
			state["form_index"] = 0
	if int(state.get("hitstun_ticks", 0)) > 0:
		state["hitstun_ticks"] = int(state["hitstun_ticks"]) - 1
		var current := str(state.get("state", ""))
		if int(state["hitstun_ticks"]) == 0 and (current == "hitstun" or current == "launched") and _is_grounded(state):
			state["state"] = "idle"
			state["state_age"] = 0
			state["vx"] = float(state.get("vx", 0.0)) * 0.25


func _is_locked(current: String) -> bool:
	# Mirrors FighterSim LOCKED; attack/block/crouch stay actionable and are
	# handled explicitly by _fallback_step.
	return current in ["hitstun", "launched", "knockdown", "transform", "cinematic", "ko", "intro", "win"]


func _is_grounded(state: Dictionary) -> bool:
	return float(state.get("y", 0.0)) <= 0.001


func _end_move(state: Dictionary) -> void:
	state["state"] = "idle"
	state["state_age"] = 0
	state["move"] = null
	state["move_id"] = ""
	state["move_tick"] = 0
	state["used_hits"] = []


# ---------------------------------------------------------------------------
# Melee resolution (Battle.ts resolveMeleeHits)
# ---------------------------------------------------------------------------

func _resolve_melee_hits() -> void:
	var pending: Array = []
	for i in 2:
		var attacker := fighters[i]
		var defender := fighters[1 - i]
		if str(attacker.get("state", "")) != "attack":
			continue
		var move: Variant = _move_of(attacker)
		if move == null:
			continue
		var dstate := str(defender.get("state", ""))
		if dstate == "ko" or dstate == "cinematic":
			continue
		var used: Variant = _used_hits_of(attacker)
		for hit in Arbiter.active_hits(move, int(attacker.get("move_tick", 0)), used):
			if Arbiter.is_invulnerable(defender):
				continue
			var point: Variant = Arbiter.test_hit(hit, attacker, defender)
			if point == null:
				continue
			_mark_used(attacker, used, Arbiter.hit_id(hit))
			pending.append({
				"attacker_index": i,
				"hit": Arbiter.normalize_melee(hit, Arbiter.move_kind(move)),
				"point": point,
				"source": "melee",
				"move_id": Arbiter.move_id(move),
				"hit_id": Arbiter.hit_id(hit),
			})
	for entry: Dictionary in pending:
		_resolve_pending(entry)
	if pending.size() > 0:
		check_round_end()


## Retired hit-window ids: Array (dict path) or Dictionary set (W4 sim), both
## accepted by CombatArbiter.active_hits.
func _used_hits_of(state: Dictionary) -> Variant:
	var used: Variant = state.get("used_hits", null)
	if used is Array or used is Dictionary:
		return used
	var sim := _sim_of(state)
	if sim != null:
		var sim_used: Variant = (sim as Object).get("used_hits")
		if sim_used is Dictionary:
			return sim_used
	state["used_hits"] = []
	return state["used_hits"]


func _mark_used(state: Dictionary, used: Variant, id: String) -> void:
	if used is Dictionary:
		(used as Dictionary)[id] = true
		return
	if used is Array:
		(used as Array).append(id)
		return
	state["used_hits"] = [id]



func _resolve_pending(entry: Dictionary) -> void:
	var atk_index := int(entry["attacker_index"])
	var attacker := fighters[atk_index]
	var defender := fighters[1 - atk_index]
	var dstate := str(defender.get("state", ""))
	if dstate == "ko" or dstate == "cinematic":
		return
	var result: Dictionary = Arbiter.resolve_hit(attacker, defender, entry["hit"], entry["point"])
	result["move_id"] = str(entry.get("move_id", ""))
	result["hit_id"] = str(entry.get("hit_id", ""))
	_apply_result(atk_index, result, entry["point"])


## Shared application step for melee, projectiles, zones and cinematics.
func _apply_result(atk_index: int, result: Dictionary, point: Vector3) -> void:
	if bool(result.get("countered", false)):
		_apply_counter(atk_index, result, point)
	elif bool(result.get("parried", false)):
		_apply_parry(atk_index, result, point)
	elif bool(result.get("blocked", false)):
		_apply_block(atk_index, result, point)
	elif bool(result.get("hit", false)):
		_apply_clean_hit(atk_index, result, point)


func _apply_clean_hit(atk_index: int, result: Dictionary, point: Vector3) -> void:
	var attacker := fighters[atk_index]
	var defender := fighters[1 - atk_index]
	var side := _side(atk_index)
	var damage := float(result.get("damage", 0.0))
	var impact := str(result.get("impact", "fist"))
	var critical := bool(result.get("counter", false))
	var kind := str(result.get("kind", "normal"))

	# Order mirrors FighterSim + Battle.ts: damage, stun, combo, meter, events.
	_receive_damage(defender, damage)
	_set_hitstun(
		defender,
		int(result.get("hitstun_ticks", 0)),
		result.get("knockback", Vector2.ZERO),
		float(result.get("knockback_z", 0.0)),
		bool(result.get("launch", false)),
		bool(result.get("knockdown", false)),
	)
	_add_combo(attacker, float(result.get("event_damage", 0.0)))
	attacker["combo_timer"] = int(result.get("combo_timer", 0))
	_gain_meter(attacker, float(result.get("meter_attacker", 0.0)))
	_gain_meter(defender, float(result.get("meter_defender", 0.0)))

	var combo_hits := int(attacker.get("combo_hits", 0))
	_emit(EV_HIT, _hit_payload(attacker, defender, result, point, false, false, critical, combo_hits, float(result.get("event_damage", 0.0))))
	_emit(EV_COMBO, {"side": side, "hits": combo_hits, "damage": float(attacker.get("combo_damage", 0.0))})
	emit_vfx("counter_hit" if critical else "hit_spark", point.x, point.y, point.z, {
		"color": "#fff3c4" if critical else _energy_color(attacker),
		"scale": clampf(damage / 42.0, 0.7, 1.6),
		"side": side,
		"dirX": int(attacker.get("facing", 1)),
		"intensity": clampf(damage / 70.0, 0.4, 1.4),
	})
	if impact == "heavy" or impact == "slam":
		emit_sfx("hit_heavy", 0.85)
	elif impact == "energy":
		emit_sfx("hit_energy", 0.85)
	else:
		emit_sfx("hit_light", 0.85)
	var stopping := int(result.get("hitstop_ticks", 0))
	add_hitstop(stopping)
	shake(clampf(damage / 90.0, 0.15, 1.3), roundi(float(stopping) * 2.5))
	if damage > 55.0 or impact == "heavy" or impact == "slam":
		_emit(EV_IMPACT_FRAME, {"strength": clampf(damage / 100.0, 0.2, 0.8), "invert": false})
		_emit(EV_SPEEDLINES, {"strength": clampf(damage / 100.0, 0.2, 0.8), "ticks": 8})
	if kind == "special" or impact == "energy" or impact == "void":
		_emit(EV_FLASH, {"color": _energy_color(attacker), "opacity": 0.18, "ticks": 3})
	if combo_hits >= 4:
		_emit(EV_TOAST, {"text": "%d HIT" % combo_hits})
	check_round_end()


func _apply_block(atk_index: int, result: Dictionary, point: Vector3) -> void:
	var attacker := fighters[atk_index]
	var defender := fighters[1 - atk_index]
	var side := _side(atk_index)
	var chip := float(result.get("chip_damage", 0.0))
	if chip > 0.0:
		_receive_damage(defender, chip)
	var defender_sim := _sim_of(defender)
	if defender_sim != null:
		defender_sim.set("guard", maxf(0.0, float(defender_sim.get("guard")) - float(result.get("guard_damage", 0.0))))
	else:
		defender["guard"] = maxf(0.0, float(defender.get("guard", Arbiter.Tuning.GUARD_METER_MAX)) - float(result.get("guard_damage", 0.0)))
	_apply_block_push(defender, result.get("knockback", Vector2.ZERO), int(result.get("blockstun_ticks", 0)))
	_gain_meter(defender, float(result.get("meter_defender", 0.0)))
	_gain_meter(attacker, float(result.get("meter_attacker", 0.0)))
	if bool(result.get("guard_broken", false)):
		_break_guard(defender)
		_emit(EV_SHAKE, {"strength": 0.8, "ticks": 18})
	_emit(EV_BLOCK, _hit_payload(attacker, defender, result, point, true, false, false, int(attacker.get("combo_hits", 0)), chip))
	emit_vfx("block_spark", point.x, point.y, point.z, {
		"color": _energy_color(defender),
		"scale": 0.8,
		"side": _side(1 - atk_index),
	})
	add_hitstop(int(result.get("hitstop_ticks", 0)))
	emit_sfx("block", 0.7)
	check_round_end()


func _apply_parry(atk_index: int, result: Dictionary, point: Vector3) -> void:
	var attacker := fighters[atk_index]
	var defender := fighters[1 - atk_index]
	var side := _side(atk_index)
	_parry_success(defender)
	_parry_stunned(attacker, int(result.get("attacker_stun_ticks", 0)))
	_emit(EV_PARRY, _hit_payload(attacker, defender, result, point, false, true, true, int(attacker.get("combo_hits", 0)), 0.0))
	emit_vfx("parry_flash", point.x, point.y, point.z, {
		"color": _energy_color(defender),
		"scale": 1.3,
		"side": _side(1 - atk_index),
	})
	var tone := "void" if str(defender.get("id", "")) == "shiro" else "hero"
	_emit(EV_ANNOUNCE, {"text": "PERFECT PARRY", "sub": "TURN STOLEN", "tone": tone, "ticks": 55})
	_emit(EV_IMPACT_FRAME, {"strength": 0.55, "invert": true})
	_emit(EV_SHAKE, {"strength": 0.5, "ticks": 12})
	add_hitstop(14)
	emit_sfx("parry", 1.0)


func _apply_counter(atk_index: int, result: Dictionary, point: Vector3) -> void:
	var attacker := fighters[atk_index]
	var defender := fighters[1 - atk_index]
	var side := _side(atk_index)
	_trigger_counter(defender)
	_parry_stunned(attacker, int(result.get("attacker_stun_ticks", 0)))
	var reflect := float(result.get("attacker_health_loss", Arbiter.Tuning.COUNTER_REFLECT_DAMAGE))
	attacker["health"] = maxf(0.0, float(attacker.get("health", 0.0)) - reflect)
	var payload := _hit_payload(attacker, defender, result, point, false, true, true, 0, reflect)
	payload["impact"] = "void"
	payload["facing"] = int(defender.get("facing", 1))
	_emit(EV_PARRY, payload)
	emit_vfx("counter_reflect", point.x, 1.2, 0.0, {
		"color": _energy_color(defender),
		"scale": 1.6,
		"side": _side(1 - atk_index),
	})
	_emit(EV_ANNOUNCE, {"text": "REPULSION", "sub": "SPACE REFLECTED", "tone": "void", "ticks": 50})
	add_hitstop(int(result.get("hitstop_ticks", 12)))
	shake(0.9, 20)
	emit_sfx("counter", 1.0)
	if float(attacker.get("health", 0.0)) <= 0.0:
		_enter_ko(attacker)
	check_round_end()


# ---------------------------------------------------------------------------
# Fighter effect application (FighterSim method ports)
# ---------------------------------------------------------------------------

func _receive_damage(state: Dictionary, amount: float) -> void:
	if str(state.get("state", "")) == "ko":
		return
	var sim := _sim_of(state)
	if sim != null and sim.has_method("receive_damage"):
		sim.call("receive_damage", amount)
		_mirror_sim(state, sim)
		return
	state["health"] = maxf(0.0, float(state.get("health", 0.0)) - amount)
	_gain_meter(state, Arbiter.Tuning.METER_ON_TAKE_HIT)
	state["guard_regen_delay"] = 90
	if float(state.get("health", 0.0)) <= 0.0:
		_enter_ko(state)


func _enter_ko(state: Dictionary) -> void:
	if str(state.get("state", "")) == "ko":
		return
	var sim := _sim_of(state)
	if sim != null and sim.has_method("enter_ko"):
		sim.call("enter_ko")
		_mirror_sim(state, sim)
		return
	if str(state.get("state", "")) == "transform":
		_resolve_interrupted_transform(state)
	state["health"] = 0.0
	state["state"] = "ko"
	state["state_age"] = 0
	state["state_ticks"] = 0
	state["move"] = null
	state["move_id"] = ""
	state["move_tick"] = 0
	state["blocking"] = false
	_fighter_event(state, "ko")


func _enter_win(state: Dictionary) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("enter_win"):
		sim.call("enter_win")
		return
	state["state"] = "win"
	state["state_age"] = 0
	state["state_ticks"] = 0
	state["vx"] = 0.0
	state["vy"] = 0.0
	state["move"] = null
	state["move_id"] = ""
	state["buffered_press"] = 0


func _set_hitstun(state: Dictionary, hitstun: int, knockback: Vector2, knockback_z: float, launch: bool, knockdown: bool) -> void:
	if str(state.get("state", "")) == "ko":
		return
	var sim := _sim_of(state)
	if sim != null and sim.has_method("set_hitstun"):
		# Arbiter already folded the counter bonus into hitstun; set_hitstun
		# itself never adds one, so values stay exact.
		sim.call("set_hitstun", hitstun, [knockback.x, knockback.y, knockback_z], launch)
		if knockdown and not launch:
			state["state"] = "knockdown"
			state["knockdown_ticks"] = SimConst.Fight.WAKEUP_TICKS
		_mirror_sim(state, sim)
		return
	state["hitstun_ticks"] = maxi(1, hitstun)
	state["vx"] = knockback.x
	state["vy"] = knockback.y
	state["vz"] = knockback_z
	if knockdown and not launch:
		state["state"] = "knockdown"
		state["knockdown_ticks"] = SimConst.Fight.WAKEUP_TICKS
	else:
		state["state"] = "launched" if launch else "hitstun"
	state["state_age"] = 0
	state["state_ticks"] = 0
	if launch:
		state["y"] = maxf(float(state.get("y", 0.0)), 0.03)
		state["airborne"] = true
	state["block_ticks"] = 0
	state["blocking"] = false
	state["buffered_press"] = 0
	state["buffer_timer"] = 0
	state["move"] = null
	state["move_id"] = ""
	state["move_tick"] = 0


## FighterSim.applyBlockPush halves the push impulse; the arbiter result already
## carries the halved velocity (Battle.ts passes facing * 1.2, * 0.5 in apply).
func _apply_block_push(state: Dictionary, push: Vector2, blockstun: int) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("apply_block_push"):
		sim.call("apply_block_push", {"x": push.x * 2.0, "z": 0.0}, blockstun)
		_mirror_sim(state, sim)
		return
	state["blockstun_ticks"] = maxi(int(state.get("blockstun_ticks", 0)), blockstun)
	state["vx"] = push.x
	state["vz"] = 0.0
	state["guard_regen_delay"] = 60


func _break_guard(state: Dictionary) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("break_guard"):
		sim.call("break_guard")
		_mirror_sim(state, sim)
		return
	_resolve_interrupted_transform(state)
	state["guard"] = 30.0
	state["hitstun_ticks"] = 58
	state["state"] = "hitstun"
	state["state_age"] = 0
	state["state_ticks"] = 0
	state["vx"] = -float(state.get("facing", 1)) * 5.0
	state["vy"] = 2.0
	state["blocking"] = false
	_fighter_event(state, "guardBreak")


func _trigger_counter(state: Dictionary) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("trigger_counter"):
		sim.call("trigger_counter")
		_mirror_sim(state, sim)
		return
	state["counter_used"] = true
	state["invuln_ticks"] = maxi(int(state.get("invuln_ticks", 0)), Arbiter.Tuning.COUNTER_INVULN_TICKS)
	_gain_meter(state, Arbiter.Tuning.COUNTER_REFLECT_METER)


func _parry_success(state: Dictionary) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("parry_success"):
		sim.call("parry_success")
		_mirror_sim(state, sim)
		return
	state["parry_cooldown"] = SimConst.Fight.PARRY_COOLDOWN_TICKS
	state["invuln_ticks"] = maxi(int(state.get("invuln_ticks", 0)), Arbiter.Tuning.PARRY_INVULN_TICKS)
	_gain_meter(state, Arbiter.Tuning.METER_ON_PARRY)
	state["guard"] = minf(Arbiter.Tuning.GUARD_METER_MAX, float(state.get("guard", 0.0)) + Arbiter.Tuning.PARRY_GUARD_GAIN)


func _parry_stunned(state: Dictionary, ticks: int) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("parry_stunned"):
		sim.call("parry_stunned", ticks)
		_mirror_sim(state, sim)
		return
	_resolve_interrupted_transform(state)
	state["hitstun_ticks"] = maxi(ticks, 1)
	state["state"] = "hitstun"
	state["state_age"] = 0
	state["state_ticks"] = 0
	state["move"] = null
	state["move_id"] = ""
	state["move_tick"] = 0
	state["vx"] = -float(state.get("facing", 1)) * 2.5
	state["vy"] = 1.5
	state["buffered_press"] = 0
	state["blocking"] = false


## Drops a queued form and refunds the 50-meter cost when stun overwrites the
## wind-up (FighterSim.resolveInterruptedTransform). W4's break_guard and
## parry_stunned already do this internally, so the sim path never needs it.
func _resolve_interrupted_transform(state: Dictionary) -> void:
	if str(state.get("state", "")) != "transform":
		return
	if _sim_of(state) != null:
		return
	state["meter"] = clampf(float(state.get("meter", 0.0)) + SimConst.Fight.TRANSFORM_METER_COST, 0.0, Arbiter.Tuning.METER_MAX)
	state["energy"] = state["meter"]
	state["form_index"] = 0
	state["state"] = "idle"
	state["state_age"] = 0


func _add_combo(state: Dictionary, damage: float) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("add_combo"):
		sim.call("add_combo", damage)
		_mirror_sim(state, sim)
		return
	state["combo_hits"] = int(state.get("combo_hits", 0)) + 1
	state["combo_damage"] = float(state.get("combo_damage", 0.0)) + damage
	state["combo_timer"] = 90
	if int(state["combo_hits"]) > int(state.get("max_combo_this_round", 0)):
		state["max_combo_this_round"] = int(state["combo_hits"])


func _gain_meter(state: Dictionary, amount: float) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("gain_meter"):
		sim.call("gain_meter", amount)
		_mirror_sim(state, sim)
		return
	var gain := amount * Arbiter.meter_gain_multiplier(state)
	state["meter"] = clampf(float(state.get("meter", 0.0)) + gain, 0.0, Arbiter.Tuning.METER_MAX)
	state["energy"] = state["meter"]


## FighterSim.gain_meter seam signature used by AbilitySystem: (index, amount).
func gain_meter(index: int, amount: float) -> void:
	if index < 0 or index >= fighters.size():
		return
	_gain_meter(fighters[index], amount)


func _fighter_event(state: Dictionary, type: String, move_id: String = "") -> void:
	var queue: Array = state.get("events", [])
	queue.append({
		"type": type,
		"x": float(state.get("x", 0.0)),
		"y": float(state.get("y", 0.0)),
		"z": float(state.get("z", 0.0)),
		"facing": int(state.get("facing", 1)),
		"move_id": move_id,
	})
	state["events"] = queue


# ---------------------------------------------------------------------------
# Round / match flow (Battle.ts)
# ---------------------------------------------------------------------------

func check_round_end() -> void:
	if phase != PHASE_FIGHT or cinematic_active:
		return
	var a := fighters[0]
	var b := fighters[1]
	var a_health := float(a.get("health", 0.0))
	var b_health := float(b.get("health", 0.0))
	if a_health <= 0.0 and b_health <= 0.0:
		end_round(-1, "double-ko")
	elif a_health <= 0.0:
		end_round(1, "ko")
	elif b_health <= 0.0:
		end_round(0, "ko")
	elif round_timer_ticks <= 0:
		var a_ratio := Arbiter.health_ratio(a)
		var b_ratio := Arbiter.health_ratio(b)
		if a_ratio == b_ratio:
			end_round(-1, "timeout")
		else:
			end_round(0 if a_ratio > b_ratio else 1, "timeout")


func end_round(round_winner: int, reason: String) -> void:
	if phase != PHASE_FIGHT:
		return
	phase = PHASE_ROUND_END
	phase_ticks = 0
	winner = round_winner
	if round_winner >= 0:
		fighters[round_winner]["rounds_won"] = int(fighters[round_winner].get("rounds_won", 0)) + 1
		if reason == "ko":
			_enter_win(fighters[round_winner])
	projectiles = []
	zones = []
	# A KO can land mid-wind-up; settle the queued form so death pose and HUD agree.
	for state: Dictionary in fighters:
		if str(state.get("state", "")) == "ko":
			_enter_ko(state)
	_emit(EV_ROUND_END, {"winner": _winner_value(round_winner), "reason": reason, "round": round_number})
	_emit(EV_SLOWMO, {"scale": 0.2, "ticks": 50})
	_emit(EV_SHAKE, {"strength": 1.25 if reason == "ko" else 0.5, "ticks": 30})
	_emit(EV_LETTERBOX, {"amount": 0.65, "ticks": 80})
	if reason == "ko":
		var sub := "DOUBLE DOWN" if round_winner < 0 else "%s STANDS" % _fighter_name(fighters[round_winner])
		_emit(EV_ANNOUNCE, {"text": "K.O.", "sub": sub, "tone": "danger", "ticks": 120})
		emit_sfx("ko_call", 1.2)
	elif reason == "double-ko":
		_emit(EV_ANNOUNCE, {"text": "DOUBLE K.O.", "sub": "NEITHER FIST YIELDS", "tone": "danger", "ticks": 120})
	else:
		var timeout_sub := "DRAW" if round_winner < 0 else "%s LEADS" % _fighter_name(fighters[round_winner])
		_emit(EV_ANNOUNCE, {"text": "TIME", "sub": timeout_sub, "tone": "neutral", "ticks": 120})
	if round_winner >= 0:
		_enter_win(fighters[round_winner])
		var loser := 1 - round_winner
		if str(fighters[loser].get("state", "")) != "ko":
			fighters[loser]["state"] = "idle"


func next_round_or_match() -> void:
	var a := fighters[0]
	var b := fighters[1]
	var a_rounds := int(a.get("rounds_won", 0))
	var b_rounds := int(b.get("rounds_won", 0))
	var decided := a_rounds >= SimConst.Fight.ROUNDS_TO_WIN or b_rounds >= SimConst.Fight.ROUNDS_TO_WIN
	var exhausted := round_number >= SimConst.Fight.MAX_ROUNDS
	if decided or exhausted:
		phase = PHASE_MATCH_END
		match_winner = 0 if a_rounds > b_rounds else (1 if b_rounds > a_rounds else -1)
		if match_winner >= 0:
			_enter_win(fighters[match_winner])
		_emit(EV_MATCH_END, {"winner": _winner_value(match_winner)})
		_emit(EV_LETTERBOX, {"amount": 0.4, "ticks": 60})
		var text := "DRAW" if match_winner < 0 else "%s WINS" % _fighter_name(fighters[match_winner])
		var sub := "THE SKY HOLDS ITS BREATH" if match_winner < 0 else "LIMIT BREAK COMPLETE"
		_emit(EV_ANNOUNCE, {"text": text, "sub": sub, "tone": "hero", "ticks": 180})
		return
	round_number += 1
	phase = PHASE_INTRO
	phase_ticks = 0
	round_timer_ticks = SimConst.Fight.ROUND_SECONDS * SimConst.FIXED_HZ
	hitstop_ticks = 0
	projectiles = []
	zones = []
	cinematic_active = false
	reset_fighter(0, -SimConst.Arena.START_GAP, 1, true)
	reset_fighter(1, SimConst.Arena.START_GAP, -1, true)
	_apply_loadout(0)
	_apply_loadout(1)
	_emit(EV_ANNOUNCE, {"text": "ROUND %d" % round_number, "sub": "FIGHT BACK", "tone": "neutral", "ticks": 75})
	_emit(EV_ROUND_START, {"round": round_number})
	if ability_resolver.is_valid():
		ability_resolver.call(&"round_reset", self)


## 2.5D pushbox: resolve overlap on the screen axis only. Resolving z made close
## exchanges ratchet into separate lanes and melee whiffed (Battle.ts note).
func separate_fighters() -> void:
	if fighters.size() < 2:
		return
	var a := fighters[0]
	var b := fighters[1]
	if str(a.get("state", "")) == "ko" or str(b.get("state", "")) == "ko":
		return
	if absf(float(a.get("y", 0.0)) - float(b.get("y", 0.0))) > AIR_GAP:
		return
	var dx := float(b.get("x", 0.0)) - float(a.get("x", 0.0))
	var gap := absf(dx)
	if gap >= PUSH_MIN_GAP:
		return
	var dir := 1.0 if int(a.get("facing", 1)) >= 0 else -1.0
	if gap >= 0.0001:
		dir = signf(dx)
	var overlap := PUSH_MIN_GAP - gap
	a["x"] = clampf(float(a["x"]) - dir * overlap * 0.5, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	b["x"] = clampf(float(b["x"]) + dir * overlap * 0.5, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)


# ---------------------------------------------------------------------------
# Ultimate / cinematic seam (W16 wires the director)
# ---------------------------------------------------------------------------

func can_ultimate(state: Dictionary) -> bool:
	if float(state.get("meter", 0.0)) < float(SimConst.Fight.ULTIMATE_COST):
		return false
	if int(state.get("ultimate_cooldown", 0)) > 0:
		return false
	var current := str(state.get("state", ""))
	return current != "ko" and current != "cinematic"


func start_ultimate(index: int) -> void:
	var state := fighters[index]
	if not can_ultimate(state):
		return
	start_cinematic(index, {})


## Seam signature `start_cinematic(index, move)` (AbilitySystem ultimate kind).
## Uses W16's CinematicUltimate director when it can be loaded; otherwise runs
## the minimal deterministic fallback state change.
func start_cinematic(index: int, move: Dictionary = {}) -> void:
	var _unused_move := move
	if cinematic_active or index < 0 or index > 1:
		return
	var state := fighters[index]
	if str(state.get("state", "")) == "ko":
		return
	_consume_press(state, SimConst.BTN.ULTIMATE)
	cinematic_active = true
	projectiles = []
	zones = []
	var director_script: Script = load("res://scripts/abilities/cinematic_ultimate.gd") as Script
	if director_script != null:
		var definition: Variant = state.get("definition", {})
		var director: Variant = director_script.new(index, definition if definition is Dictionary else {})
		if director != null and director.has_method("begin"):
			cinematic_director = director
			director.call("begin", ability_context())
			return
	cinematic_director = null
	var sim := _sim_of(state)
	if sim != null and sim.has_method("begin_cinematic"):
		sim.call("begin_cinematic")
		_mirror_sim(state, sim)
	else:
		state["meter"] = maxf(0.0, float(state.get("meter", 0.0)) - float(SimConst.Fight.ULTIMATE_COST))
		state["energy"] = state["meter"]
		state["ultimate_cooldown"] = SimConst.Fight.ULTIMATE_COOLDOWN
		state["state"] = "cinematic"
		state["state_age"] = 0
		state["state_ticks"] = 0
		state["move"] = null
		state["move_id"] = ""
		state["vx"] = 0.0
		state["vy"] = 0.0
		state["buffered_press"] = 0
	_emit(EV_ULTIMATE_START, {
		"side": _side(index),
		"fighterId": _fighter_id(state),
		"name": _fighter_name(state),
	})
	if ability_resolver.is_valid():
		ability_resolver.call(&"ultimate_start", self, index)


func _consume_press(state: Dictionary, mask: int) -> void:
	var sim := _sim_of(state)
	if sim != null and sim.has_method("consume"):
		sim.call("consume", mask)
		return
	state["buffered_press"] = int(state.get("buffered_press", 0)) & ~mask


## Port of Battle.ts finishCinematic — the director calls this when the
## timeline ends; the loser is launched (or KO'd).
func finish_cinematic(attacker_index: int, defender_index: int) -> void:
	if attacker_index < 0 or attacker_index > 1 or defender_index < 0 or defender_index > 1:
		return
	var attacker := fighters[attacker_index]
	var defender := fighters[defender_index]
	cinematic_active = false
	cinematic_director = null
	var attacker_sim := _sim_of(attacker)
	if attacker_sim != null and attacker_sim.has_method("end_cinematic"):
		attacker_sim.call("end_cinematic")
	attacker["state"] = "idle"
	attacker["state_age"] = 0
	attacker["state_ticks"] = 0
	attacker["y"] = 0.0
	attacker["invuln_ticks"] = maxi(int(attacker.get("invuln_ticks", 0)), 18)
	var defender_health := float(defender.get("health", 0.0))
	defender["state"] = "ko" if defender_health <= 0.0 else "launched"
	defender["hitstun_ticks"] = 70
	defender["vy"] = maxf(float(defender.get("vy", 0.0)), 5.5)
	defender["vx"] = float(attacker.get("facing", 1)) * 6.0
	defender["state_age"] = 0
	defender["state_ticks"] = 0
	_emit(EV_LETTERBOX, {"amount": 0.0, "ticks": 40})
	if defender_health <= 0.0:
		_enter_ko(defender)
		end_round(attacker_index, "ko")
	else:
		phase = PHASE_FIGHT
		phase_ticks = 0
		round_timer_ticks = maxi(round_timer_ticks, 30)


# ---------------------------------------------------------------------------
# External hits / abilities seam
# ---------------------------------------------------------------------------

## W16 AbilitySystem seam: resolve one attack-state fighter's ability, then
## advance projectiles/zones one tick through the same context.
func _update_abilities() -> void:
	var ctx := ability_context()
	if ability_system != null and ability_system.has_method("tick"):
		for i in 2:
			var state := fighters[i]
			if str(state.get("state", "")) != "attack":
				continue
			var move := _move_of(state)
			if move == null or not (move is Dictionary):
				continue
			var ability_move := _ability_move(move)
			if ability_move == null:
				continue
			if ability_system.has_method("resolve"):
				ability_system.call("resolve", state, ability_move, ctx, rng)
		ability_system.call("tick", ctx)
		_sync_ability_arrays(ctx)
		return
	if ability_resolver.is_valid():
		for i in 2:
			ability_resolver.call(&"update", self, i)
		# The resolver mutates battle.projectiles/zones directly (MatchController
		# mirrors its AbilitySystem arrays back), so never overwrite them here.
		return
	_sync_ability_arrays(ctx)


## W4 stores the descriptor on `ability_data` (and a kind string on `ability`);
## W16's AbilitySystem.resolve expects `ability` to be the descriptor dictionary.
func _ability_move(move: Variant) -> Variant:
	if not (move is Dictionary):
		return null
	var source: Dictionary = move
	if source.get("ability") is Dictionary:
		return source
	var descriptor: Variant = source.get("ability_data", null)
	if not (descriptor is Dictionary):
		return null
	var adapted := source.duplicate(false)
	adapted["ability"] = descriptor
	return adapted


## Shared battle context for AbilitySystem / CinematicUltimate. Seams use the
## frozen W16 names so a flat Callable wins over the `arbiter` sub-dictionary.
func ability_context() -> Dictionary:
	_ability_ctx["fighters"] = fighters
	_ability_ctx["projectiles"] = projectiles
	_ability_ctx["zones"] = zones
	_ability_ctx["hitstop_ticks"] = hitstop_ticks
	_ability_ctx["phase"] = phase
	_ability_ctx["round"] = round_number
	_ability_ctx["cinematic"] = cinematic_director
	_ability_ctx["cinematic_active"] = cinematic_active
	_ability_ctx["arbiter"] = {
		"apply_external_hit": Callable(self, "apply_external_hit"),
		"teleport_fighter": Callable(self, "teleport_fighter"),
		"shake": Callable(self, "shake"),
		"afterimage": Callable(self, "afterimage"),
		"add_hitstop": Callable(self, "add_hitstop"),
		"gain_meter": Callable(self, "gain_meter"),
		"start_cinematic": Callable(self, "start_cinematic"),
		"finish_cinematic": Callable(self, "finish_cinematic"),
	}
	return _ability_ctx


func _sync_ability_arrays(ctx: Dictionary) -> void:
	var pj: Variant = ctx.get("projectiles", null)
	if pj is Array:
		projectiles = pj
	var zn: Variant = ctx.get("zones", null)
	if zn is Array:
		zones = zn
	var hp: Variant = ctx.get("hitstop_ticks", null)
	if hp != null:
		hitstop_ticks = maxi(hitstop_ticks, int(hp))


## Presentation/HUD snapshot: the Dictionary shape W11's battle_hud.update()
## expects (`round`, `phase`, `round_timer_ticks`, `cinematic`, ...).
func hud_context() -> Dictionary:
	return {
		"round": round_number,
		"rounds_to_win": SimConst.Fight.ROUNDS_TO_WIN,
		"max_rounds": SimConst.Fight.MAX_ROUNDS,
		"phase": phase,
		"paused": false,
		"cinematic": cinematic_active,
		"round_timer_ticks": round_timer_ticks,
		"round_time_seconds": round_time_seconds(),
		"winner": _winner_value(winner),
		"match_winner": _winner_value(match_winner),
		"hitstop_ticks": hitstop_ticks,
		"screen_shake": _shake_counter,
	}


# ---------------------------------------------------------------------------
# Integration compatibility surface (training / UI / replays)
# ---------------------------------------------------------------------------

## Training scene seam: identical to tick().
func simulate_tick(p1_frame: Dictionary, p2_frame: Dictionary, is_cpu: bool = false) -> void:
	tick(p1_frame, p2_frame, is_cpu)


func fighter_state(index: int) -> Dictionary:
	if index < 0 or index >= fighters.size():
		return {}
	return fighters[index]


func restore_health(index: int) -> void:
	if index < 0 or index >= fighters.size():
		return
	fighters[index]["health"] = float(fighters[index].get("max_health", 1000.0))


func restore_meter(index: int) -> void:
	if index < 0 or index >= fighters.size():
		return
	set_meter(index, Arbiter.Tuning.METER_MAX)


## Battle.ts applyExternalHit — projectiles/zones/cinematics funnel their hits
## through the same arbiter pipeline as melee.
func apply_external_hit(attacker_index: int, spec: Variant, x: float, y: float, z: float, radius: float, cinematic: bool = false) -> void:
	if attacker_index < 0 or attacker_index > 1 or fighters.size() < 2:
		return
	var defender := fighters[1 - attacker_index]
	var dstate := str(defender.get("state", ""))
	if dstate == "ko" or dstate == "cinematic":
		return
	if not cinematic and not Arbiter.sphere_touches_fighter(x, y, z, radius, defender):
		return
	var result := Arbiter.resolve_hit(fighters[attacker_index], defender, Arbiter.normalize_external(spec), Vector3(x, y, z))
	result["move_id"] = str(Arbiter._field(spec, ["move_id", "id"], ""))
	result["kind"] = "special"
	_apply_result(attacker_index, result, Vector3(x, y, z))


func projectile_hits(projectile: Variant, target: Dictionary) -> bool:
	return Arbiter.sphere_touches_fighter(
		float(Arbiter._field(projectile, ["x"], 0.0)),
		float(Arbiter._field(projectile, ["y"], 0.0)),
		float(Arbiter._field(projectile, ["z"], 0.0)),
		float(Arbiter._field(projectile, ["radius"], 0.0)),
		target,
	)


func spawn_projectile(projectile: Dictionary) -> void:
	projectiles.append(projectile)
	var kind := str(projectile.get("kind", ""))
	emit_vfx("projectile_spawn" if kind == "solar_lance" else "void_projectile_spawn", float(projectile.get("x", 0.0)), float(projectile.get("y", 0.0)), float(projectile.get("z", 0.0)), {
		"color": str(projectile.get("color", "#ffffff")),
		"scale": 1.0,
		"side": _side(int(projectile.get("owner", 0))),
	})


func spawn_zone(zone: Dictionary) -> void:
	zones.append(zone)


func teleport_fighter(index: int, x: float, facing: int, behind: bool = false) -> void:
	var state := fighters[index]
	var old_x := float(state.get("x", 0.0))
	state["x"] = clampf(x, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	state["prev_x"] = old_x
	state["facing"] = facing
	state["vx"] = 0.0
	var sim := _sim_of(state)
	if sim != null:
		sim.set("prev_x", old_x)
	emit_vfx("behind_teleport" if behind else "teleport_streak", float(state["x"]), 1.1, 0.0, {
		"color": _energy_color(state),
		"scale": 1.0,
		"side": _side(index),
	})


func afterimage(index: int, count: int) -> void:
	var state := fighters[index]
	emit_vfx("afterimage", float(state.get("x", 0.0)), float(state.get("y", 0.0)), float(state.get("z", 0.0)), {
		"color": _energy_color(state),
		"scale": float(count),
		"side": _side(index),
	})


# ---------------------------------------------------------------------------
# Events (payloads mirror src/core/Events.ts + CONTRACTS.md aliases)
# ---------------------------------------------------------------------------

func _emit(name: StringName, payload: Dictionary = {}) -> void:
	if event_bus != null and event_bus.has_method("emit_event"):
		event_bus.emit_event(name, payload)


func _hit_payload(attacker: Dictionary, defender: Dictionary, result: Dictionary, point: Vector3, blocked: bool, parried: bool, critical: bool, combo_hits: int, damage_value: float) -> Dictionary:
	var side := _side(int(attacker.get("index", 0)))
	return {
		# src/core/Events.ts HitEvent
		"attackerId": _fighter_id(attacker),
		"defenderId": _fighter_id(defender),
		"damage": damage_value,
		"rawDamage": float(result.get("raw_damage", 0.0)),
		"point": point,
		"guard": blocked,
		"parry": parried,
		"critical": critical,
		"combo": combo_hits,
		"impact": str(result.get("impact", "fist")),
		"attackerSide": side,
		"facing": int(attacker.get("facing", 1)),
		# CONTRACTS.md mirror keys for HUD/VFX consumers
		"attacker": _fighter_id(attacker),
		"defender": _fighter_id(defender),
		"blocked": blocked,
		"parried": parried,
		"x": point.x,
		"y": point.y,
		"z": point.z,
		"move_id": str(result.get("move_id", "")),
		"side": side,
		"health_damage": float(result.get("damage", 0.0)),
	}


func _drain_fighter_events() -> void:
	for i in 2:
		var state := fighters[i]
		var side := _side(i)
		var queue: Array = state.get("events", [])
		state["events"] = []
		var sim := _sim_of(state)
		if sim != null and sim.has_method("drain_events"):
			var drained: Variant = sim.call("drain_events")
			if drained is Array:
				queue.append_array(drained as Array)
		for event: Dictionary in queue:
			_emit(EV_FIGHTER_EVENT, {
				"side": side,
				"type": str(event.get("type", "")),
				"moveId": str(event.get("move_id", event.get("moveId", ""))),
			})
			_handle_fighter_event(i, event)


func _handle_fighter_event(index: int, event: Dictionary) -> void:
	var state := fighters[index]
	var color := _energy_color(state)
	var side := _side(index)
	var x := float(event.get("x", 0.0))
	var y := float(event.get("y", 0.0))
	var z := float(event.get("z", 0.0))
	var facing := int(event.get("facing", 1))
	var move_id := str(event.get("move_id", ""))
	match str(event.get("type", "")):
		"jump":
			emit_vfx("jump_puff", x, 0.04, z, {"color": color, "scale": 0.8, "side": side})
			emit_sfx("jump", 0.5)
		"doubleJump":
			emit_vfx("jump_ring", x, y + 0.4, z, {"color": color, "scale": 0.9, "side": side})
			afterimage(index, 2)
			emit_sfx("jump_double", 0.6)
		"dash":
			emit_vfx("dash_burst", x, 0.15, z, {"color": color, "scale": 0.8, "side": side, "dirX": facing})
			afterimage(index, 2)
			emit_sfx("dash", 0.6)
		"airDash":
			emit_vfx("air_dash", x, y + 0.8, z, {"color": color, "scale": 0.7, "side": side, "dirX": facing})
			afterimage(index, 2)
			emit_sfx("dash_air", 0.55)
		"land":
			emit_vfx("land_dust", x, 0.03, z, {"color": "#c9bfa8", "scale": 0.7, "side": side})
			emit_sfx("land", 0.4)
		"attackStart":
			emit_sfx("swing_heavy" if move_id.contains("hammer") else "swing", 0.45)
		"chain":
			emit_sfx("swing", 0.45)
		"transformStart":
			_emit(EV_TRANSFORM, {"side": side, "fighterId": _fighter_id(state)})
			_emit(EV_ANNOUNCE, {
				"text": str(Arbiter._field(state.get("definition"), ["transform_name", "transformName"], "%s TRANSFORMED" % _fighter_name(state))),
				"sub": str(Arbiter._field(state.get("definition"), ["transform_tag", "transformTag"], "")),
				"tone": "hero" if _fighter_id(state) == "ryujin" else "void",
				"ticks": 90,
			})
			emit_vfx("transform_burst", x, 1.0, z, {"color": color, "scale": 1.6, "side": side})
			_emit(EV_SHAKE, {"strength": 0.8, "ticks": 25})
			_emit(EV_FLASH, {"color": color, "opacity": 0.55, "ticks": 8})
			_emit(EV_SPEEDLINES, {"strength": 0.7, "ticks": 24})
			emit_sfx("transform", 1.0)
		"transformEnd", "formEnd":
			emit_vfx("transform_ring", x, 1.0, z, {"color": color, "scale": 1.8, "side": side})
		"chargeStart":
			emit_sfx("charge_start", 0.5)
		"chargeTick":
			emit_vfx("charge_wisp", x + (rng.next() - 0.5) * 0.7, 0.15 + rng.next() * 1.5, z, {
				"color": color,
				"scale": 0.4,
				"side": side,
			})
		"blockStart":
			emit_sfx("guard_up", 0.35)
		"guardBreak":
			_emit(EV_ANNOUNCE, {"text": "GUARD BREAK", "sub": "", "tone": "danger", "ticks": 50})
			_emit(EV_SHAKE, {"strength": 0.8, "ticks": 18})
			emit_sfx("guard_break", 1.0)
			emit_vfx("guard_break", x, 1.1, z, {"color": "#ffd86b", "scale": 1.2, "side": side})
		"invalid":
			emit_sfx("denied", 0.25)
		"ko":
			emit_vfx("ko_burst", x, 1.1, z, {"color": color, "scale": 1.6, "side": side})
			_emit(EV_SHAKE, {"strength": 1.2, "ticks": 30})
			_emit(EV_SLOWMO, {"scale": 0.25, "ticks": 40})
		"knockdown":
			emit_vfx("ground_dust", x, 0.04, z, {"color": "#d8cdb6", "scale": 1.0, "side": side})
			emit_sfx("body_fall", 0.8)
		"wakeup":
			emit_vfx("wakeup", x, 0.1, z, {"color": color, "scale": 0.7, "side": side})
		_:
			pass


func emit_vfx(kind: String, x: float, y: float, z: float, opts: Dictionary = {}) -> void:
	var payload := {"kind": kind, "x": x, "y": y, "z": z}
	for key in opts.keys():
		payload[key] = opts[key]
	_emit(EV_VFX, payload)


func emit_sfx(id: String, volume: float = 0.7, pitch: float = 1.0) -> void:
	_emit(EV_SFX, {"id": id, "volume": volume, "pitch": pitch})


func shake(strength: float, ticks: int) -> void:
	_emit(EV_SHAKE, {"strength": strength, "ticks": ticks})
	_shake_counter = maxf(_shake_counter, strength)


func add_hitstop(ticks: int) -> void:
	hitstop_ticks = maxi(hitstop_ticks, roundi(float(ticks)))
	_emit(EV_HITSTOP, {"ticks": ticks})


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _side(index: int) -> String:
	return "left" if index == 0 else "right"


func _winner_value(index: int) -> Variant:
	return null if index < 0 else index


func _fighter_id(state: Dictionary) -> String:
	var explicit_value := str(state.get("id", state.get("fighter_id", "")))
	if explicit_value != "":
		return explicit_value
	return str(Arbiter._field(state.get("definition"), ["id"], ""))


func _fighter_name(state: Dictionary) -> String:
	var explicit_value := str(state.get("name", ""))
	if explicit_value != "":
		return explicit_value
	return str(Arbiter._field(state.get("definition"), ["name"], _fighter_id(state)))


func _energy_color(state: Dictionary) -> String:
	var explicit_value := str(state.get("energy_color", ""))
	if explicit_value != "":
		return explicit_value
	return _definition_energy(state.get("definition"))


# ---------------------------------------------------------------------------
# Debug / test controls (port of Battle.ts test hooks)
# ---------------------------------------------------------------------------

func set_meter(index: int, value: float) -> void:
	if fighters.size() <= index:
		return
	fighters[index]["meter"] = clampf(value, 0.0, Arbiter.Tuning.METER_MAX)
	fighters[index]["energy"] = fighters[index]["meter"]


func force_ultimate(index: int) -> void:
	if cinematic_active or phase != PHASE_FIGHT:
		return
	if fighters.size() <= index:
		return
	fighters[index]["meter"] = Arbiter.Tuning.METER_MAX
	fighters[index]["ultimate_cooldown"] = 0
	start_ultimate(index)


func force_win(index: int) -> void:
	var loser := 1 - index
	fighters[loser]["health"] = 0.0
	_enter_ko(fighters[loser])
	end_round(index, "ko")
