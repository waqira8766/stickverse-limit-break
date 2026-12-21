extends SceneTree
## Mode wiring tests — proves a real boss_rush run works end-to-end against
## the REAL roster manifest, through the same seams the fight scene uses.
## Headless: godot --headless --path godot -s tests/modes_wire_test.gd
## Pure-logic, deterministic by contract.

const MANIFEST_PATH := "res://data/roster_manifest.json"
const SAVE_PATH := "user://modes_wire_test_run.json"

var _failures: int = 0
var _count: int = 0


func _initialize() -> void:
	print("=== modes wire test ===")
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	_test_ladder_build(manifest)
	_test_full_run()
	_test_persistence()
	_test_ranking()
	_test_glue(manifest)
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


func _test_ladder_build(manifest: Dictionary) -> void:
	var cost_of := {}
	for f in manifest["fighters"]:
		cost_of[str(f["id"])] = int(f["unlockCost"])
	# Deterministic across 3 builds from the real manifest.
	var a := _ids(Ladder.build("boss_rush", manifest))
	var b := _ids(Ladder.build("boss_rush", manifest))
	var c := _ids(Ladder.build_from_files("boss_rush"))
	_check("boss_rush ladder identical across 3 builds", a == b and b == c)
	_check("boss_rush ladder has 25 entries", a.size() == 25)
	var unique := {}
	for id in a:
		unique[id] = true
	_check("all 25 roster ids exactly once", unique.size() == 25)
	var ascending := true
	for i in range(1, a.size()):
		if cost_of[a[i]] < cost_of[a[i - 1]] or (cost_of[a[i]] == cost_of[a[i - 1]] and a[i] < a[i - 1]):
			ascending = false
	_check("ordered by unlock_cost ascending (tie-break id)", ascending)
	_check("final fight is the costliest (boss)", Ladder.build("boss_rush", manifest).is_boss(24, a[24]))


func _test_full_run() -> void:
	# Real 5-fight run: W W W L W against the boss_rush ladder.
	var run := RunState.start("boss_rush", "goku", 7)
	var cfg := run.cfg
	_check("boss_rush run starts at index 0", run.index == 0 and run.lives == cfg.lives)

	# F1: perfect-ish win. elapsed 3000/5940 ticks, no ult, combo 4.
	var r1 := run.record_result({"won": true, "health_pct": 100.0, "elapsed_ticks": 3000, "used_ultimate": false, "max_combo": 4, "meter": 80.0})
	# time_bonus = round(500 * 2940/5940) = 247; total = 1000+500+247+250+40
	_check("F1 score 1000+500+247+250+40 = 2037", int(r1["total"]) == 2037)
	# fixed = 1000+500+247+250 = 1997; 1997/2250 = 0.888 < 0.9 -> rank A (S needs >= 0.9).
	_check("F1 rank A (0.888 ideal, just under S threshold)", str(r1["rank"]) == "A")
	_check("F1 index -> 1", run.index == 1)
	# health 100 + 25% restore clamps to 100; meter 80 * 35% = 28.
	_check("health restore 25%% clamps at 100", absf(run.health_pct - 100.0) < 0.001)
	_check("meter carry 35%%: 80 -> 28", absf(run.meter - 28.0) < 0.001)

	# F2: win, mid health, ultimate used, meter 60 -> 21.
	var r2 := run.record_result({"won": true, "health_pct": 55.0, "elapsed_ticks": 4000, "used_ultimate": true, "max_combo": 0, "meter": 60.0})
	# time_bonus = round(500*1940/5940) = 163; total = 1000+163
	_check("F2 score 1000+163 = 1163 (no perfect, no no-ult bonus)", int(r2["total"]) == 1163)
	_check("health carry 55+25 = 80", absf(run.health_pct - 80.0) < 0.001)
	_check("meter carry 60*0.35 = 21", absf(run.meter - 21.0) < 0.001)

	# F3: win at full clock, ult, combo 2 -> 1000+20.
	var r3 := run.record_result({"won": true, "health_pct": 20.0, "elapsed_ticks": 5940, "used_ultimate": true, "max_combo": 2, "meter": 50.0})
	_check("F3 score 1000+20 = 1020", int(r3["total"]) == 1020)

	# Persist mid-way (3 fights fought), then reload and compare.
	var snapshot := run.to_json_dict()
	var mid_score := run.score
	_check("mid-run save ok", run.save(SAVE_PATH))
	var reloaded := RunState.load_from(SAVE_PATH)
	_check("mid-run reload non-null", reloaded != null)
	if reloaded != null:
		_check("reloaded state identical (index/lives/score/health/meter/seed)",
			reloaded.index == run.index and reloaded.lives == run.lives
			and reloaded.score == run.score and reloaded.seed_value == run.seed_value
			and absf(reloaded.health_pct - run.health_pct) < 0.001
			and absf(reloaded.meter - run.meter) < 0.001)
		_check("reloaded results identical", reloaded.results == run.results)
		_check("reloaded fight_config identical", reloaded.fight_config() == run.fight_config())

	# F4: LOSS -> lives 2 -> 1, no score, retry same opponent at full health.
	var retry_id := run.current_opponent_id()
	var r4 := run.record_result({"won": false, "health_pct": 0.0, "elapsed_ticks": 2000, "used_ultimate": false, "max_combo": 0})
	_check("loss scores 0", int(r4["total"]) == 0)
	_check("loss costs a life (2 -> 1)", run.lives == 1 and run.index == 3)
	_check("loss retries same opponent", run.current_opponent_id() == retry_id)
	_check("loss restores 100 health, 0 meter", run.health_pct == 100.0 and run.meter == 0.0)

	# F5: flash perfect KO, no ult, combo 0 -> ideal 2250.
	var r5 := run.record_result({"won": true, "health_pct": 100.0, "elapsed_ticks": 0, "used_ultimate": false, "max_combo": 0, "meter": 0.0})
	_check("F5 flash perfect = 2250", int(r5["total"]) == 2250)
	_check("run total = 2037+1163+1020+0+2250 = 6471", run.score == 2037 + 1163 + 1020 + 0 + 2250)
	_check("score accumulates monotonically", run.score > mid_score)
	var summary := Scoring.results_summary(cfg, run)
	# 6471 / (2250*5) = 0.575 -> rank B; 4 wins of 5 fights.
	_check("results_summary: 4 won of 5, rank B at 6471/11250",
		int(summary["fights_won"]) == 4 and int(summary["fights_fought"]) == 5
		and str(summary["rank"]) == "B" and int(summary["score"]) == run.score)
	DirAccess.remove_absolute(SAVE_PATH)


func _test_persistence() -> void:
	# Corrupt / mismatched schema degrades to null, never crashes.
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"schema_version": 999}))
	f.close()
	_check("schema mismatch -> null (no stale run restored)", RunState.load_from(SAVE_PATH) == null)
	DirAccess.remove_absolute(SAVE_PATH)


func _test_ranking() -> void:
	var cfg := ModeConfig.make("arcade") # ideal per fight = 2250
	# Perfect win beats a sloppy win over the SAME duration.
	var fast := 2000
	var perfect := Scoring.fight_score(cfg, {"won": true, "health_pct": 100.0, "elapsed_ticks": fast, "used_ultimate": false, "max_combo": 0})
	var sloppy := Scoring.fight_score(cfg, {"won": true, "health_pct": 5.0, "elapsed_ticks": fast, "used_ultimate": true, "max_combo": 0})
	_check("perfect win > sloppy win at same duration", int(perfect["total"]) > int(sloppy["total"]))
	print("      perfect=%d sloppy=%d (same %d ticks)" % [int(perfect["total"]), int(sloppy["total"]), fast])
	# Threshold fractions of ideal 2250: S>=0.9(2025) A>=0.7(1575) B>=0.5(1125) else C.
	_check("S at exactly 0.9 ideal (2025)", Scoring.fight_rank(2025, cfg) == "S")
	_check("A at 0.7 ideal (1575)", Scoring.fight_rank(1575, cfg) == "A")
	_check("B at 0.5 ideal (1125)", Scoring.fight_rank(1125, cfg) == "B")
	_check("C below 0.5 (1124)", Scoring.fight_rank(1124, cfg) == "C")
	_check("A just below S (2024)", Scoring.fight_rank(2024, cfg) == "A")
	_check("zero score -> C", Scoring.run_rank(0, 3, cfg) == "C")


func _test_glue(manifest: Dictionary) -> void:
	# start_match_config() must emit exactly the keys MatchController consumes.
	var run := RunState.start("boss_rush", "goku", 7)
	var sm := run.start_match_config(24) # final boss: highest difficulty
	_check("start_match_config has controller keys",
		sm.has("p1_id") and sm.has("p2_id") and sm.has("cpu") and sm.has("ai_difficulty") and sm.has("seed") and sm.has("modifiers"))
	_check("p1/p2 flattened to ids", str(sm["p1_id"]) == "goku" and str(sm["p2_id"]) == str(run.ladder.entries[24]["id"]))
	_check("modifiers is a 2-entry per-fighter Array", sm["modifiers"] is Array and (sm["modifiers"] as Array).size() == 2)
	_check("boss difficulty maps to 'limit' tier", str(sm["ai_difficulty"]) == "limit")
	_check("early fight maps to a valid AiProfiles tier",
		AiProfiles.ORDER.has(str(run.start_match_config(0)["ai_difficulty"])))
	_check("empty config past ladder end", run.start_match_config(99).is_empty())
	var raw := run.fight_config(24)
	_check("raw fight_config nested p1/p2 (documented mismatch source)",
		raw.has("p1") and raw["p1"] is Dictionary and raw.has("p2") and not (raw["p2"] is Dictionary))
