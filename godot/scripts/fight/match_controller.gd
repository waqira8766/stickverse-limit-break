class_name MatchController
extends Node
## Deterministic match loop + full match flow for the fight scene (W45).
##
## Owns: FixedStep (W1 accumulator, ≤4 ticks/frame), Battle (W3) with two
## FighterSim (W4) instances attached through Battle's documented seams,
## per-player InputManager (W15) or AdaptiveAI (W9), the KO/ragdoll
## visibility contract, pause/rematch/quit flow and the match reward.
##
## Determinism: the simulation advances only in integer 60 Hz ticks produced
## by the accumulator; no delta/Time/OS clock ever reaches Battle, the sims,
## the AI or the ability system. Rendering interpolates and never writes sim
## state. Presentation RNG streams are derived from the match seed.
##
## Every consumed module is duck-typed behind load()/has_method checks, so a
## missing or mid-flight subsystem logs one line and degrades — the match
## still runs.

signal match_started(config: Dictionary)
signal match_finished(winner: int, reward: Dictionary)
signal quit_requested

## Fallback cinematic length for ultimates until W16 provides the real
## director (battle.start_ultimate waits for finish_cinematic()).
const FALLBACK_CINEMATIC_TICKS := 150

## Script paths for the duck-typed subsystems (the global class cache can go
## stale between import passes while workers land files).
const SCRIPT_PATHS := {
	"battle": "res://scripts/combat/battle.gd",
	"fighter_sim": "res://scripts/fighters/fighter_sim.gd",
	"input_manager": "res://scripts/input/input_manager.gd",
	"keyboard_source": "res://scripts/input/keyboard_source.gd",
	"gamepad_source": "res://scripts/input/gamepad_source.gd",
	"adaptive_ai": "res://scripts/ai/adaptive_ai.gd",
	"ability_system": "res://scripts/abilities/ability_system.gd",
}

## Candidate ragdoll providers (W18) probed by class name then by path.
const RAGDOLL_PATHS := {
	"Ragdoll": "res://scripts/physics_k/ragdoll.gd",
	"RagdollSystem": "res://scripts/physics_k/ragdoll_system.gd",
	"RagdollFactory": "res://scripts/physics_k/ragdoll_factory.gd",
	"RagdollRig": "res://scripts/physics_k/ragdoll_rig.gd",
	"RagdollSpawner": "res://scripts/physics_k/ragdoll_spawner.gd",
	"PhysicsWorld": "res://scripts/physics_k/physics_world.gd",
	"PhysicsWorldK": "res://scripts/physics_k/physics_world.gd",
}

## FighterSim properties mirrored both ways every tick. Battle owns phases,
## hit resolution and events; the sims own the state machine. After Battle
## applies a hit to its fighter dicts, the next tick's dict→sim sync carries
## the result into the sim (health, stun, knockback, KO...).
const SYNC_KEYS := [
	"x", "y", "z", "vx", "vy", "vz", "facing", "health", "meter", "guard",
	"state_ticks", "state_age", "hitstun_ticks", "blockstun_ticks",
	"invuln_ticks", "combo_hits", "combo_damage", "combo_timer",
	"transformed", "transform_ticks_left", "form_index", "counter_used",
	"parry_cooldown", "block_ticks", "guard_regen_delay", "buffered_press",
	"buffer_timer", "available_forms", "max_combo_this_round", "rounds_won",
	"ultimate_cooldown", "move_tick",
]

var scene: Variant = null
var battle: Variant = null
var sims: Array = [null, null]
var inputs: Array = [null, null]
var ai: Variant = null
var cpu := true
var specs: Array = [{}, {}]
var views: Array = []
var config: Dictionary = {}
var paused := false
var running := false
var quality := 1

var _fixed: FixedStep = FixedStep.new()
var _bus: Node = null
var _unsubs: Array = []
var _abilities: Variant = null
var _ability_rng: Rng = null
var _pending_cinematic: Dictionary = {}
var _last_phase := ""
var _match_end_handled := false
var _match_seed: Variant = "limit-break"
var _pause_layer: CanvasLayer = null
var _pause_title: Label = null
var _pause_result: Label = null
var _resume_button: Button = null
var _rematch_button: Button = null
var _pause_buttons: VBoxContainer = null


func setup(p_scene: Variant) -> void:
	scene = p_scene
	_bus = _find_bus()
	if _bus != null:
		_unsubs.append(_bus.subscribe(&"shake", Callable(self, "_on_shake_event")))
		_unsubs.append(_bus.subscribe(&"hit", Callable(self, "_on_hit_event")))
	_build_pause_ui()


func _exit_tree() -> void:
	for off in _unsubs:
		if off is Callable and (off as Callable).is_valid():
			(off as Callable).call()
	_unsubs.clear()


# --------------------------------------------------------------------------- #
# Public match flow
# --------------------------------------------------------------------------- #

## config keys (all optional):
##   p1_id / p2_id (String) or p1_spec / p2_spec (Dictionary)
##   cpu (bool, default true)     ai_difficulty (String, default "standard")
##   seed (String|int)           quality (tier name, default "high")
##   form_levels ([int, int])    modifiers ([Dictionary, Dictionary])
func start_match(p_config: Dictionary = {}) -> void:
	config = p_config.duplicate(true)
	cpu = bool(config.get("cpu", true))
	_match_seed = config.get("seed", "limit-break")
	quality = _resolve_quality(String(config.get("quality", "high")))
	var spec_a := _spec_for(0)
	var spec_b := _spec_for(1)
	specs = [spec_a, spec_b]

	var sim_script: Variant = load("res://scripts/fighters/fighter_sim.gd")
	var battle_script: Variant = load("res://scripts/combat/battle.gd")
	if not (sim_script is Script) or not (battle_script is Script) \
			or not (sim_script as Script).can_instantiate() or not (battle_script as Script).can_instantiate():
		push_error("[fight] Battle (W3) or FighterSim (W4) missing — cannot run a match.")
		running = false
		return
	sims = [
		(sim_script as Script).new(spec_a, 0, Rng.new(str(_match_seed) + ":f0")),
		(sim_script as Script).new(spec_b, 1, Rng.new(str(_match_seed) + ":f1")),
	]
	_ability_rng = Rng.new(str(_match_seed) + ":ability")

	battle = (battle_script as Script).new(_bus, {"seed": _match_seed})
	var options := {"seed": _match_seed}
	var form_levels: Variant = config.get("form_levels", null)
	if form_levels is Array:
		options["form_levels"] = form_levels
	var modifiers: Variant = config.get("modifiers", null)
	if modifiers is Array:
		options["modifiers"] = modifiers
	battle.call("start_match", spec_a, spec_b, options)

	# Attach the sims to the freshly built battle dicts (same instances for
	# the whole match — round resets go through sim.reset_for_round via
	# Battle.reset_fighter), then seed them from the reset dict baseline.
	var fighters: Array = battle.get("fighters")
	for i in fighters.size():
		var state: Dictionary = fighters[i]
		state["sim"] = sims[i]
		_sync_dict_to_sim(sims[i], state)
		if sims[i].has_method("set_available_forms"):
			sims[i].call("set_available_forms", int(state.get("available_forms", 0)))

	battle.set("fighter_step", Callable(self, "_on_fighter_step"))
	battle.set("ability_resolver", Callable(self, "_on_ability_verb"))
	_abilities = _make_ability_system()
	_pending_cinematic = {}

	_build_inputs()
	_build_ai(spec_b, spec_a)
	_rebuild_views()

	_fixed.reset()
	running = true
	paused = false
	_match_end_handled = false
	_last_phase = String(battle.get("phase"))
	_show_pause_ui(false)
	if _resume_button != null:
		_resume_button.visible = true
	if _pause_title != null:
		_pause_title.text = "PAUSED"
	if _pause_result != null:
		_pause_result.text = ""
	var hud: Variant = _scene_get("hud")
	_duck_call(hud, ["show_hud"], [])
	_duck_call(_camera(), ["set_mode"], [&"fight"])
	match_started.emit(config)


## Fresh sims, fresh battle, fresh AI — a clean state, not a resume.
func rematch() -> void:
	start_match(config)


func set_paused(value: bool) -> void:
	if paused == value:
		return
	paused = value
	_fixed.set_paused(value)
	_duck_audio(value)
	_show_pause_ui(value)
	for manager in inputs:
		# Drop buffered edges so unpausing cannot fire a stale press.
		_duck_call(manager, ["reset"], [])


func toggle_pause() -> void:
	set_paused(not paused)


func is_paused() -> bool:
	return paused


func is_running() -> bool:
	return running


func quit_to_title() -> void:
	quit_requested.emit()
	if not quit_requested.get_connections().is_empty():
		return  # The orchestrator handles scene swapping.
	if ResourceLoader.exists("res://scenes/main.tscn"):
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	else:
		print("[fight] quit requested but no listener and no main.tscn")


# --------------------------------------------------------------------------- #
# The loop
# --------------------------------------------------------------------------- #

func _process(delta: float) -> void:
	if not running or battle == null:
		return
	for manager in inputs:
		_duck_call(manager, ["poll_sources"], [])
	var steps := _fixed.advance(delta)
	for _step in steps:
		_sim_tick()
	_frame_update(_fixed.alpha() if not paused else 1.0)


## Exactly one fixed 60 Hz simulation tick. Never reads wall-clock time.
func _sim_tick() -> void:
	if battle == null:
		return
	var p1 := _sample_input(0)
	var p2 := SimInput.EMPTY
	if cpu:
		p2 = _ai_frame()
	elif inputs[1] != null:
		p2 = _sample_input(1)
	battle.call("tick", p1, p2)
	_post_tick()


func _post_tick() -> void:
	var fighters: Array = battle.get("fighters")
	for i in fighters.size():
		var state: Dictionary = fighters[i]
		if i >= views.size():
			continue
		var view: Dictionary = views[i]
		# KO → attempt a ragdoll exactly once; without one the rig stays
		# visible in its final pose (the KO contract).
		if String(state.get("state", "")) == "ko" and not bool(view.get("ragdoll_attempted", false)):
			view["ragdoll_attempted"] = true
			_try_ragdoll(i, view, state)
		_drive_animator(i, view, state, fighters)
	_tick_camera(fighters)
	_phase_watch()


func _frame_update(alpha: float) -> void:
	if battle == null:
		return
	var fighters: Array = battle.get("fighters")
	var a := clampf(alpha, 0.0, 1.0)
	for i in views.size():
		var view: Dictionary = views[i]
		var node: Variant = view.get("node", null)
		if not (node is Node3D):
			continue
		var state: Dictionary = fighters[i] if i < fighters.size() else {}
		var prev := Vector3(
			float(state.get("prev_x", state.get("x", 0.0))),
			float(state.get("prev_y", state.get("y", 0.0))),
			float(state.get("prev_z", state.get("z", 0.0))))
		var cur := Vector3(
			float(state.get("x", 0.0)),
			float(state.get("y", 0.0)),
			float(state.get("z", 0.0)))
		var pos := prev.lerp(cur, a)
		(node as Node3D).position = pos
		var facing := int(state.get("facing", 1))
		var yaw := (PI * 0.5) if facing >= 0 else (-PI * 0.5)
		(node as Node3D).rotation.y = yaw
		var blob: Variant = view.get("shadow_blob", null)
		if blob is Object:
			_duck_call(blob, ["set_target"], [pos.x, pos.z, yaw])
			_duck_call(blob, ["set_height"], [pos.y])
		var rig_var: Variant = view.get("rig", null)
		if rig_var is Dictionary and not (rig_var as Dictionary).is_empty():
			var rig_dict: Dictionary = rig_var
			var active_form := int(state.get("form_index", -1)) if bool(state.get("transformed", false)) else -1
			if active_form != int(view.get("applied_form_index", -2)):
				var form_value: Variant = null
				var form_dict: Dictionary = {}
				if active_form >= 0 and i < specs.size():
					var forms_arr: Variant = specs[i].get("forms", [])
					if forms_arr is Array and active_form < (forms_arr as Array).size():
						var entry: Variant = (forms_arr as Array)[active_form]
						if entry is Dictionary:
							form_value = entry
							form_dict = entry
				var apply_fn: Variant = rig_dict.get("apply_form", null)
				if apply_fn is Callable and (apply_fn as Callable).is_valid():
					(apply_fn as Callable).call(form_dict)
				_duck_call(view.get("form_layer", null), ["apply_form"], [form_value])
				view["applied_form_index"] = active_form
			var energy_fn: Variant = rig_dict.get("set_energy", null)
			if energy_fn is Callable and (energy_fn as Callable).is_valid():
				(energy_fn as Callable).call(clampf(float(state.get("meter", 0.0)) / 100.0, 0.0, 1.0))
	var hud: Variant = _scene_get("hud")
	if hud is CanvasLayer and hud.has_method("update") and fighters.size() >= 2:
		hud.call("update", fighters[0], fighters[1], _battle_summary())


func _battle_summary() -> Dictionary:
	var seconds: Variant = null
	if battle.has_method("round_time_seconds"):
		seconds = battle.call("round_time_seconds")
	return {
		"round": _b_int("round_number", 1),
		"phase": _b_str("phase", "fight"),
		"round_time_seconds": seconds,
		"round_timer_ticks": _b_int("round_timer_ticks"),
		"rounds_to_win": SimConst.Fight.ROUNDS_TO_WIN,
		"paused": paused,
		"cinematic": _b_bool("cinematic_active"),
	}


# --------------------------------------------------------------------------- #
# Fighter stepping seam: Battle dict state ↔ FighterSim, both directions
# --------------------------------------------------------------------------- #

## Called by Battle for each fighter each tick (its documented
## fighter_step seam). Order: dict→sim (carry Battle's hit results),
## observe the tick frame, advance exactly one sim tick, sim→dict (mirror).
func _on_fighter_step(state: Dictionary, opponent: Dictionary, frame: Dictionary, _bt: Variant) -> void:
	var sim: Variant = state.get("sim", null)
	var other: Variant = opponent.get("sim", null)
	if not (sim is Object) or not (other is Object):
		return
	_sync_dict_to_sim(sim as Object, state)
	if sim.has_method("observe_input"):
		sim.call("observe_input", frame)
	if sim.has_method("simulate"):
		sim.call("simulate", other, {})
	_sync_sim_to_dict(sim as Object, state)


func _sync_dict_to_sim(sim: Object, state: Dictionary) -> void:
	for key in SYNC_KEYS:
		sim.set(key, state.get(key, sim.get(key)))
	sim.set("state_name", String(state.get("state", String(sim.get("state_name")))))
	var move: Variant = state.get("move", null)
	sim.set("move", move if move is Dictionary else {})
	var used: Variant = state.get("used_hits", [])
	var used_dict := {}
	if used is Array:
		for hit_id in used as Array:
			used_dict[hit_id] = true
	elif used is Dictionary:
		used_dict = (used as Dictionary).duplicate()
	sim.set("used_hits", used_dict)
	var modifiers: Variant = state.get("modifiers", null)
	if modifiers is Dictionary and sim.has_method("set_modifiers"):
		sim.call("set_modifiers", modifiers)
	# prev_* stay sim-owned (render interpolation source); events flow
	# sim→dict only, never back.


func _sync_sim_to_dict(sim: Object, state: Dictionary) -> void:
	for key in SYNC_KEYS:
		state[key] = sim.get(key)
	state["state"] = String(sim.get("state_name"))
	state["energy"] = float(sim.get("meter"))
	state["move_id"] = String(sim.get("move_id"))
	var move: Variant = sim.get("move")
	if move is Dictionary and not (move as Dictionary).is_empty():
		var mirrored: Dictionary = (move as Dictionary).duplicate()
		# FighterSim normalization stringifies `ability`; W16's AbilitySystem
		# needs the authored ability Dictionary, so re-attach it from the raw
		# spec by move id.
		var move_id := String(mirrored.get("id", state.get("move_id", "")))
		var raw := _raw_move_of(state, move_id)
		if not raw.is_empty():
			var ability: Variant = raw.get("ability", null)
			if ability is Dictionary:
				mirrored["ability"] = ability
				mirrored["ability_data"] = (ability as Dictionary).duplicate(true)
		state["move"] = mirrored
	else:
		state["move"] = null
	var used_dict: Variant = sim.get("used_hits")
	var used_arr: Array = []
	if used_dict is Dictionary:
		for hit_id in (used_dict as Dictionary).keys():
			used_arr.append(hit_id)
	state["used_hits"] = used_arr
	state["grounded"] = bool(sim.get("grounded"))
	state["airborne"] = bool(sim.get("airborne"))
	state["crouching"] = bool(sim.get("crouching"))
	state["blocking"] = bool(sim.get("blocking"))
	state["knockdown_ticks"] = int(sim.get("knockdown_ticks"))
	state["prev_x"] = float(sim.get("prev_x"))
	state["prev_y"] = float(sim.get("prev_y"))
	state["prev_z"] = float(sim.get("prev_z"))
	state["max_health"] = float(sim.get("max_health"))
	if sim.has_method("drain_events"):
		var drained: Variant = sim.call("drain_events")
		if drained is Array and (drained as Array).size() > 0:
			var queue: Array = state.get("events", [])
			for entry in drained as Array:
				queue.append(entry)
			state["events"] = queue


func _raw_move_of(state: Dictionary, move_id: String) -> Dictionary:
	if move_id == "":
		return {}
	var definition: Variant = state.get("definition", null)
	if not (definition is Dictionary):
		return {}
	var moves: Variant = (definition as Dictionary).get("moves", [])
	if moves is Array:
		for entry in moves as Array:
			if entry is Dictionary and String((entry as Dictionary).get("id", "")) == move_id:
				return entry
	return {}


# --------------------------------------------------------------------------- #
# Ability system seam (Battle's ability_resolver verbs)
# --------------------------------------------------------------------------- #

func _on_ability_verb(verb: Variant, _bt: Variant, index: Variant = 0) -> void:
	if battle == null:
		return
	match String(verb):
		"update":
			if _abilities != null and _abilities.has_method("resolve"):
				var fighters: Array = battle.get("fighters")
				var i := int(index)
				if i >= 0 and i < fighters.size():
					var state: Dictionary = fighters[i]
					var move: Variant = state.get("move", null)
					if move is Dictionary and not (move as Dictionary).is_empty():
						_abilities.call("resolve", state, move, _battle_view(), _ability_rng)
		"update_projectiles":
			if _abilities != null and _abilities.has_method("tick"):
				_abilities.call("tick", _battle_view())
				# Mirror the owned arrays so views/AI/battle read live data.
				battle.set("projectiles", _abilities.get("projectiles"))
				battle.set("zones", _abilities.get("zones"))
		"update_zones":
			pass  # tick() advanced projectiles and zones together.
		"round_reset":
			if _abilities != null:
				if _abilities.has_method("reset"):
					_abilities.call("reset")
				elif _abilities.has_method("clear"):
					_abilities.call("clear")
				else:
					_abilities = _make_ability_system()  # fresh per-round state
			_pending_cinematic = {}
		"ultimate_start":
			var handled: Variant = _duck_call(_abilities,
				["ultimate_start", "begin_cinematic", "start_ultimate"], [battle, int(index)])
			if handled == null:
				_begin_fallback_cinematic(int(index))
		"cinematic_tick":
			_advance_fallback_cinematic()
		_:
			pass


func _make_ability_system() -> Variant:
	# Guarded: a mid-flight W16 script must never hang the match loop.
	var path := String(SCRIPT_PATHS["ability_system"])
	if path.is_empty() or not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
		print("[fight] optional subsystem missing, fallback used: AbilitySystem (W16)")
		return null
	var made: Variant = _safe_new(path, [], "", false)
	if made == null:
		print("[fight] optional subsystem missing, fallback used: AbilitySystem (W16)")
	return made


## Deterministic placeholder cinematic until W16's director lands: hold N
## ticks, then push the authored ultimate damage through Battle's documented
## external-hit seam and finish through Battle.finish_cinematic.
func _begin_fallback_cinematic(attacker: int) -> void:
	_pending_cinematic = {
		"attacker": attacker,
		"ticks_left": FALLBACK_CINEMATIC_TICKS,
	}


func _advance_fallback_cinematic() -> void:
	if _pending_cinematic.is_empty() or battle == null:
		return
	var left := int(_pending_cinematic.get("ticks_left", 0)) - 1
	_pending_cinematic["ticks_left"] = left
	if left > 0:
		return
	var attacker := int(_pending_cinematic.get("attacker", 0))
	var defender := 1 - attacker
	_pending_cinematic = {}
	var fighters: Array = battle.get("fighters")
	var def_state: Dictionary = fighters[defender]
	var atk_state: Dictionary = fighters[attacker]
	var spec: Dictionary = specs[attacker] if attacker < specs.size() else {}
	var ult_id := String(spec.get("ultimate", ""))
	var damage := _ultimate_damage(spec)
	var facing := int(atk_state.get("facing", 1))
	battle.call("apply_external_hit", attacker, {
		"damage": damage,
		"hitstun": 70,
		"blockstun": 0,
		"hitstop": 10,
		"launch": true,
		"knockback": {"x": float(facing) * 7.0, "y": 6.5, "z": 0.0},
		"hit_level": "unblockable",
		"impact": "energy",
		"guard_damage": 45.0,
		"chip": 0.12,
		"kind": "special",
		"move_id": ult_id,
	}, float(def_state.get("x", 0.0)), 1.1, float(def_state.get("z", 0.0)), 2.5, true)
	battle.call("finish_cinematic", attacker, defender)


func _ultimate_damage(spec: Dictionary) -> float:
	var ult_id := String(spec.get("ultimate", ""))
	var moves: Variant = spec.get("moves", [])
	if moves is Array:
		for entry in moves as Array:
			if entry is Dictionary and String((entry as Dictionary).get("id", "")) == ult_id:
				var ability: Variant = (entry as Dictionary).get("ability", null)
				if ability is Dictionary:
					return maxf(50.0, float((ability as Dictionary).get("damage", 200.0)))
	return 200.0


## Battle property readers (Object.get takes exactly one argument, unlike
## Dictionary.get, so defaults are applied here).
func _b_var(key: String) -> Variant:
	if battle == null:
		return null
	return battle.get(key)


func _b_int(key: String, fallback: int = 0) -> int:
	var value: Variant = _b_var(key)
	return int(value) if value != null else fallback


func _b_float(key: String, fallback: float = 0.0) -> float:
	var value: Variant = _b_var(key)
	return float(value) if value != null else fallback


func _b_str(key: String, fallback: String = "") -> String:
	var value: Variant = _b_var(key)
	return String(value) if value != null else fallback


func _b_bool(key: String, fallback: bool = false) -> bool:
	var value: Variant = _b_var(key)
	return bool(value) if value != null else fallback


## Battle state flattened for the AI/ability consumers (they duck-read keys).
func _battle_view() -> Dictionary:
	var view := {
		"tick": _b_int("tick_count"),
		"phase": _b_str("phase", "fight"),
		"round": _b_int("round_number", 1),
		"round_timer_ticks": _b_int("round_timer_ticks"),
		"cinematic": _b_bool("cinematic_active"),
		"cinematic_active": _b_bool("cinematic_active"),
		"fighters": _b_var("fighters"),
		"fighters_ready": true,
		"projectiles": _b_var("projectiles"),
		"zones": _b_var("zones"),
		"definitions": specs,
		"arbiter": {},
	}
	for seam in ["apply_external_hit", "teleport_fighter", "shake", "afterimage",
			"add_hitstop", "gain_meter", "spawn_projectile", "spawn_zone"]:
		if battle.has_method(seam):
			view[seam] = Callable(battle, seam)
			view["arbiter"][seam] = Callable(battle, seam)
	return view


# --------------------------------------------------------------------------- #
# Input / AI
# --------------------------------------------------------------------------- #

func _build_inputs() -> void:
	inputs = [null, null]
	inputs[0] = _make_manager(0, true)
	if not cpu:
		inputs[1] = _make_manager(1, false)


func _make_manager(player: int, p1_touch: bool) -> Variant:
	var manager: Variant = _safe_new(String(SCRIPT_PATHS["input_manager"]), [], "InputManager (W15)")
	if not (manager is Object):
		return null
	var kb: Variant = _safe_new(String(SCRIPT_PATHS["keyboard_source"]), [player], "", false)
	if kb is Object and manager.has_method("add_source"):
		if player == 0:
			(kb as Object).set("on_pause", Callable(self, "toggle_pause"))
		manager.call("add_source", kb)
	_add_source(manager, String(SCRIPT_PATHS["gamepad_source"]), [player])
	if p1_touch:
		var touch: Variant = _scene_get("touch_source")
		if touch is RefCounted and manager.has_method("add_source"):
			manager.call("add_source", touch)
	if manager.has_method("load_remaps"):
		manager.call("load_remaps")
		if manager.has_method("apply_remaps"):
			manager.call("apply_remaps")
	return manager


func _add_source(manager: Variant, path: String, ctor_args: Array) -> void:
	var inst: Variant = _safe_new(path, ctor_args, "", false)
	if inst is Object and manager.has_method("add_source"):
		manager.call("add_source", inst)


func _sample_input(player: int) -> Dictionary:
	var manager: Variant = inputs[player] if player < inputs.size() else null
	if not (manager is Object):
		return SimInput.EMPTY
	var frame: Variant = _duck_call(manager, ["sample_tick"], [])
	if frame is Dictionary:
		return frame
	return SimInput.EMPTY


func _build_ai(self_spec: Dictionary, enemy_spec: Dictionary) -> void:
	ai = null
	if not cpu:
		return
	ai = _safe_new(String(SCRIPT_PATHS["adaptive_ai"]),
		[1, String(config.get("ai_difficulty", "standard")), Rng.new(str(_match_seed) + ":ai"), {}],
		"AdaptiveAI (W9)")
	if ai == null:
		return  # P2 idles (neutral frames) until the AI module lands.
	_duck_call(ai, ["set_definitions"], [self_spec, enemy_spec])
	_duck_call(ai, ["reset"], [])


func _ai_frame() -> Dictionary:
	if not (ai is Object):
		return SimInput.EMPTY
	var fighters: Array = battle.get("fighters")
	if fighters.size() < 2:
		return SimInput.EMPTY
	var raw: Variant = _duck_call(ai, ["tick"], [_battle_view(), fighters[1], fighters[0]])
	if raw is Dictionary:
		var raw_frame: Dictionary = raw
		return SimInput.make(
			int(raw_frame.get("held", 0)),
			int(raw_frame.get("pressed", 0)),
			float(raw_frame.get("dir_x", raw_frame.get("dirX", 0.0))),
			float(raw_frame.get("dir_y", raw_frame.get("dirY", 0.0))))
	return SimInput.EMPTY


# --------------------------------------------------------------------------- #
# Views
# --------------------------------------------------------------------------- #

func _rebuild_views() -> void:
	if scene == null:
		return
	_duck_call(scene, ["clear_fighter_views"], [views])
	views = []
	for i in 2:
		var view: Variant = _duck_call(scene, ["create_fighter_view"], [specs[i], i, quality])
		if view is Dictionary:
			views.append(view)
		else:
			views.append({"index": i, "node": null, "rig_root": null, "animator": null, "clips": {}, "ragdoll": null})


func _drive_animator(i: int, view: Dictionary, state: Dictionary, fighters: Array) -> void:
	var animator: Variant = view.get("animator", null)
	if not (animator is Object):
		return
	var phase := String(battle.get("phase"))
	var state_name := String(state.get("state", "idle"))
	# Hitstop holds the pose (W7 freeze contract); the camera keeps its tick.
	if phase == "fight" and _b_int("hitstop_ticks") > 0:
		_duck_call(animator, ["freeze"], [1])
		return
	if state_name == "ko":
		# Final pose, held (KO contract). Visibility is handled by the
		# ragdoll path; the pose must not drift while the rig stays visible.
		_duck_call(animator, ["freeze"], [2])
		return
	var opponent: Dictionary = fighters[1 - i] if fighters.size() > 1 - i else {}
	var speed := absf(float(state.get("vx", 0.0)))
	var vy := float(state.get("vy", 0.0))
	var context := {
		"vx": float(state.get("vx", 0.0)),
		"vy": vy,
		"speed": speed,
		"facing": float(state.get("facing", 1.0)),
		"energy": float(state.get("meter", 0.0)),
		"transformed": bool(state.get("transformed", false)),
		"opponent_direction": signf(float(opponent.get("x", 0.0)) - float(state.get("x", 0.0))),
		"time_ticks": float(_b_int("tick_count")),
		"time": float(_b_int("tick_count")) / 60.0,
	}
	var clips: Dictionary = view.get("clips", {})
	if state_name != "attack":
		# Leaving the action: hand the overlay back to locomotion.
		var action: Variant = _duck_call(animator, ["current_action"], [])
		if action != null and String(action) != "":
			_duck_call(animator, ["clear_action"], [7])
	match state_name:
		"attack":
			var move_id := String(state.get("move_id", ""))
			var action: Variant = _duck_call(animator, ["current_action"], [])
			if move_id != "" and clips.has(move_id):
				if String(action) != move_id:
					_duck_call(animator, ["play_action"], [clips[move_id], 2, false])
			elif action != null and String(action) != "":
				# Uncompiled move: release the overlay back to locomotion.
				_duck_call(animator, ["clear_action"], [7])
		"launched", "knockdown":
			_set_base_clip(animator, clips, "launched")
		"hitstun":
			_set_base_clip(animator, clips, "hitHeavy" if int(state.get("hitstun_ticks", 0)) > 26 else "hitLight")
		"transform":
			_set_base_clip(animator, clips, "awaken")
		_:
			_duck_call(animator, ["set_locomotion"], [state_name, speed, vy])
	_duck_call(animator, ["update"], [context, 1])


func _set_base_clip(animator: Variant, clips: Dictionary, clip_id: String) -> void:
	if not clips.has(clip_id):
		return
	var current: Variant = _duck_call(animator, ["current_base"], [])
	if String(current) != clip_id:
		_duck_call(animator, ["set_base"], [clip_id, 5])


# --------------------------------------------------------------------------- #
# KO → ragdoll (the corrected TS behavior, CONTRACTS.md)
# --------------------------------------------------------------------------- #

## A ragdoll hides the rig ONLY when it actually spawns; otherwise the rig
## stays visible in its final pose until the round reset restores it.
func _try_ragdoll(i: int, view: Dictionary, state: Dictionary) -> void:
	var rig_root: Variant = view.get("rig_root", null)
	for class_name_str in ["Ragdoll", "RagdollSystem", "RagdollFactory", "RagdollRig",
			"RagdollSpawner", "PhysicsWorld", "PhysicsWorldK"]:
		var inst: Variant = _ragdoll_instance(class_name_str)
		if not (inst is Node):
			continue
		var rag_node: Node = inst
		rag_node.name = "RagdollP%d" % (i + 1)
		var parent: Variant = _duck_call(scene, ["get_fighters_root"], [])
		if parent is Node:
			(parent as Node).add_child(rag_node)
		else:
			add_child(rag_node)
		var spawned: Variant = _duck_call(rag_node, ["spawn_ragdoll", "try_ragdoll", "create_ragdoll", "ragdoll"],
			[state, rig_root, i])
		if spawned is Node3D:
			view["ragdoll"] = spawned
			view["hidden_for_ragdoll"] = true
			if rig_root is Node3D:
				(rig_root as Node3D).visible = false
			print("[fight] ragdoll handed over for P%d (rig hidden per KO contract)" % (i + 1))
			return
		rag_node.queue_free()  # Spawn refused (e.g., unsupported state): retry next class.
	# No ragdoll subsystem or spawn refused: rig stays visible in final pose.
	print("[fight] no ragdoll for P%d KO — rig stays visible in final pose" % (i + 1))


## ClassDB first (populated by the orchestrator's import pass), then the
## RAGDOLL_PATHS registry — behind the spawn watchdog so a mid-flight W18
## script cannot hang a KO.
func _ragdoll_instance(class_name_str: String) -> Variant:
	return _ragdoll_unguarded(class_name_str)


func _ragdoll_unguarded(class_name_str: String) -> Variant:
	if ClassDB.class_exists(class_name_str):
		var candidate: Variant = ClassDB.instantiate(class_name_str)
		if candidate is Node:
			return candidate
	return _safe_new(String(RAGDOLL_PATHS.get(class_name_str, "")), [], "", false)


# --------------------------------------------------------------------------- #
# Round reset / match end (phase transitions drive the flow)
# --------------------------------------------------------------------------- #

func _phase_watch() -> void:
	var phase := String(battle.get("phase"))
	if phase == _last_phase:
		return
	_last_phase = phase
	match phase:
		"intro":
			_restore_rigs()  # Round reset: sims were reset by Battle; re-show rigs.
		"matchEnd":
			_handle_match_end()
		_:
			pass


## KO/round-reset procedure (binding contract, see docs/FIGHT_SCENE.md):
## battle's next_round_or_match already called reset_for_round on the SAME
## sim instances; here we restore rig visibility, free any ragdoll and
## re-bind the animator to the rig.
func _restore_rigs() -> void:
	for entry in views:
		if not (entry is Dictionary):
			continue
		var view: Dictionary = entry
		var rig_root: Variant = view.get("rig_root", null)
		if rig_root is Node3D:
			(rig_root as Node3D).visible = true
		view["hidden_for_ragdoll"] = false
		view["ragdoll_attempted"] = false
		var rag: Variant = view.get("ragdoll", null)
		if rag is Node and is_instance_valid(rag as Node):
			(rag as Node).queue_free()
		view["ragdoll"] = null
		var animator: Variant = view.get("animator", null)
		if animator is Object:
			_duck_call(animator, ["attach"], [view.get("rig", {})])
			_duck_call(animator, ["set_frozen", "clear_freeze"], [false])
			_duck_call(animator, ["bind_clips"], [view.get("clips", {})])
	_duck_call(_camera(), ["set_mode"], [&"fight"])


func _handle_match_end() -> void:
	if _match_end_handled or battle == null:
		return
	_match_end_handled = true
	var fighters: Array = battle.get("fighters")
	var winner := _b_int("match_winner", -1)
	var rounds := [0, 0]
	if fighters.size() >= 2:
		rounds = [int(fighters[0].get("rounds_won", 0)), int(fighters[1].get("rounds_won", 0))]
	var reward := _reward_for(winner, rounds)
	_duck_call(_camera(), ["set_mode"], [&"result"])
	_show_results(winner, reward)
	match_finished.emit(winner, reward)


func _reward_for(winner: int, rounds: Array) -> Dictionary:
	var xp := 60 + 25 * int(rounds[0])
	var currency := 30
	if winner == 0:
		xp += 150
		currency += 75
	elif winner == 1:
		xp += 25
	return {
		"winner": winner,
		"xp": xp,
		"currency": currency,
		"rounds": rounds,
		"cpu": cpu,
		"p1": String(specs[0].get("id", "")),
		"p2": String(specs[1].get("id", "")),
	}


# --------------------------------------------------------------------------- #
# Camera / hud helpers
# --------------------------------------------------------------------------- #

func _camera() -> Variant:
	return _scene_get("camera")


func _tick_camera(fighters: Array) -> void:
	var camera: Variant = _camera()
	if not (camera is Object) or fighters.size() < 2:
		return
	var a: Dictionary = fighters[0]
	var b: Dictionary = fighters[1]
	_duck_call(camera, ["tick_fight"], [
		float(a.get("x", 0.0)), float(a.get("y", 0.0)), float(a.get("vx", 0.0)),
		float(b.get("x", 0.0)), float(b.get("y", 0.0)), float(b.get("vx", 0.0)),
		_b_int("tick_count"),
	])


func _on_shake_event(payload: Dictionary) -> void:
	_duck_call(_camera(), ["add_trauma"],
		[float(payload.get("strength", 0.3)), int(payload.get("ticks", 10))])


func _on_hit_event(payload: Dictionary) -> void:
	var damage := float(payload.get("damage", 0.0))
	_duck_call(_camera(), ["add_impact_zoom"], [clampf(0.06 + damage * 0.0009, 0.06, 0.22)])


# --------------------------------------------------------------------------- #
# Pause / results UI (mouse, touch and keyboard)
# --------------------------------------------------------------------------- #

func _build_pause_ui() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.name = "PauseUi"
	_pause_layer.layer = 30
	add_child(_pause_layer)
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.02, 0.02, 0.06, 0.74)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_layer.add_child(dim)
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(center)
	_pause_buttons = VBoxContainer.new()
	_pause_buttons.name = "Panel"
	_pause_buttons.add_theme_constant_override("separation", 12)
	center.add_child(_pause_buttons)
	_pause_title = Label.new()
	_pause_title.name = "Title"
	_pause_title.text = "PAUSED"
	_pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_buttons.add_child(_pause_title)
	_pause_result = Label.new()
	_pause_result.name = "Result"
	_pause_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_buttons.add_child(_pause_result)
	_resume_button = _menu_button("RESUME", func() -> void: set_paused(false))
	_pause_buttons.add_child(_resume_button)
	_rematch_button = _menu_button("REMATCH", func() -> void: rematch())
	_pause_buttons.add_child(_rematch_button)
	var quit_button := _menu_button("QUIT TO TITLE", func() -> void: quit_to_title())
	_pause_buttons.add_child(quit_button)
	_pause_layer.visible = false


func _menu_button(text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(240.0, 46.0)
	button.pressed.connect(handler)
	return button


func _show_pause_ui(value: bool) -> void:
	if _pause_layer == null:
		return
	if not value and _match_end_handled:
		return  # Results panel stays until rematch/quit.
	_pause_layer.visible = value
	if value and _resume_button != null:
		_resume_button.grab_focus()


func _show_results(winner: int, reward: Dictionary) -> void:
	if _pause_layer == null:
		return
	var text := "DRAW"
	if winner == 0:
		text = "%s WINS" % String(specs[0].get("name", "P1")).to_upper()
	elif winner == 1:
		text = "%s WINS" % String(specs[1].get("name", "P2")).to_upper()
	var rounds: Variant = reward.get("rounds", [0, 0])
	var score := "%d - %d" % [int((rounds as Array)[0]) if (rounds is Array) and (rounds as Array).size() > 0 else 0,
		int((rounds as Array)[1]) if (rounds is Array) and (rounds as Array).size() > 1 else 0]
	if _pause_title != null:
		_pause_title.text = "MATCH END"
	if _pause_result != null:
		_pause_result.text = "%s   %s" % [text, score]
	if _resume_button != null:
		_resume_button.visible = false
	_pause_layer.visible = true
	if _rematch_button != null:
		_rematch_button.grab_focus()


func _duck_audio(ducked: bool) -> void:
	var audio: Variant = _scene_get("audio_engine")
	if not (audio is Object):
		return
	_duck_call(audio, ["set_paused", "set_ducked"], [ducked])
	if audio.has_method("duck"):
		audio.call("duck", 0.35 if ducked else 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if not running:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				if not _match_end_handled:
					toggle_pause()
					get_viewport().set_input_as_handled()
			KEY_R:
				if paused or _match_end_handled:
					rematch()
					get_viewport().set_input_as_handled()
			KEY_Q:
				if paused or _match_end_handled:
					quit_to_title()
					get_viewport().set_input_as_handled()


# --------------------------------------------------------------------------- #
# Small helpers
# --------------------------------------------------------------------------- #

func _spec_for(player: int) -> Dictionary:
	var direct: Variant = config.get("p%d_spec" % (player + 1), null)
	if direct is Dictionary and not (direct as Dictionary).is_empty():
		return direct
	var fighter_id := String(config.get("p%d_id" % (player + 1), ""))
	var spec: Variant = _duck_call(scene, ["load_fighter_spec"], [fighter_id])
	if spec is Dictionary:
		return spec
	return {}


func _resolve_quality(tier_name: String) -> int:
	var resolved: Variant = _duck_call(scene, ["set_quality_tier"], [tier_name])
	if resolved is float or resolved is int:
		return int(resolved)
	var tiers := ["low", "medium", "high", "ultra"]
	var idx := tiers.find(tier_name)
	return idx if idx >= 0 else 2


func _scene_get(property: String) -> Variant:
	if scene == null:
		return null
	return scene.get(property)


func _find_bus() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(^"SvcEvents")


## Guarded construction: load → can_instantiate → new(ctor_args). Returns null
## (and logs once when `missing_tag` is set) for absent/broken scripts, so a
## mid-flight module degrades instead of erroring.
func _safe_new(path: String, ctor_args: Array = [], missing_tag: String = "", log_missing := true) -> Variant:
	if path.is_empty() or not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
		if log_missing and missing_tag != "":
			print("[fight] optional subsystem missing, fallback used: ", missing_tag)
		return null
	var script: Variant = load(path)
	if not (script is Script) or not (script as Script).can_instantiate():
		if log_missing and missing_tag != "":
			print("[fight] optional subsystem missing, fallback used: ", missing_tag)
		return null
	return (script as Script).callv("new", ctor_args)


## Calls the first method in `methods` whose argument count fits `args`.
## Returns null when nothing matched, so gaps degrade to no-ops.
func _duck_call(target: Variant, methods: Array, args: Array) -> Variant:
	if not (target is Object):
		return null
	var object := target as Object
	for method_name in methods:
		if not object.has_method(method_name):
			continue
		var range_info := _method_argc(object, method_name)
		var max_argc: int = range_info.y
		if max_argc < 0:
			max_argc = args.size()
		# Required args = total - defaults; callers may omit defaulted args.
		if args.size() < range_info.x:
			continue
		var call_args := args.duplicate()
		if call_args.size() > max_argc:
			call_args.resize(max_argc)
		return object.callv(method_name, call_args)
	return null


## Returns Vector2i(min_required, max_total); (0, -1) when the method is unknown.
func _method_argc(target: Object, method_name: String) -> Vector2i:
	for info in target.get_method_list():
		if String(info.get("name", "")) == method_name:
			var total := int((info.get("args", []) as Array).size())
			var defaults := int((info.get("default_args", []) as Array).size())
			return Vector2i(total - defaults, total)
	return Vector2i(0, -1)
