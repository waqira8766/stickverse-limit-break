class_name RunState
extends RefCounted
## Mutable state for one mode run (ladder position, lives, score, carry
## rules) plus the persistence + fight-config seams the orchestrator wires.
##
## Seam contract (full details in godot/docs/MODES.md):
## - `fight_config(index)` -> Dictionary consumed by the fight scene:
##   { p1: {id, health_pct, meter}, p2: id, difficulty: float, stage: String,
##     mode: String, modifiers: {...} }
## - `record_result(result)` consumes the fight result Dictionary documented
##   in scoring.gd. Absent keys degrade gracefully (defaults = worst case).
## - `save()` / `RunState.load_from()` persist a versioned JSON snapshot under
##   user:// so a run survives a quit.

const SCHEMA_VERSION := 1
const SAVE_PATH := "user://modes/run_state.json"
const PERSIST_DIR := "user://modes"

var cfg: ModeConfig
var ladder: Ladder
var player_id: String = ""
var index: int = 0
var lives: int = 3
var score: int = 0
## Carried player state between fights (percent of max health, 0..100 meter).
var health_pct: float = 100.0
var meter: float = 0.0
## Per-fight scoring breakdowns (Scoring.fight_score output + opponent id).
var results: Array[Dictionary] = []
var seed_value: int = 0
var finished: bool = false


static func start(p_mode_id: String, p_player_id: String, p_seed: int = 0) -> RunState:
	var run := RunState.new()
	run.cfg = ModeConfig.make(p_mode_id)
	run.ladder = Ladder.build(p_mode_id, _load_manifest())
	run.player_id = p_player_id
	run.lives = run.cfg.lives
	run.seed_value = p_seed
	return run


static func _load_manifest() -> Dictionary:
	if FileAccess.file_exists(Ladder.MANIFEST_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(Ladder.MANIFEST_PATH))
		if parsed is Dictionary:
			return parsed
	push_warning("RunState: roster manifest unavailable — ladder will be empty")
	return {}


## Map the float difficulty ramp onto the four AiProfiles tier names
## (scripts/ai/profiles.gd). Controller feeds ai_difficulty as a String tier;
## an unknown string would silently degrade to "standard".
static func ai_tier_for(difficulty: float) -> String:
	if difficulty < 0.45:
		return "rookie"
	if difficulty < 0.85:
		return "standard"
	if difficulty < 1.15:
		return "ace"
	return "limit"


func fight_config(p_index: int = -1) -> Dictionary:
	var i := index if p_index < 0 else p_index
	var opponent := ladder.next_opponent(i)
	if opponent.is_empty():
		return {}
	var difficulty := ladder.difficulty_for(i, cfg)
	var boss := ladder.is_boss(i, str(opponent.get("id", "")))
	# Emitted in BOTH shapes: the documented mode-layer seam (p1/p2/difficulty/
	# modifiers) AND the keys MatchController.start_match actually reads
	# (p1_id/p2_id/ai_difficulty/seed). The host may pass this Dictionary
	# straight to FightScene.start_match(); see godot/docs/MODES_WIRING.md.
	return {
		"p1": {"id": player_id, "health_pct": health_pct, "meter": meter},
		"p2": str(opponent.get("id", "")),
		# --- keys read by match_controller.gd start_match() ---
		"p1_id": player_id,
		"p2_id": str(opponent.get("id", "")),
		"ai_difficulty": ai_tier_for(difficulty),
		"seed": seed_value + i,
		"cpu": true,
		"difficulty": difficulty,
		"stage": ladder.stage_for(str(opponent.get("universe", ""))),
		"mode": cfg.mode_id,
		"modifiers": {
			"boss": boss,
			"index": i,
			# Presentation/AI-facing multipliers derived from the difficulty
			# ramp; the fight scene clamps these to its own balance rules.
			"enemy_health_mult": 1.0 + maxf(difficulty - 1.0, 0.0) * 0.5,
			"enemy_damage_mult": 1.0 + maxf(difficulty - 1.0, 0.0) * 0.35,
			"time_limit_seconds": cfg.time_limit_seconds,
			"seed": seed_value + i,
		},
	}


## Adapter: flatten `fight_config()` into the Dictionary FightScene.
## start_match() / MatchController.start_match() actually consumes
## (p1_id/p2_id/cpu/ai_difficulty/seed/modifiers[Array]).
## Resolves the key mismatches listed in godot/docs/MODES_WIRING.md:
## p1:{id,..} -> p1_id, p2 -> p2_id, difficulty float -> ai_difficulty tier,
## modifiers Dict -> per-fighter modifier Array (sim modifier keys).
## health_pct/meter have NO start_match equivalent yet (documented gap), so
## they are dropped here; the orchestrator must inject them post-start.
func start_match_config(p_index: int = -1) -> Dictionary:
	var fc := fight_config(p_index)
	if fc.is_empty():
		return {}
	var mods: Dictionary = fc.get("modifiers", {})
	return {
		"p1_id": str(fc["p1"]["id"]),
		"p2_id": str(fc["p2"]),
		"cpu": true,
		"ai_difficulty": difficulty_tier(float(fc["difficulty"])),
		"seed": int(mods.get("seed", seed_value)),
		"modifiers": [
			{}, # P1: carried health_pct/meter need a fight-scene hook (gap)
			{
				"defense_multiplier": 1.0 / maxf(float(mods.get("enemy_health_mult", 1.0)), 0.01),
				"special_power_multiplier": float(mods.get("enemy_damage_mult", 1.0)),
			},
		],
	}


## Map the ladder's float difficulty (difficulty_start..difficulty_max) onto
## the AdaptiveAI profile names (scripts/ai/profiles.gd ORDER).
static func difficulty_tier(difficulty: float) -> String:
	if difficulty < 0.75:
		return "rookie"
	if difficulty < 1.05:
		return "standard"
	if difficulty < 1.35:
		return "ace"
	return "limit"


## Feed one fight result (scoring.gd contract) and advance the run.
## On a win: index++, health/meter carry per config. On a loss: lose a life
## and retry the same opponent at restored health; 0 lives ends the run.
func record_result(result: Dictionary) -> Dictionary:
	var breakdown := Scoring.fight_score(cfg, result)
	var entry := breakdown.duplicate()
	entry["opponent"] = current_opponent_id()
	entry["combo_hits"] = int(result.get("max_combo", 0))
	entry["won"] = bool(result.get("won", false))
	results.append(entry)
	score += int(breakdown["total"])
	if entry["won"]:
		index += 1
		_carry_after_win(result)
		if not cfg.is_endless() and index >= ladder.total():
			finished = true
	else:
		lives -= 1
		health_pct = 100.0
		meter = 0.0
		if lives <= 0:
			finished = true
	return entry


func _carry_after_win(result: Dictionary) -> void:
	health_pct = clampf(float(result.get("health_pct", 0.0)) + cfg.health_restore_percent, 0.0, 100.0)
	match cfg.meter_carry_rule:
		ModeConfig.METER_NONE:
			meter = 0.0
		ModeConfig.METER_FULL:
			meter = clampf(float(result.get("meter", 0.0)), 0.0, 100.0)
		_:
			meter = clampf(float(result.get("meter", 0.0)) * cfg.meter_carryover_percent / 100.0, 0.0, 100.0)


func current_opponent_id() -> String:
	var opponent := ladder.next_opponent(index)
	return str(opponent.get("id", ""))


func is_over() -> bool:
	return finished


## True when the ladder was cleared (all finite fights won, lives remaining).
func is_victory() -> bool:
	return finished and lives > 0 and (cfg.is_endless() or index >= ladder.total())


## --- persistence (versioned JSON) -----------------------------------------

func save(path: String = SAVE_PATH) -> bool:
	DirAccess.make_dir_recursive_absolute(PERSIST_DIR)
	var data := to_json_dict()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("RunState.save: cannot write %s" % path)
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true


func to_json_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"mode_id": cfg.mode_id if cfg != null else "",
		"player_id": player_id,
		"index": index,
		"lives": lives,
		"score": score,
		"health_pct": health_pct,
		"meter": meter,
		"seed": seed_value,
		"finished": finished,
		"results": results,
	}


static func load_from(path: String = SAVE_PATH) -> RunState:
	if not FileAccess.file_exists(path):
		return null
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return from_json_dict(parsed)
	push_warning("RunState.load_from: corrupt save at %s" % path)
	return null


static func from_json_dict(data: Dictionary) -> RunState:
	if int(data.get("schema_version", -1)) != SCHEMA_VERSION:
		push_warning("RunState.from_json_dict: schema mismatch, discarding run")
		return null
	var run := RunState.new()
	var mode_id := str(data.get("mode_id", "arcade"))
	run.cfg = ModeConfig.make(mode_id)
	run.ladder = Ladder.build(mode_id, _load_manifest())
	run.player_id = str(data.get("player_id", ""))
	run.index = int(data.get("index", 0))
	run.lives = int(data.get("lives", run.cfg.lives))
	run.score = int(data.get("score", 0))
	run.health_pct = float(data.get("health_pct", 100.0))
	run.meter = float(data.get("meter", 0.0))
	run.seed_value = int(data.get("seed", 0))
	run.finished = bool(data.get("finished", false))
	var raw_results: Array = data.get("results", [])
	for r in raw_results:
		if r is Dictionary:
			run.results.append(_coerce_result(r))
	return run


## JSON round-trip coerces every integer literal to float (Godot JSON parses
## numbers losslessly but typelessly). Restore int fields so `results` compares
## equal before/after a save and downstream int math stays int.
static func _coerce_result(entry: Dictionary) -> Dictionary:
	var out := {}
	for key in entry.keys():
		var v: Variant = entry[key]
		if v is float and is_equal_approx(v, floorf(v)) and absf(v) < 9007199254740992.0:
			out[key] = int(v)
		else:
			out[key] = v
	return out
