extends SceneTree
## W9 AI benchmark — REAL match loop, no stubs:
##   godot --headless -s tests/ai_benchmark_test.gd
##
## Two AdaptiveAI instances (real roster JSON, real Battle + FighterSim, real
## Rng) fight full best-of-3 matches. 5 starter-pair matchups (goku, ichigo,
## jotaro, luffy, naruto — the unlockCost == 0 fighters) × 2 difficulties
## (standard, ace) = 10 matches, fixed seeds. Metrics count real Battle events
## (hit/block/parry/transform/ultimateStart) plus move-start tracking for
## specials and whiffs.
##
## GATE (asserted, never lowered): KO rate >= 50% of matches and
## mean clean hits >= 20 per match.
##
## Note: no W16 ability_system is bound, so projectile/rush specials that spawn
## travelling objects contribute only their authored melee/lunge windows. The
## benchmark measures the AI + arbiter, not the abilities layer.

const BattleLib_path := "res://scripts/combat/battle.gd"
const SIM_PATH := "res://scripts/fighters/fighter_sim.gd"

const RngLib := preload("res://scripts/core/rng.gd")
const AdaptiveAI := preload("res://scripts/ai/adaptive_ai.gd")

const STARTERS: Array = ["goku", "ichigo", "jotaro", "luffy", "naruto"]
const PAIRS: Array = [
	["goku", "ichigo"],
	["jotaro", "luffy"],
	["naruto", "goku"],
	["ichigo", "jotaro"],
	["luffy", "naruto"],
]
const DIFFICULTIES: Array = ["standard", "ace"]
const MAX_TICKS := 7200
const STUCK_RANGE := 3.0
const STUCK_TICKS := 300
const GATE_KO_RATE := 0.5
const GATE_MEAN_HITS := 20.0

var _battle_lib: Variant = null
var _sim_lib: Variant = null


## Counting bus: the benchmark's only view into combat events.
class CountingBus:
	extends RefCounted

	var counts: Dictionary = {}
	var hit_payloads: Array = []

	func emit_event(event_name: StringName, payload: Dictionary = {}) -> void:
		counts[event_name] = int(counts.get(event_name, 0)) + 1
		if event_name == &"hit":
			hit_payloads.append(payload)

	func subscribe(_event_name: StringName, _handler: Callable) -> Callable:
		return Callable()

	func unsubscribe(_event_name: StringName, _handler: Callable) -> void:
		pass

	func count(event_name: StringName) -> int:
		return int(counts.get(event_name, 0))


func _initialize() -> void:
	print("=== stickverse AI benchmark (real Battle + FighterSim) ===")
	_battle_lib = load(BattleLib_path)
	_sim_lib = load(SIM_PATH)
	if _battle_lib == null or _sim_lib == null:
		print("FATAL: battle.gd or fighter_sim.gd unavailable")
		quit(1)
		return
	var defs := _load_starters()
	if defs.size() < STARTERS.size():
		print("FATAL: expected %d starter JSONs, loaded %d" % [STARTERS.size(), defs.size()])
		quit(1)
		return

	var rows: Array = []
	var total_ko_matches := 0
	var total_hits := 0
	var total_illegal := 0
	var total_rounds := 0
	var total_blocked := 0
	var total_parries := 0
	var total_specials := 0
	var total_ultimates := 0
	var total_transforms := 0
	var total_whiffs := 0
	var total_stuck_runs := 0

	for pair in PAIRS:
		for diff in DIFFICULTIES:
			var seed_value: int = 1000 + PAIRS.find(pair) * 17 + DIFFICULTIES.find(diff) * 7
			var a: Dictionary = defs[str(pair[0])]
			var b: Dictionary = defs[str(pair[1])]
			var m := _run_match(a, b, diff, seed_value)
			print("  ran %s vs %s (%s, seed %d) hits=%d rounds=%d" % [
				str(pair[0]), str(pair[1]), str(diff), seed_value,
				int(m["hits"]), int(m["rounds"]),
			])
			total_ko_matches += 1 if int(m["kos"]) > 0 else 0
			total_hits += int(m["hits"])
			total_illegal += int(m["illegal"])
			total_rounds += int(m["rounds"])
			total_blocked += int(m["blocks"])
			total_parries += int(m["parries"])
			total_specials += int(m["specials"])
			total_ultimates += int(m["ultimates"])
			total_transforms += int(m["transforms"])
			total_whiffs += int(m["whiffs"])
			total_stuck_runs += int(m["stuck_runs"])
			rows.append({
				"pair": "%s vs %s" % [str(pair[0]), str(pair[1])],
				"diff": str(diff),
				"seed": seed_value,
				"m": m,
			})

	var matches := rows.size()
	var ko_rate := float(total_ko_matches) / float(matches)
	var mean_hits := float(total_hits) / float(matches)
	var mean_rounds := float(total_rounds) / float(matches)

	print("")
	print("PAIR            | DIFF     | SEED | RND | HIT | BLK | PRR | WHF | SPC | ULT | TRN | KO | STK | ILL | WINNER")
	for row in rows:
		var m: Dictionary = row["m"]
		print("%-15s | %-8s | %4d | %3d | %3d | %3d | %3d | %3d | %3d | %3d | %3d | %2d | %3d | %3d | %s" % [
			str(row["pair"]), str(row["diff"]), int(row["seed"]),
			int(m["rounds"]), int(m["hits"]), int(m["blocks"]), int(m["parries"]),
			int(m["whiffs"]), int(m["specials"]), int(m["ultimates"]), int(m["transforms"]),
			int(m["kos"]), int(m["stuck_runs"]), int(m["illegal"]),
			str(m["winner"]),
		])
	print("")
	print("MATCHES %d | KO RATE %.0f%% (gate >= 50%%) | MEAN HITS %.1f (gate >= 20)" % [
		matches, ko_rate * 100.0, mean_hits,
	])
	print("MEAN ROUNDS %.1f | MEAN BLOCKS %.1f | MEAN PARRIES %.1f | MEAN WHIFFS %.1f" % [
		mean_rounds, float(total_blocked) / matches, float(total_parries) / matches,
		float(total_whiffs) / matches,
	])
	print("MEAN SPECIALS %.1f | MEAN ULTIMATES %.1f | MEAN TRANSFORMS %.1f | STUCK RUNS %d | ILLEGAL STATES %d" % [
		float(total_specials) / matches, float(total_ultimates) / matches,
		float(total_transforms) / matches, total_stuck_runs, total_illegal,
	])

	var ko_gate_ok := ko_rate >= GATE_KO_RATE
	var hits_gate_ok := mean_hits >= GATE_MEAN_HITS
	var clean := total_illegal == 0
	print("GATE KO-rate>=50%%: %s | GATE mean-hits>=20: %s | sim legality clean: %s" % [
		"PASS" if ko_gate_ok else "FAIL",
		"PASS" if hits_gate_ok else "FAIL",
		"YES" if clean else "NO",
	])
	var gates_ok: int = int(ko_gate_ok) + int(hits_gate_ok) + int(clean)
	print("RESULT: %d/3 passed (0 skipped)" % gates_ok)
	quit(0 if (ko_gate_ok and hits_gate_ok and clean) else 1)


# ---------------------------------------------------------------------------
# Match runner
# ---------------------------------------------------------------------------

func _run_match(def_a: Dictionary, def_b: Dictionary, difficulty: String, seed_value: int) -> Dictionary:
	var sim_a: Variant = _sim_lib.new(def_a, 0, RngLib.new(seed_value * 2 + 1))
	var sim_b: Variant = _sim_lib.new(def_b, 1, RngLib.new(seed_value * 2 + 2))
	var bus := CountingBus.new()
	var battle: Variant = _battle_lib.new(bus, {"seed": seed_value})
	battle.start_match(def_a, def_b, {"sims": [sim_a, sim_b]})

	var ai_a: AdaptiveAI = AdaptiveAI.new(0, difficulty, seed_value * 10 + 1, {})
	var ai_b: AdaptiveAI = AdaptiveAI.new(1, difficulty, seed_value * 10 + 2, {})
	ai_a.set_definitions(def_a, def_b)
	ai_b.set_definitions(def_b, def_a)

	var special_ids := {"0": _id_set(def_a, "specials"), "1": _id_set(def_b, "specials")}
	var ult_ids := {"0": _id_set(def_a, "ultimate"), "1": _id_set(def_b, "ultimate")}

	var m := {
		"rounds": 0, "hits": 0, "blocks": 0, "parries": 0, "whiffs": 0,
		"specials": 0, "ultimates": 0, "transforms": 0, "kos": 0,
		"stuck_runs": 0, "illegal": 0, "winner": "-",
	}
	# Per-side move tracking for specials/ultimates/whiffs.
	var prev_move := {"0": "", "1": ""}
	var move_hit := {"0": false, "1": false}
	var move_pending := {"0": false, "1": false}
	# Stuck-idle detection (in range, nobody attacking).
	var calm_run := 0

	for tick_i in MAX_TICKS:
		if str(battle.phase) == "matchEnd":
			break
		# Clear BEFORE the tick so everything below reads exactly this tick's
		# events (hit attribution, roundEnd, transforms).
		bus.counts.clear()
		bus.hit_payloads.clear()
		var f1 := ai_a.sample(battle, 0)
		var f2 := ai_b.sample(battle, 1)
		battle.tick(f1, f2)

		# Event-based metrics from this tick's drain.
		m["hits"] = int(m["hits"]) + _clean_hits(bus)
		m["blocks"] = int(m["blocks"]) + bus.count(&"block")
		m["parries"] = int(m["parries"]) + bus.count(&"parry")
		m["transforms"] = int(m["transforms"]) + bus.count(&"transform")
		m["ultimates"] = int(m["ultimates"]) + bus.count(&"ultimateStart")

		# Move-start / whiff tracking.
		for side in 2:
			var state: Dictionary = battle.fighters[side]
			var key := str(side)
			var mid := str(state.get("move_id", ""))
			if mid != prev_move[key]:
				# Previous melee move ended without a hit → whiff.
				if move_pending[key] and not move_hit[key]:
					m["whiffs"] = int(m["whiffs"]) + 1
				move_pending[key] = mid != ""
				move_hit[key] = false
				prev_move[key] = mid
				if special_ids[key].has(mid):
					m["specials"] = int(m["specials"]) + 1
				elif ult_ids[key].has(mid):
					m["ultimates"] = int(m["ultimates"]) + 1
			if mid != "" and _side_hit(bus, side):
				move_hit[key] = true
				move_pending[key] = false

		# KO detection: round ended with a fighter at 0 health.
		if bus.count(&"roundEnd") > 0:
			m["rounds"] = int(m["rounds"]) + 1
			if float(battle.fighters[0].get("health", 1.0)) <= 0.0 \
					or float(battle.fighters[1].get("health", 1.0)) <= 0.0:
				m["kos"] = int(m["kos"]) + 1

		# Legality: NaN / out-of-bounds / negative health.
		for side in 2:
			var s: Dictionary = battle.fighters[side]
			var x := float(s.get("x", 0.0))
			var hp := float(s.get("health", 0.0))
			if is_nan(x) or x < SimConst.Arena.MIN_X - 0.5 or x > SimConst.Arena.MAX_X + 0.5 or hp < -0.001:
				m["illegal"] = int(m["illegal"]) + 1

		# Stuck: both idle-ish inside melee range with nothing happening.
		var s0: Dictionary = battle.fighters[0]
		var s1: Dictionary = battle.fighters[1]
		var near := absf(float(s0.get("x", 0.0)) - float(s1.get("x", 0.0))) <= STUCK_RANGE
		var busy := str(s0.get("move_id", "")) != "" or str(s1.get("move_id", "")) != ""
		var acted := int(f1.get("pressed", 0)) != 0 or int(f2.get("pressed", 0)) != 0
		if str(battle.phase) == "fight" and near and not busy and not acted \
				and _idleish(s0) and _idleish(s1):
			calm_run += 1
			if calm_run == STUCK_TICKS:
				m["stuck_runs"] = int(m["stuck_runs"]) + 1
		else:
			calm_run = 0

	if str(battle.phase) == "matchEnd":
		var w := int(battle.match_winner)
		m["winner"] = str(def_a.get("id", "a")) if w == 0 else (str(def_b.get("id", "b")) if w == 1 else "draw")
	else:
		m["winner"] = "timeout@%d" % MAX_TICKS
	return m


func _idleish(state: Dictionary) -> bool:
	return ["idle", "walk", "crouch", "block", "charge"].has(str(state.get("state", "idle")))


## Clean (unblocked, unparried) hits this tick.
func _clean_hits(bus: CountingBus) -> int:
	var n := 0
	for p in bus.hit_payloads:
		if bool(p.get("blocked", false)) or bool(p.get("parried", false)):
			continue
		n += 1
	return n


func _side_hit(bus: CountingBus, side: int) -> bool:
	for p in bus.hit_payloads:
		# _hit_payload carries the attacker's 0/1 side.
		if int(p.get("side", p.get("attackerSide", -1))) == side:
			return true
	return false


func _id_set(definition: Dictionary, key: String) -> Dictionary:
	var out := {}
	var raw: Variant = definition.get(key, null)
	if raw is Array:
		for id in raw:
			out[str(id)] = true
	elif raw is String:
		out[str(raw)] = true
	return out


func _load_starters() -> Dictionary:
	var defs := {}
	for id in STARTERS:
		var path := "res://data/fighters/%s.json" % id
		if not FileAccess.file_exists(path):
			continue
		var file := FileAccess.open(path, FileAccess.READ)
		var text := file.get_as_text()
		file.close()
		var json := JSON.new()
		if json.parse(text) == OK and json.data is Dictionary:
			defs[id] = json.data
	return defs
