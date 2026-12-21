extends SceneTree
## Mode layer tests — ladder ordering, coverage, scoring math, persistence.
## Headless: godot --headless --path godot -s tests/modes_test.gd
## Pure-logic only; deterministic by contract (same manifest -> same ladder).

const MANIFEST_PATH := "res://data/roster_manifest.json"
const SAVE_TEST_PATH := "user://modes_test_run.json"

var _failures: int = 0
var _count: int = 0


func _initialize() -> void:
	print("=== modes test ===")
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	_test_ladder_determinism(manifest)
	_test_arcade(manifest)
	_test_boss_rush(manifest)
	_test_survival(manifest)
	_test_difficulty()
	_test_scoring()
	_test_run_state_persistence()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _ids(ladder: Ladder) -> Array[String]:
	var out: Array[String] = []
	for e in ladder.entries:
		out.append(str(e["id"]))
	return out


func _test_ladder_determinism(manifest: Dictionary) -> void:
	for mode in ["arcade", "boss_rush", "survival"]:
		var a := _ids(Ladder.build(mode, manifest))
		var b := _ids(Ladder.build(mode, manifest))
		_check("%s deterministic order" % mode, a == b and a.size() > 0)
	# Tie-break proof: shuffle source order -> same sorted result.
	var shuffled: Array = manifest["fighters"].duplicate()
	shuffled.reverse()
	var c := _ids(Ladder.build("boss_rush", {"fighters": shuffled, "starters": manifest["starters"]}))
	_check("order independent of manifest source order", c == _ids(Ladder.build("boss_rush", manifest)))


func _test_arcade(manifest: Dictionary) -> void:
	var ladder := Ladder.build("arcade", manifest)
	var ids := _ids(ladder)
	_check("arcade covers 25 fights", ids.size() == 25)
	var unique := {}
	for id in ids:
		unique[id] = true
	_check("arcade covers all 25 ids exactly once", unique.size() == 25)
	# Universe blocks follow starters order; each block ends on its boss.
	var starters: Array = manifest["starters"]
	var universe_of := {}
	for f in manifest["fighters"]:
		universe_of[str(f["id"])] = str(f["universe"])
	var expected_universes: Array[String] = []
	for s in starters:
		var u: String = universe_of[str(s)]
		if not expected_universes.has(u):
			expected_universes.append(u)
	var ok_order := true
	var boss_count := 0
	for i in ids.size():
		var u: String = universe_of[ids[i]]
		var want: String = expected_universes[i / 5]
		if u != want:
			ok_order = false
		if ladder.is_boss(i, ids[i]):
			boss_count += 1
			if i % 5 != 4:
				ok_order = false
	_check("arcade universe blocks follow starters order, boss last per block", ok_order)
	_check("arcade has exactly 5 bosses", boss_count == 5)
	_check("arcade total()", ladder.total() == 25)
	_check("arcade past-end returns {}", ladder.next_opponent(25).is_empty())
	var cost_of := {}
	for f in manifest["fighters"]:
		cost_of[str(f["id"])] = int(f["unlockCost"])
	var boss_is_costliest := true
	for i in [4, 9, 14, 19, 24]:
		var universe: String = universe_of[ids[i]]
		var max_cost := 0
		for f in manifest["fighters"]:
			if str(f["universe"]) == universe:
				max_cost = maxi(max_cost, int(f["unlockCost"]))
		if cost_of[ids[i]] != max_cost:
			boss_is_costliest = false
	_check("arcade bosses are the costliest of their universe", boss_is_costliest)


func _test_boss_rush(manifest: Dictionary) -> void:
	var ladder := Ladder.build("boss_rush", manifest)
	var ids := _ids(ladder)
	_check("boss_rush covers 25 fights", ids.size() == 25)
	var unique := {}
	for id in ids:
		unique[id] = true
	_check("boss_rush covers all 25 ids exactly once", unique.size() == 25)
	var ascending := true
	var cost_of := {}
	for f in manifest["fighters"]:
		cost_of[str(f["id"])] = int(f["unlockCost"])
	for i in range(1, ids.size()):
		var prev: int = cost_of[ids[i - 1]]
		var cur: int = cost_of[ids[i]]
		if cur < prev or (cur == prev and ids[i] < ids[i - 1]):
			ascending = false
	_check("boss_rush ascending by (unlock_cost, id)", ascending)
	var first_boss := -1
	for i in ids.size():
		if ladder.is_boss(i, ids[i]):
			first_boss = i
			break
	_check("boss_rush single boss is the final fight", first_boss == 24)


func _test_survival(manifest: Dictionary) -> void:
	var ladder := Ladder.build("survival", manifest)
	_check("survival endless: total() == 0", ladder.total() == 0)
	var first_25: Array[String] = []
	for i in 25:
		first_25.append(str(ladder.next_opponent(i)["id"]))
	var unique := {}
	for id in first_25:
		unique[id] = true
	_check("survival first cycle covers all 25 ids once", unique.size() == 25)
	_check("survival wraps deterministically", str(ladder.next_opponent(25)["id"]) == first_25[0])
	var boss_pattern := true
	for i in 25:
		if ladder.is_boss(i, first_25[i]) != ((i + 1) % 5 == 0):
			boss_pattern = false
	_check("survival boss every 5th fight", boss_pattern)


func _test_difficulty() -> void:
	var cfg := ModeConfig.make("arcade")
	var ladder := Ladder.build("arcade", {})
	var d0 := ladder.difficulty_for(0, cfg)
	var d10 := ladder.difficulty_for(10, cfg)
	_check("difficulty starts at difficulty_start", absf(d0 - cfg.difficulty_start) < 0.0001)
	_check("difficulty ramps linearly", absf(d10 - (cfg.difficulty_start + cfg.difficulty_ramp * 10.0)) < 0.0001)
	_check("difficulty clamped to max", ladder.difficulty_for(9999, cfg) == cfg.difficulty_max)
	var scfg := ModeConfig.make("survival")
	var sladder := Ladder.build("survival", {})
	_check("survival escalates per 5-fight block",
		sladder.difficulty_for(4, scfg) == scfg.difficulty_start
		and absf(sladder.difficulty_for(5, scfg) - (scfg.difficulty_start + scfg.survival_escalation_step)) < 0.0001)


func _test_scoring() -> void:
	var cfg := ModeConfig.make("arcade")
	_check("plain win = 1000", int(Scoring.fight_score(cfg, {"won": true, "health_pct": 50.0, "elapsed_ticks": 5940, "used_ultimate": true, "max_combo": 0})["total"]) == 1000)
	var flash := Scoring.fight_score(cfg, {"won": true, "health_pct": 100.0, "elapsed_ticks": 0, "used_ultimate": false, "max_combo": 0})
	_check("perfect flash KO (no ult) = 2250", int(flash["total"]) == 2250)
	_check("flash KO rank S", str(flash["rank"]) == "S")
	var half := Scoring.fight_score(cfg, {"won": true, "health_pct": 100.0, "elapsed_ticks": 2970, "used_ultimate": true, "max_combo": 0})
	_check("half-clock time bonus ~250", absi(int(half["time_bonus"]) - 250) <= 1)
	var combo := Scoring.fight_score(cfg, {"won": true, "health_pct": 10.0, "elapsed_ticks": 5940, "used_ultimate": true, "max_combo": 7})
	_check("combo bonus 7 hits = +70", int(combo["combo_bonus"]) == 70)
	var loss := Scoring.fight_score(cfg, {"won": false, "health_pct": 0.0, "elapsed_ticks": 100, "used_ultimate": false, "max_combo": 9})
	_check("loss scores nothing", int(loss["total"]) == 0)
	_check("run rank A at ~0.75 ideal", Scoring.run_rank(1687, 1, cfg) == "A")
	_check("run rank C at low score", Scoring.run_rank(100, 1, cfg) == "C")


func _test_run_state_persistence() -> void:
	var run := RunState.start("arcade", "goku", 3)
	_check("run starts at index 0 with config lives", run.index == 0 and run.lives == ModeConfig.make("arcade").lives)
	var fc := run.fight_config()
	_check("fight_config seam keys", fc.has("p1") and fc.has("p2") and fc.has("difficulty") and fc.has("stage") and fc.has("mode") and fc.has("modifiers"))
	_check("fight_config p1 carries player state", str(fc["p1"]["id"]) == "goku" and float(fc["p1"]["health_pct"]) == 100.0)
	# Win with carry: 40% health + 40% restore -> 70%? health 30 -> 30+40=70.
	run.record_result({"won": true, "health_pct": 30.0, "elapsed_ticks": 3000, "used_ultimate": false, "max_combo": 5, "meter": 40.0})
	_check("win advances index", run.index == 1)
	_check("health carry = health + restore% (clamped)", absf(run.health_pct - 70.0) < 0.001)
	_check("meter carry = 50% of meter 40 -> 20", absf(run.meter - 20.0) < 0.001)
	_check("score accumulates", run.score > 0)
	var cfg_fc := run.fight_config()
	_check("carried state flows into next fight_config", absf(float(cfg_fc["p1"]["health_pct"]) - 70.0) < 0.001)
	# Loss costs a life and retries the same opponent.
	var retry_id := run.current_opponent_id()
	run.record_result({"won": false, "health_pct": 0.0, "elapsed_ticks": 1000, "used_ultimate": true, "max_combo": 0})
	_check("loss keeps index, costs a life", run.index == 1 and run.lives == 2 and not run.is_over())
	_check("loss retries same opponent", run.current_opponent_id() == retry_id)
	_check("loss restores full health", run.health_pct == 100.0)
	# Persistence round-trip.
	_check("save ok", run.save(SAVE_TEST_PATH))
	var restored := RunState.load_from(SAVE_TEST_PATH)
	_check("restore non-null", restored != null)
	if restored != null:
		_check("round-trip index/lives/score/health/meter",
			restored.index == run.index and restored.lives == run.lives
			and restored.score == run.score and absf(restored.health_pct - run.health_pct) < 0.001
			and absf(restored.meter - run.meter) < 0.001)
		_check("round-trip results", restored.results.size() == run.results.size())
		_check("round-trip ladder identical", _ids(restored.ladder) == _ids(run.ladder))
	# Schema mismatch discarded, never crashes.
	var bad := {"schema_version": 999}
	var f := FileAccess.open(SAVE_TEST_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(bad))
	f.close()
	_check("schema mismatch -> null", RunState.load_from(SAVE_TEST_PATH) == null)
	DirAccess.remove_absolute(SAVE_TEST_PATH)
