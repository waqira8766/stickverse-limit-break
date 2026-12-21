extends SceneTree
## AI-vs-AI regression benchmark — headless port of scripts/ai-benchmark.ts.
## Ownership: godot/tools_ai/ai_benchmark.gd
##
##   godot --headless --path godot -s res://tools_ai/ai_benchmark.gd -- --quick
##   godot --headless --path godot -s res://tools_ai/ai_benchmark.gd -- --full
##
## Runs deterministic AI-vs-AI matches (Battle + FighterSim + AdaptiveAI, all
## duck-typed here so the benchmark parses even while W3/W4/W9 are mid-flight),
## measures engagement quality and enforces the browser-tuned floor:
##   PASS  <=>  KO rate >= 50%  AND  mean hits >= 20 per 120 s match.
## Exits 0 on PASS or SKIPPED (mid-flight work must not block CI), 1 on FAIL.
##
## Determinism: every match uses a fixed seed derived from the pair id and
## difficulty; the only Rng consumers are AdaptiveAI and Battle presentation
## jitter (chargeTick VFX). No wall-clock reads inside the simulation loop.
##
## Wiring note (this file is the W16 stand-in): FighterSim instances ride the
## Battle `fighter_step` seam via the "sim" key with bidirectional state sync,
## and a minimal `ability_resolver` drives the ultimate cinematic timeline.
## Projectile/zone abilities are NOT simulated (AbilitySystem adapter is W16's);
## specials still carry authored melee windows, so they land in range. The
## report records this scope honestly.

# --------------------------------------------------------------------------- #
# Config
# --------------------------------------------------------------------------- #

const DEFAULT_MAX_TICKS := 7200 # 120 in-game seconds at FIXED_HZ = 60.
const GATE_KO_RATE_MIN := 0.50
const GATE_MEAN_HITS_MIN := 20.0 # Per 120 s match (browser floor).
## Benchmark-side stand-in for the W16 cinematic director: an ultimate holds the
## timeline for this many ticks, then lands ULTIMATE_DAMAGE through
## Battle.finish_cinematic (launch, or KO at <= 0 health).
const CINEMATIC_TICKS := 150
const ULTIMATE_DAMAGE := 220.0

## Fallbacks used only if SimConst cannot be resolved (it is a battle.gd
## dependency, so in practice battle resolution implies these).
const FALLBACK_MIN_X := -12.5
const FALLBACK_MAX_X := 12.5

## Several plausible names per concept: W3/W4/W9 may rename mid-flight, and
## ClassDB only exposes registered global script classes.
const CLASS_CANDIDATES := {
	"battle": ["Battle", "CombatBattle", "BattleSim", "MatchBattle"],
	"fighter_sim": ["FighterSim", "Fighter", "FighterState", "FighterController"],
	"adaptive_ai": ["AdaptiveAI", "CpuAI", "AiController", "AdaptiveController"],
	"rng": ["Rng", "SimRng", "DeterministicRng"],
	"sim_const": ["SimConst", "SimConstants"],
}
const PATH_CANDIDATES := {
	"battle": ["res://scripts/combat/battle.gd"],
	"fighter_sim": ["res://scripts/fighters/fighter_sim.gd"],
	"adaptive_ai": ["res://scripts/ai/adaptive_ai.gd"],
	"rng": ["res://scripts/core/rng.gd"],
	"sim_const": ["res://scripts/core/sim_constants.gd"],
}
## Duck-type validation so a stub with the right name does not fake a PASS.
const REQUIRED_METHODS := {
	"battle": ["start_match", "tick", "reset_fighter", "finish_cinematic"],
	"fighter_sim": ["simulate", "observe_input", "reset_for_round"],
	"adaptive_ai": ["tick", "set_definitions", "reset"],
	"rng": [],
	"sim_const": [],
}
const REQUIRED_KINDS := ["battle", "fighter_sim", "adaptive_ai", "rng", "sim_const"]

const DIFFICULTIES_DEFAULT := ["standard", "ace"]

# --------------------------------------------------------------------------- #
# Battle <-> FighterSim sync key lists (CONTRACTS.md keys + battle-written keys)
# --------------------------------------------------------------------------- #

## Copied dict -> sim before simulate: everything Battle's arbiter application
## (_apply_* / _set_hitstun / _enter_ko / pushbox) may have written last tick.
const SIM_IN_KEYS: Array = [
	"x", "y", "z", "vx", "vy", "vz", "facing",
	"state", "state_age", "health", "max_health", "meter",
	"combo_hits", "hitstun_ticks", "blockstun_ticks", "invuln_ticks",
	"knockdown_ticks", "transform_ticks_left", "form_index", "rounds_won",
]
## Copied sim -> dict after simulate: the CONTRACTS set plus the battle-owned
## extras the arbiter, HUD and AI read.
const SIM_OUT_KEYS: Array = [
	"x", "y", "z", "vx", "vy", "vz", "facing",
	"state", "state_age", "state_ticks", "health", "max_health", "meter", "energy",
	"combo_hits", "airborne", "grounded", "crouching", "blocking",
	"transform_ticks_left", "form_index", "hitstun_ticks", "knockdown_ticks",
	"invuln_ticks", "rounds_won",
]

# --------------------------------------------------------------------------- #
# State
# --------------------------------------------------------------------------- #

var _scripts: Dictionary = {} # kind -> GDScript
var _resolved_via: Dictionary = {} # kind -> String (ClassDB name or path)
var _arena_min_x := FALLBACK_MIN_X
var _arena_max_x := FALLBACK_MAX_X
var _start_gap := 4.4
var _cinematic_attacker := -1
var _cinematic_ticks_left := 0
var _recorder: RecorderBus = null
## FighterSim instances for the current match, keyed by fighter index. They are
## deliberately NOT attached under the battle's "sim" key: Battle grew a native
## sim path mid-flight (W3), and the benchmark must measure through the stable
## documented `fighter_step` seam instead of racing that integration.
var _match_sims: Array = []


# --------------------------------------------------------------------------- #
# Entry
# --------------------------------------------------------------------------- #

func _initialize() -> void:
	print("=== stickverse godot AI benchmark ===")
	var args := _parse_args(OS.get_cmdline_user_args())

	if not _resolve_scripts():
		_print_skipped()
		quit(0)
		return
	_load_arena_bounds()

	var roster := _load_roster(args)
	if roster.is_empty():
		_print_skipped()
		quit(0)
		return

	var pairs := _build_pairs(roster, bool(args.get("full", false)))
	var difficulties: Array = args.get("difficulties", DIFFICULTIES_DEFAULT)
	var max_ticks := int(args.get("max_ticks", DEFAULT_MAX_TICKS))
	var limit := int(args.get("limit", 0))

	var matches: Array = []
	for pair: Array in pairs:
		for difficulty in difficulties:
			if limit > 0 and matches.size() >= limit:
				break
			var result := _run_match(pair, str(difficulty), max_ticks)
			matches.append(result)
			print(_match_row(result))
		if limit > 0 and matches.size() >= limit:
			break

	var summary := _aggregate(matches, difficulties)
	var gate := _evaluate_gate(summary)
	var report := _build_report(matches, summary, gate, args, max_ticks)
	_write_report(report, str(args.get("out", "res://data/ai_benchmark_report.json")))

	_print_tables(matches, summary, gate, max_ticks)
	quit(0 if bool(gate["pass"]) else 1)


# --------------------------------------------------------------------------- #
# Availability guards
# --------------------------------------------------------------------------- #

## Primary: ClassDB.class_exists over plausible names. Secondary: canonical
## script paths (the global-class cache can lag mid-flight). A name or path
## that resolves but lacks the expected methods is treated as absent, never
## trusted into a false PASS.
func _resolve_scripts() -> bool:
	for kind: String in REQUIRED_KINDS:
		var script: Variant = null
		var via := ""
		for candidate in CLASS_CANDIDATES[kind]:
			if ClassDB.class_exists(candidate):
				via = "ClassDB:%s" % candidate
				break
		for path in PATH_CANDIDATES[kind]:
			if ResourceLoader.exists(path, "Script"):
				var loaded: Variant = load(path)
				if loaded is GDScript and _has_methods(loaded, REQUIRED_METHODS[kind]):
					script = loaded
					via = via if via != "" else path
					break
		if script == null and kind in REQUIRED_METHODS.keys():
			# Only the three behavioural classes are hard requirements.
			if kind != "rng" and kind != "sim_const":
				print("MISSING %s (tried %s / %s)" % [
					kind, ", ".join(CLASS_CANDIDATES[kind]), ", ".join(PATH_CANDIDATES[kind])])
				return false
		if script != null:
			_scripts[kind] = script
			_resolved_via[kind] = via
	return _scripts.has("battle") and _scripts.has("fighter_sim") \
		and _scripts.has("adaptive_ai") and _scripts.has("rng")


func _has_methods(script: GDScript, required: Array) -> bool:
	var known := {}
	for meta in script.get_script_method_list():
		known[str(meta.get("name", ""))] = true
	for method_name: Variant in required:
		if not known.has(str(method_name)):
			return false
	return true


## Arena bounds for the out-of-bounds probe, read from SimConst when available.
func _load_arena_bounds() -> void:
	if not _scripts.has("sim_const"):
		return
	var arena: Variant = (_scripts["sim_const"] as GDScript).get("Arena")
	if arena != null:
		_arena_min_x = float(arena.get("MIN_X"))
		_arena_max_x = float(arena.get("MAX_X"))
		_start_gap = float(arena.get("START_GAP"))


# --------------------------------------------------------------------------- #
# Roster / pairs
# --------------------------------------------------------------------------- #

func _load_roster(args: Dictionary) -> Array:
	var overrides := str(args.get("roster", ""))
	if overrides != "":
		var roster: Array = []
		for id in overrides.split(",", false):
			var definition := _load_fighter(id.strip_edges())
			if definition.is_empty():
				print("MISSING fighter data: %s" % id)
				return []
			roster.append(definition)
		return roster
	var manifest_path := "res://data/roster_manifest.json"
	if not FileAccess.file_exists(manifest_path):
		print("MISSING %s" % manifest_path)
		return []
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not (manifest is Dictionary):
		print("UNREADABLE %s" % manifest_path)
		return []
	var keys: Array = ["fighters"] if bool(args.get("full", false)) else ["starters"]
	var roster: Array = []
	for key: String in keys:
		for id: Variant in (manifest as Dictionary).get(key, []):
			var definition := _load_fighter(str(id))
			if not definition.is_empty():
				roster.append(definition)
	return roster


func _load_fighter(id: String) -> Dictionary:
	var path := "res://data/fighters/%s.json" % id
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Quick: the 5 starters vs each other (10 pairings). Full: every ordered
## roster pair (i != j), so side asymmetry (P1/P2 spawn, AI seeds) is covered.
func _build_pairs(roster: Array, full: bool) -> Array:
	var pairs: Array = []
	if full:
		for i in roster.size():
			for j in roster.size():
				if i != j:
					pairs.append([roster[i], roster[j]])
	else:
		for i in roster.size():
			for j in range(i + 1, roster.size()):
				pairs.append([roster[i], roster[j]])
	return pairs


# --------------------------------------------------------------------------- #
# Match runner
# --------------------------------------------------------------------------- #

func _run_match(pair: Array, difficulty: String, max_ticks: int) -> Dictionary:
	var def_a: Dictionary = pair[0]
	var def_b: Dictionary = pair[1]
	var pair_id := "%s_vs_%s" % [str(def_a.get("id", "a")), str(def_b.get("id", "b"))]
	var seed_base := "ai-bench-v1:%s:%s" % [pair_id, difficulty]
	var seed_int := int((_scripts["rng"] as GDScript).hash_text(seed_base))

	var kind_of_move := {}
	for definition: Dictionary in [def_a, def_b]:
		for move: Dictionary in definition.get("moves", []):
			kind_of_move[str(move.get("id", ""))] = str(move.get("kind", "normal"))

	var recorder := RecorderBus.new()
	recorder.kind_of_move = kind_of_move
	var battle: Variant = (_scripts["battle"] as GDScript).new(recorder, {"seed": seed_int})
	battle.start_match(def_a, def_b, {})

	# FighterSim instances live on the benchmark side (see _match_sims note);
	# Battle steps them through its fighter_step seam each tick.
	_match_sims = []
	for i in 2:
		var definition: Dictionary = battle.fighters[i]["definition"]
		_match_sims.append((_scripts["fighter_sim"] as GDScript).new(
			definition, i, (_scripts["rng"] as GDScript).new(seed_base + ":sim%d" % i)))

	var ais: Array = [
		(_scripts["adaptive_ai"] as GDScript).new(0, difficulty, seed_base + ":ai0"),
		(_scripts["adaptive_ai"] as GDScript).new(1, difficulty, seed_base + ":ai1"),
	]
	(ais[0] as Object).call("set_definitions", def_a, def_b)
	(ais[1] as Object).call("set_definitions", def_b, def_a)

	_recorder = recorder
	_cinematic_attacker = -1
	_cinematic_ticks_left = 0
	battle.fighter_step = _fighter_step
	battle.ability_resolver = _ability_resolver

	var stuck_ticks := 0
	var illegal: Array = []
	var ticks_run := 0
	var last_round_seen := 1
	var frames: Array = [
		{"held": 0, "pressed": 0, "dirX": 0.0, "dirY": 0.0},
		{"held": 0, "pressed": 0, "dirX": 0.0, "dirY": 0.0},
	]

	for tick in max_ticks:
		# Between-round sim reset: Battle.reset_fighter rewrites the dict but
		# only delegates to sims attached via its own "sim" path (unused here),
		# so mirror its round-2+ reset (keep_meter=true) on the seam side.
		if battle.round_number != last_round_seen:
			last_round_seen = battle.round_number
			if battle.round_number > 1:
				for i in 2:
					var gap := float(_start_gap)
					(_match_sims[i] as Object).call("reset_for_round",
						-gap if i == 0 else gap, 1 if i == 0 else -1, true)

		# Input is sampled once per simulation tick, then Battle advances
		# exactly one 60 Hz tick — never render-frame driven.
		var meta := {
			"tick": battle.tick_count,
			"phase": battle.phase,
			"round": battle.round_number,
			"round_timer_ticks": battle.round_timer_ticks,
			"fighters_ready": true,
			"projectiles": battle.projectiles,
			"zones": battle.zones,
			"cinematic": battle.cinematic_active,
			"definitions": [def_a, def_b],
		}
		for side in 2:
			frames[side] = (ais[side] as Object).call(
				"tick", meta, battle.fighters[side], battle.fighters[1 - side])
		battle.tick(frames[0], frames[1])
		ticks_run = tick + 1

		var breach := _check_illegal(battle.fighters, stuck_ticks)
		if (breach as Array).is_empty():
			stuck_ticks = 0
		elif str(breach[0]) == "stuck":
			stuck_ticks = int(breach[1])
			if stuck_ticks > 300:
				illegal.append("stuck_idle_in_range:%d ticks" % stuck_ticks)
				break
		else:
			illegal.append(str(breach[0]))
			break

		if battle.phase == "matchEnd":
			break

	var stats := recorder.summary(str(def_a.get("id", "")), str(def_b.get("id", "")))
	_recorder = null
	stats["pair"] = pair_id
	stats["difficulty"] = difficulty
	stats["seed"] = seed_int
	stats["ticks_run"] = ticks_run
	stats["match_seconds"] = snappedf(float(ticks_run) / 60.0, 0.01)
	stats["finished"] = battle.phase == "matchEnd"
	stats["match_winner"] = battle.match_winner
	stats["illegal"] = illegal
	stats["aborted"] = not illegal.is_empty()
	return stats


## Per-tick legality probe: NaN positions, out-of-bounds x, negative health,
## both-fighters-idle-in-range streak. Returns [] when clean, ["stuck", n]
## while the streak grows, or ["reason:detail", ""] for a hard breach.
func _check_illegal(fighters: Array, stuck_so_far: int) -> Array:
	var both_idle := true
	var distance := INF
	for i in fighters.size():
		var f: Dictionary = fighters[i]
		var x := float(f.get("x", 0.0))
		var y := float(f.get("y", 0.0))
		var health := float(f.get("health", 0.0))
		if is_nan(x) or is_nan(y) or is_nan(health):
			return ["nan_position:fighter%d" % i, ""]
		if health < 0.0:
			return ["negative_health:fighter%d" % i, ""]
		if x < _arena_min_x - 0.01 or x > _arena_max_x + 0.01:
			return ["out_of_bounds:fighter%d:x=%.3f" % [i, x], ""]
		if str(f.get("state", "")) != "idle":
			both_idle = false
		if i == 1:
			distance = absf(x - float(fighters[0].get("x", 0.0)))
	if both_idle and distance < 1.5:
		return ["stuck", stuck_so_far + 1]
	return []


# --------------------------------------------------------------------------- #
# Battle seams (this file is the orchestrator stand-in for W16)
# --------------------------------------------------------------------------- #

## fighter_step seam: sync dict -> sim, advance FighterSim one tick, sync back.
## Sims are looked up by the fighter dict's "index" (see _match_sims).
func _fighter_step(state: Dictionary, opponent_state: Dictionary, frame: Dictionary, _battle: Variant) -> void:
	var index := int(state.get("index", -1))
	if index < 0 or index >= _match_sims.size():
		return
	var sim: Variant = _match_sims[index]
	if sim == null or not (sim is Object):
		return
	var opp_index := 1 - index
	if opp_index >= _match_sims.size():
		return
	var opp_sim: Variant = _match_sims[opp_index]
	if opp_sim == null:
		return

	# Battle-written keys (hit application, pushbox, round flow) win first.
	var sim_state: Dictionary = sim.get("state")
	for key: String in SIM_IN_KEYS:
		if state.has(key):
			sim_state[key] = state[key]
	sim_state["energy"] = float(state.get("meter", 0.0))
	if state.has("state_ticks"):
		sim.set("state_ticks", int(state["state_ticks"]))
	sim.set("guard", float(state.get("guard", 100.0)))
	sim.set("block_ticks", int(state.get("block_ticks", 0)))
	sim.set("blockstun_ticks", int(state.get("blockstun_ticks", 0)))
	sim.set("parry_cooldown", int(state.get("parry_cooldown", 0)))
	sim.set("guard_regen_delay", int(state.get("guard_regen_delay", 0)))
	sim.set("counter_used", bool(state.get("counter_used", false)))
	sim.set("combo_damage", float(state.get("combo_damage", 0.0)))
	sim.set("combo_timer", int(state.get("combo_timer", 0)))
	sim.set("transformed", bool(state.get("transformed", false)))
	sim.set("ultimate_cooldown", int(state.get("ultimate_cooldown", 0)))
	sim.set("max_combo_this_round", int(state.get("max_combo_this_round", 0)))
	sim.set("buffered_press", int(state.get("buffered_press", 0)))
	sim.set("buffer_timer", int(state.get("buffer_timer", 0)))
	# Same array instance Battle appends hit ids to (per-move semantics).
	sim.set("used_hits", state.get("used_hits", []))
	# Event hand-off: any events Battle queued after last tick's drain move
	# into the sim queue so out-sync re-emits them exactly once.
	var leftover: Array = state.get("events", [])
	if not leftover.is_empty():
		(sim.get("events") as Array).append_array(leftover)
	state["events"] = []

	sim.call("observe_input", frame)
	sim.call("simulate", opp_sim, {})

	# sim -> dict. used_hits stays a shared reference; events are copied out
	# and cleared on the sim side so nothing is emitted twice.
	for key: String in SIM_OUT_KEYS:
		if sim_state.has(key):
			state[key] = sim_state[key]
	var current: Dictionary = sim.call("current_move")
	state["move"] = null if current.is_empty() else current
	state["move_id"] = str(current.get("id", ""))
	state["move_tick"] = int(sim.get("move_tick"))
	state["used_hits"] = sim.get("used_hits")
	var sim_events: Array = sim.get("events")
	state["events"] = sim_events.duplicate()
	sim_events.clear()
	state["guard"] = sim.get("guard")
	state["block_ticks"] = sim.get("block_ticks")
	state["blockstun_ticks"] = sim.get("blockstun_ticks")
	state["parry_cooldown"] = sim.get("parry_cooldown")
	state["guard_regen_delay"] = sim.get("guard_regen_delay")
	state["counter_used"] = sim.get("counter_used")
	state["combo_damage"] = sim.get("combo_damage")
	state["combo_timer"] = sim.get("combo_timer")
	state["max_combo_this_round"] = sim.get("max_combo_this_round")
	state["transformed"] = sim.get("transformed")
	state["ultimate_cooldown"] = sim.get("ultimate_cooldown")
	state["buffered_press"] = sim.get("buffered_press")
	state["buffer_timer"] = sim.get("buffer_timer")
	state["available_forms"] = sim.get("available_forms")
	state["cooldowns"] = sim.get("cooldowns")
	state["dash_cooldown"] = sim.get("dash_cooldown_ticks")
	state["dash_cooldown_ticks"] = sim.get("dash_cooldown_ticks")
	state["air_jump_used"] = sim.get("air_jump_used")
	state["air_dash_used"] = sim.get("air_dash_used")
	state["fully_actionable"] = sim.get("fully_actionable")
	state["invulnerable"] = sim.get("invulnerable")


## ability_resolver seam: the verbs Battle calls. Only the cinematic timeline
## is implemented (benchmark stand-in for the W16 director); projectile/zone
## verbs are accepted and no-oped, which the report scope notes.
func _ability_resolver(verb: StringName, battle: Variant, index: int = -1) -> void:
	match String(verb):
		"ultimate_start":
			_cinematic_attacker = index
			_cinematic_ticks_left = CINEMATIC_TICKS
		"cinematic_tick":
			if _cinematic_ticks_left > 0:
				_cinematic_ticks_left -= 1
				if _cinematic_ticks_left == 0 and _cinematic_attacker >= 0 \
						and bool(battle.cinematic_active):
					var defender := 1 - _cinematic_attacker
					var victim: Dictionary = battle.fighters[defender]
					victim["health"] = maxf(0.0, float(victim.get("health", 0.0)) - ULTIMATE_DAMAGE)
					battle.finish_cinematic(_cinematic_attacker, defender)
					_cinematic_attacker = -1
		_:
			pass


# --------------------------------------------------------------------------- #
# Aggregation / gate
# --------------------------------------------------------------------------- #

func _aggregate(matches: Array, difficulties: Array) -> Dictionary:
	var per_difficulty: Dictionary = {}
	for difficulty: Variant in difficulties:
		per_difficulty[str(difficulty)] = []
	for result: Dictionary in matches:
		per_difficulty[str(result["difficulty"])].append(result)

	var summaries: Array = []
	for difficulty: String in per_difficulty.keys():
		summaries.append(_summarize(per_difficulty[difficulty], difficulty))
	var overall := _summarize(matches, "all")
	overall["per_difficulty"] = summaries
	return overall


func _summarize(matches: Array, label: String) -> Dictionary:
	var n := matches.size()
	var total_hits := 0
	var ko_matches := 0
	var total_rounds := 0
	var total_seconds := 0.0
	var attacks := 0
	var whiffs := 0
	var blocks := 0
	var parries := 0
	var specials := 0
	var ultimates := 0
	var transforms := 0
	var illegal_count := 0
	for result: Dictionary in matches:
		total_hits += int(result["hits_total"])
		if int(result["ko_rounds"]) > 0:
			ko_matches += 1
		total_rounds += int(result["rounds_completed"])
		total_seconds += float(result["match_seconds"])
		attacks += int(result["attacks_started"])
		whiffs += int(result["whiffs"])
		blocks += int(result["blocks"])
		parries += int(result["parries"])
		specials += int(result["specials_used"])
		ultimates += int(result["ultimates_used"])
		transforms += int(result["transforms_used"])
		if not (result["illegal"] as Array).is_empty():
			illegal_count += 1
	return {
		"label": label,
		"matches": n,
		"mean_hits_per_match": _round2(float(total_hits) / maxf(1.0, float(n))),
		"mean_hits_per_min": _round2(float(total_hits) / maxf(0.0167, total_seconds) * 60.0),
		"ko_rate": _round2(float(ko_matches) / maxf(1.0, float(n))),
		"ko_matches": ko_matches,
		"mean_rounds_per_match": _round2(float(total_rounds) / maxf(1.0, float(n))),
		"mean_match_seconds": _round2(total_seconds / maxf(1.0, float(n))),
		"whiff_rate": _round2(float(whiffs) / maxf(1.0, float(attacks))),
		"blocks": blocks,
		"parries": parries,
		"specials_used": specials,
		"ultimates_used": ultimates,
		"transforms_used": transforms,
		"illegal_matches": illegal_count,
	}


func _evaluate_gate(overall: Dictionary) -> Dictionary:
	var ko_rate := float(overall.get("ko_rate", 0.0))
	var mean_hits := float(overall.get("mean_hits_per_match", 0.0))
	var ok := ko_rate >= GATE_KO_RATE_MIN and mean_hits >= GATE_MEAN_HITS_MIN
	return {
		"pass": ok,
		"ko_rate": ko_rate,
		"mean_hits_per_match": mean_hits,
		"thresholds": {
			"ko_rate_min": GATE_KO_RATE_MIN,
			"mean_hits_min_per_120s_match": GATE_MEAN_HITS_MIN,
			"note": "Browser-tuned floor: AI-vs-AI landed 36-64 hits with KOs after tuning (was 2-17 hits, zero KOs).",
		},
	}


# --------------------------------------------------------------------------- #
# Reporting
# --------------------------------------------------------------------------- #

func _build_report(matches: Array, summary: Dictionary, gate: Dictionary, args: Dictionary, max_ticks: int) -> Dictionary:
	return {
		"schema": "ai_benchmark_report/v1",
		"generated_utc": Time.get_unix_time_from_system(),
		"godot_version": str(Engine.get_version_info().get("string", "unknown")),
		"fixed_hz": 60,
		"max_ticks_per_match": max_ticks,
		"scope_notes": [
			"Ultimate cinematics resolved by a benchmark timeline (150 ticks, then ULTIMATE_DAMAGE=220 via Battle.finish_cinematic) until the W16 director lands.",
			"Projectile/zone ability verbs are no-ops: specials engage through their authored melee windows only.",
		],
		"args": args,
		"resolved_via": _resolved_via,
		"gate": gate,
		"summary": summary,
		"matches": matches,
	}


func _write_report(report: Dictionary, path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		path = "user://ai_benchmark_report.json"
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("AI benchmark: cannot write report to %s" % path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	print("\nreport written: %s" % path)


func _print_tables(matches: Array, summary: Dictionary, gate: Dictionary, max_ticks: int) -> void:
	print("\n%-30s %-8s %5s %3s %3s %6s %7s %4s %4s %4s %4s %4s  %s" % [
		"pair", "diff", "hits", "ko", "rnd", "secs", "whiff%", "blk", "par", "spc", "ult", "trn", "result"])
	for result: Dictionary in matches:
		var verdict := "capped"
		if not (result["illegal"] as Array).is_empty():
			verdict = "illegal"
		elif bool(result["finished"]):
			verdict = "p%d win" % int(result["match_winner"])
		print("%-30s %-8s %5d %3d %3d %6.1f %7.1f %4d %4d %4d %4d %4d  %s" % [
			str(result["pair"]), str(result["difficulty"]), int(result["hits_total"]),
			int(result["ko_rounds"]), int(result["rounds_completed"]),
			float(result["match_seconds"]), float(result["whiff_rate"]) * 100.0,
			int(result["blocks"]), int(result["parries"]), int(result["specials_used"]),
			int(result["ultimates_used"]), int(result["transforms_used"]), verdict])
		for note: Variant in result["illegal"]:
			print("    ! %s" % str(note))

	print("\nper-difficulty summary:")
	for diff: Dictionary in summary.get("per_difficulty", []):
		print("  %-8s n=%-3d hits/match=%6.1f hits/min=%5.1f ko=%4.0f%% whiff=%4.0f%% blk=%-4d par=%-3d spc=%-4d ult=%-3d trn=%-3d illegal=%d" % [
			str(diff["label"]), int(diff["matches"]), float(diff["mean_hits_per_match"]),
			float(diff["mean_hits_per_min"]), float(diff["ko_rate"]) * 100.0,
			float(diff["whiff_rate"]) * 100.0, int(diff["blocks"]), int(diff["parries"]),
			int(diff["specials_used"]), int(diff["ultimates_used"]), int(diff["transforms_used"]),
			int(diff["illegal_matches"])])

	print("\noverall: hits/match=%.1f hits/min=%.1f ko_rate=%.0f%% whiff=%.0f%%" % [
		float(summary["mean_hits_per_match"]), float(summary["mean_hits_per_min"]),
		float(summary["ko_rate"]) * 100.0, float(summary["whiff_rate"]) * 100.0])
	print("GATE (per 120 s match, cap %d ticks): KO rate >= %.0f%% AND mean hits >= %.0f" % [
		max_ticks, GATE_KO_RATE_MIN * 100.0, GATE_MEAN_HITS_MIN])
	print("GATE RESULT: %s (ko_rate=%.2f, mean_hits=%.1f)" % [
		"PASS" if bool(gate["pass"]) else "FAIL",
		float(gate["ko_rate"]), float(gate["mean_hits_per_match"])])


func _print_skipped() -> void:
	var skip := {
		"schema": "ai_benchmark_report/v1",
		"status": "SKIPPED",
		"reason": "Battle / FighterSim / AdaptiveAI not resolvable via ClassDB candidates or canonical script paths (W3/W4/W9 mid-flight). CI not blocked.",
		"class_candidates": CLASS_CANDIDATES,
		"path_candidates": PATH_CANDIDATES,
		"gate": {"pass": false, "skipped": true},
	}
	print("SKIPPED: %s" % str(skip["reason"]))
	var file := FileAccess.open("res://data/ai_benchmark_report.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(skip, "  "))
		file.close()
		print("SKIPPED report written: res://data/ai_benchmark_report.json")


func _match_row(result: Dictionary) -> String:
	return "  %-30s %-8s hits=%-4d ko=%d rounds=%d" % [
		str(result["pair"]), str(result["difficulty"]),
		int(result["hits_total"]), int(result["ko_rounds"]),
		int(result["rounds_completed"])]


# --------------------------------------------------------------------------- #
# Args / small helpers
# --------------------------------------------------------------------------- #

func _parse_args(user_args: Array) -> Dictionary:
	var out := {
		"full": false,
		"difficulties": DIFFICULTIES_DEFAULT.duplicate(),
		"max_ticks": DEFAULT_MAX_TICKS,
	}
	for raw: Variant in user_args:
		var arg := str(raw)
		if arg == "--full":
			out["full"] = true
		elif arg == "--quick":
			out["full"] = false
		elif arg.begins_with("--difficulties="):
			var names: Array = []
			for name_value in arg.get_slice("=", 1).split(",", false):
				names.append(name_value.strip_edges())
			if not names.is_empty():
				out["difficulties"] = names
		elif arg.begins_with("--max-ticks="):
			out["max_ticks"] = maxi(1, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--limit="):
			out["limit"] = maxi(1, int(arg.get_slice("=", 1)))
		elif arg.begins_with("--roster="):
			out["roster"] = arg.get_slice("=", 1)
		elif arg.begins_with("--out="):
			out["out"] = arg.get_slice("=", 1)
	return out


func _round2(value: float) -> float:
	return snappedf(value, 0.01)


# --------------------------------------------------------------------------- #
# Event recorder (Battle event_bus seam — emit_event only)
# --------------------------------------------------------------------------- #

class RecorderBus:
	extends RefCounted
	## Counts exactly the benchmark metrics off the bus; nothing else retained.
	## `kind_of_move` maps move_id -> kind so attack starts split into
	## normals (attacks_started) and specials (specials_used).

	var kind_of_move: Dictionary = {}
	var hits := {} # attacker fighter id -> clean hits landed
	var blocks := {} # attacker fighter id -> attacks the defender blocked
	var parries := {} # attacker fighter id -> attacks the defender parried
	var attack_starts := {} # side ("left"/"right") -> attack/chain starts
	var special_starts := {} # side -> special-move starts
	var ultimates := {} # side -> ultimate cinematics started
	var transforms := {} # side -> transform starts
	var round_ends: Array = [] # {winner, reason, round}
	var match_end: Dictionary = {}

	func emit_event(event_name: StringName, payload: Dictionary = {}) -> void:
		match String(event_name):
			"hit":
				var id := _attacker_id(payload)
				hits[id] = int(hits.get(id, 0)) + 1
			"block":
				var id_blocked := _attacker_id(payload)
				blocks[id_blocked] = int(blocks.get(id_blocked, 0)) + 1
			"parry":
				var id_parried := _attacker_id(payload)
				parries[id_parried] = int(parries.get(id_parried, 0)) + 1
			"fighterEvent":
				var side := str(payload.get("side", "left"))
				var type := str(payload.get("type", ""))
				if type == "attackStart" or type == "chain":
					attack_starts[side] = int(attack_starts.get(side, 0)) + 1
					if str(kind_of_move.get(str(payload.get("moveId", "")), "")) == "special":
						special_starts[side] = int(special_starts.get(side, 0)) + 1
				elif type == "transformStart":
					transforms[side] = int(transforms.get(side, 0)) + 1
			"ultimateStart":
				var side_ult := str(payload.get("side", "left"))
				ultimates[side_ult] = int(ultimates.get(side_ult, 0)) + 1
			"roundEnd":
				round_ends.append({
					"winner": payload.get("winner", null),
					"reason": str(payload.get("reason", "")),
					"round": int(payload.get("round", 0)),
				})
			"matchEnd":
				match_end = payload.duplicate(true)
			_:
				pass

	func summary(id_a: String, id_b: String) -> Dictionary:
		var ko_rounds := 0
		for round_result: Dictionary in round_ends:
			var reason := str(round_result["reason"])
			if reason == "ko" or reason == "double-ko":
				ko_rounds += 1
		var attacks_total := int(attack_starts.get("left", 0)) + int(attack_starts.get("right", 0))
		var hits_a := int(hits.get(id_a, 0))
		var hits_b := int(hits.get(id_b, 0))
		return {
			"hits_by_side": [hits_a, hits_b],
			"hits_total": hits_a + hits_b,
			"ko_rounds": ko_rounds,
			"rounds_completed": round_ends.size(),
			"attacks_started": attacks_total,
			# Spec-literal: whiffs = attacks started - hits; blocks/parries are
			# reported separately, so a fully-defended poke counts as a whiff.
			"whiffs": maxi(0, attacks_total - (hits_a + hits_b)),
			"whiff_rate": 0.0 if attacks_total == 0 \
				else 1.0 - float(hits_a + hits_b) / float(attacks_total),
			"blocks": int(blocks.get(id_a, 0)) + int(blocks.get(id_b, 0)),
			"parries": int(parries.get(id_a, 0)) + int(parries.get(id_b, 0)),
			"specials_used": int(special_starts.get("left", 0)) + int(special_starts.get("right", 0)),
			"ultimates_used": int(ultimates.get("left", 0)) + int(ultimates.get("right", 0)),
			"transforms_used": int(transforms.get("left", 0)) + int(transforms.get("right", 0)),
			"round_reasons": round_ends.duplicate(true),
		}

	func _attacker_id(payload: Dictionary) -> String:
		return str(payload.get("attackerId", payload.get("attacker", "?")))
