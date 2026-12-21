extends SceneTree
## Mode wiring tests — real-roster ladder + run simulation + persistence +
## fight_config seam keys (what MatchController.start_match actually reads).
## Headless: godot --headless --path godot -s tests/modes_wire_test.gd

const MANIFEST_PATH := "res://data/roster_manifest.json"
const SAVE_TEST_PATH := "user://modes_wire_test_run.json"

var _failures: int = 0
var _count: int = 0


func _initialize() -> void:
	print("=== modes wire test ===")
	_test_boss_rush_ladder_real_roster()
	_test_five_fight_run()
	_test_persistence_roundtrip()
	_test_perfect_vs_sloppy()
	_test_rank_thresholds()
	_test_fight_config_seam()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _test_boss_rush_ladder_real_roster() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	var ids: Array[String] = []
	var costs: Array[int] = []
	for e in Ladder.build("boss_rush", manifest).entries:
		ids.append(str(e["id"]))
		costs.append(int(e["unlock_cost"]))
	_check("boss_rush covers 25 fights", ids.size() == 25)
	var unique := {}
	for id in ids:
		unique[id] = true
	_check("boss_rush covers all 25 ids exactly once", unique.size() == 25)
	var manifest_ids := {}
	for f in manifest["fighters"]:
		manifest_ids[str(f["id"])] = true
	var all_real := unique.size() == manifest_ids.size()
	for id in ids:
		if not manifest_ids.has(id):
			all_real = false
	_check("boss_rush ids match the real roster manifest", all_real)
	var sorted_ok := true
	for i in range(1, costs.size()):
		if costs[i] < costs[i - 1]:
			sorted_ok = false
	_check("boss_rush ordered by ascending unlock cost", sorted_ok)
	# Determinism across 3 independent builds.
	var a := Ladder.build("boss_rush", manifest).entries.duplicate(true)
	var b := Ladder.build("boss_rush", manifest).entries.duplicate(true)
	var c := Ladder.build_from_files("boss_rush").entries.duplicate(true)
	_check("boss_rush identical across 3 builds", a == b and b == c)
	# Final boss is the most expensive fighter.
	var last: Dictionary = Ladder.build("boss_rush", manifest).entries[24]
	_check("final entry flagged boss", bool(last.get("boss", false)))
	var max_cost: int = 0
	for f in manifest["fighters"]:
		max_cost = maxi(max_cost, int(f.get("unlockCost", 0)))
	_check("final boss is the most expensive fighter", int(last["unlock_cost"]) == max_cost)


func _result(won: bool, health_pct: float, elapsed: int, ult: bool, combo: int, meter: float) -> Dictionary:
	return {"won": won, "health_pct": health_pct, "elapsed_ticks": elapsed,
			"used_ultimate": ult, "max_combo": combo, "meter": meter}


func _test_five_fight_run() -> void:
	var run := RunState.start("boss_rush", "goku", 7)
	_check("boss_rush starts with 2 lives", run.lives == 2)
	_check("run index starts at 0", run.index == 0)

	# F1: clean-ish win, no ultimate.
	var r1 := run.record_result(_result(true, 80.0, 4000, false, 6, 40.0))
	# time bonus = round(500 * (5940-4000)/5940) = 163
	_check("F1 score 1000+163+250+60=1473", int(r1["total"]) == 1473)
	_check("F1 rank B (fixed 1413/2250=0.628, combo excluded)", str(r1["rank"]) == "B")
	_check("F1 win advances index", run.index == 1)
	_check("health restore +25% clamps to 100", run.health_pct == 100.0)
	_check("meter carry 35% of 40 = 14", is_equal_approx(run.meter, 14.0))

	# F2: sloppy win WITH ultimate.
	var r2 := run.record_result(_result(true, 60.0, 5000, true, 10, 80.0))
	# time bonus = round(500*940/5940) = 79; no no-ult bonus; combo 100
	_check("F2 score 1000+79+0+100=1179", int(r2["total"]) == 1179)
	_check("F2 health carry 60+25=85", run.health_pct == 85.0)
	_check("F2 meter carry 80*0.35=28", is_equal_approx(run.meter, 28.0))

	# F3: loss — costs a life, retry same opponent, full reset.
	var opponent_before := run.current_opponent_id()
	var r3 := run.record_result(_result(false, 0.0, 5940, true, 4, 50.0))
	_check("F3 loss scores 0", int(r3["total"]) == 0)
	_check("F3 lives 2 -> 1", run.lives == 1)
	_check("F3 retries same opponent", run.current_opponent_id() == opponent_before)
	_check("F3 run not finished at 1 life", not run.is_over())

	# F4: quick win, big combo.
	var r4 := run.record_result(_result(true, 40.0, 1000, false, 3, 100.0))
	# time bonus = round(500*4940/5940) = 416; +250 no-ult; +30 combo
	_check("F4 score 1000+416+250+30=1696", int(r4["total"]) == 1696)
	_check("F4 health carry 40+25=65", run.health_pct == 65.0)
	_check("F4 meter carry 100*0.35=35", is_equal_approx(run.meter, 35.0))

	# F5: perfect flash win.
	var r5 := run.record_result(_result(true, 100.0, 3564, false, 0, 50.0))
	# perfect 500 + time round(500*2376/5940)=200 + no-ult 250 => 1950
	_check("F5 score 1000+500+200+250=1950", int(r5["total"]) == 1950)
	_check("F5 rank S (1950/2250=0.867? no -> A 0.867<0.9) = A", str(r5["rank"]) == "A")

	_check("5 fights, 4 wins -> index 4", run.index == 4)
	_check("run total 1473+1179+0+1696+1950 = 6298", run.score == 6298)
	var summary := Scoring.results_summary(run.cfg, run)
	_check("summary score 6298", int(summary["score"]) == 6298)
	_check("summary 4/5 won", int(summary["fights_won"]) == 4)
	_check("summary max_combo 10", int(summary["max_combo"]) == 10)
	_check("summary rank B (6298/(2250*5)=0.5598)", str(summary["rank"]) == "B")


func _test_persistence_roundtrip() -> void:
	var run := RunState.start("boss_rush", "goku", 7)
	run.record_result(_result(true, 80.0, 4000, false, 6, 40.0))
	run.record_result(_result(true, 60.0, 5000, true, 10, 80.0))
	run.record_result(_result(false, 0.0, 5940, true, 4, 50.0))
	_check("save mid-run", run.save(SAVE_TEST_PATH))
	var loaded := RunState.load_from(SAVE_TEST_PATH)
	_check("reload returns a run", loaded != null)
	if loaded == null:
		return
	var same := loaded.index == run.index and loaded.lives == run.lives \
			and loaded.score == run.score \
			and is_equal_approx(loaded.health_pct, run.health_pct) \
			and is_equal_approx(loaded.meter, run.meter) \
			and loaded.player_id == run.player_id \
			and loaded.seed_value == run.seed_value \
			and loaded.results.size() == run.results.size()
	_check("reloaded state identical (index/lives/score/health/meter/results)", same)
	_check("reloaded ladder identical", loaded.current_opponent_id() == run.current_opponent_id())
	_check("reloaded score 2652 (1473+1179+0)", loaded.score == 2652)
	DirAccess.remove_absolute(SAVE_TEST_PATH)


func _test_perfect_vs_sloppy() -> void:
	var cfg := ModeConfig.make("boss_rush")
	var perfect := Scoring.fight_score(cfg, _result(true, 100.0, 4000, false, 0, 0.0))
	var sloppy := Scoring.fight_score(cfg, _result(true, 35.0, 4000, false, 0, 0.0))
	_check("perfect win (1913) > sloppy win (1413) at equal duration",
			int(perfect["total"]) > int(sloppy["total"]))
	_check("delta is exactly the perfect bonus", int(perfect["total"]) - int(sloppy["total"]) == 500)


func _test_rank_thresholds() -> void:
	var cfg := ModeConfig.make("boss_rush")
	# Ideal per fight = 1000+500+500+250 = 2250. Combo excluded from rank.
	_check("2250 -> S", Scoring.fight_rank(2250, cfg) == "S")
	_check("2025 -> S", Scoring.fight_rank(2025, cfg) == "S")
	_check("2024 -> A", Scoring.fight_rank(2024, cfg) == "A")
	_check("1575 -> A", Scoring.fight_rank(1575, cfg) == "A")
	_check("1574 -> B", Scoring.fight_rank(1574, cfg) == "B")
	_check("1125 -> B", Scoring.fight_rank(1125, cfg) == "B")
	_check("1124 -> C", Scoring.fight_rank(1124, cfg) == "C")
	_check("0 -> C", Scoring.fight_rank(0, cfg) == "C")


func _test_fight_config_seam() -> void:
	var run := RunState.start("boss_rush", "goku", 7)
	var cfg := run.fight_config()
	# Keys MatchController.start_match() actually reads.
	for key in ["p1_id", "p2_id", "cpu", "ai_difficulty", "seed"]:
		_check("fight_config has controller key '%s'" % key, cfg.has(key))
	_check("p1_id == player id", str(cfg["p1_id"]) == "goku")
	_check("p2_id == ladder opponent", str(cfg["p2_id"]) == run.current_opponent_id())
	var tier := str(cfg["ai_difficulty"])
	_check("ai_difficulty is a real AiProfiles tier (got '%s')" % tier,
			tier in ["rookie", "standard", "ace", "limit"])
	_check("cpu true", bool(cfg["cpu"]))
	# Fight 24 of boss_rush: difficulty 0.5 + 0.04*24 = 1.46 -> "limit".
	var last_tier := str(run.fight_config(24)["ai_difficulty"])
	_check("final boss difficulty maps to 'limit'", last_tier == "limit")
	_check("top-level seed is an int", cfg["seed"] is int)
	# Documented seam keys still present.
	for key in ["p1", "p2", "difficulty", "stage", "mode", "modifiers"]:
		_check("fight_config keeps documented key '%s'" % key, cfg.has(key))
