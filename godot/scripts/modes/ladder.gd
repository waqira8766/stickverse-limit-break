class_name Ladder
extends RefCounted
## Deterministic ladder builder over godot/data/roster_manifest.json.
##
## Ordering rules (see godot/docs/MODES.md):
## - arcade:    the 5 starters' universes in manifest "starters" order; within a
##              universe fighters ascend by (unlock_cost, id) so the most
##              expensive fighter is that universe's boss. 25 fights.
## - boss_rush: all 25 fighters ascending by (unlock_cost, id); the most
##              expensive entry is the final boss.
## - survival:  endless. Base order = same (unlock_cost, id) sort, repeated with
##              escalating difficulty; every 5th fight is a boss.
## - training:  single sparring entry.
##
## Stable-sort guarantee: comparisons tie-break on fighter id, so the same
## manifest always produces the same order.

const MANIFEST_PATH := "res://data/roster_manifest.json"
const STAGES_PATH := "res://data/stages.json"
const SURVIVAL_BLOCK := 5

var mode_id: String
var entries: Array[Dictionary] = [] # {id, name, universe, unlock_cost, boss}
var boss_ids: Dictionary = {} # id -> true
var _stage_by_universe: Dictionary = {}


## Build from raw manifest Dictionary (as parsed from roster_manifest.json).
static func build(p_mode_id: String, manifest: Dictionary) -> Ladder:
	var ladder := Ladder.new()
	ladder.mode_id = p_mode_id
	var fighters: Array = manifest.get("fighters", [])
	if fighters.is_empty():
		push_warning("Ladder.build: empty manifest — degrade to empty ladder")
		return ladder
	var sorted := _sorted_by_cost(fighters)
	match p_mode_id:
		"arcade":
			ladder._build_arcade(manifest.get("starters", []), sorted)
		"boss_rush":
			ladder._build_boss_rush(sorted)
		"survival":
			ladder._build_survival(sorted)
		_:
			ladder._build_training(sorted)
	return ladder


## Convenience: build from the shipped manifest on disk.
static func build_from_files(p_mode_id: String) -> Ladder:
	var manifest: Dictionary = {}
	if FileAccess.file_exists(MANIFEST_PATH):
		manifest = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH)) as Dictionary
	if manifest.is_empty():
		push_warning("Ladder.build_from_files: cannot read %s" % MANIFEST_PATH)
	return build(p_mode_id, manifest)


static func _sorted_by_cost(fighters: Array) -> Array[Dictionary]:
	# Stable deterministic sort: (unlock_cost asc, id asc). Array.sort_custom
	# is stable in Godot and the comparator fully orders elements.
	var list: Array[Dictionary] = []
	for f in fighters:
		if f is Dictionary and f.has("id"):
			list.append({
				"id": str(f["id"]),
				"name": str(f.get("name", f["id"])),
				"universe": str(f.get("universe", "")),
				"unlock_cost": int(f.get("unlockCost", 0)),
			})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["unlock_cost"] != b["unlock_cost"]:
			return a["unlock_cost"] < b["unlock_cost"]
		return a["id"] < b["id"])
	return list


func _build_arcade(starters: Array, sorted: Array[Dictionary]) -> void:
	# Universes in starter order; each universe's block is its fighters in
	# (cost, id) order — the block's last entry is that universe's boss.
	var seen_universes: Dictionary = {}
	for starter in starters:
		var sid := str(starter)
		var universe := ""
		for f in sorted:
			if f["id"] == sid:
				universe = f["universe"]
				break
		if universe == "" or seen_universes.has(universe):
			continue
		seen_universes[universe] = true
		var block: Array[Dictionary] = []
		for f in sorted:
			if f["universe"] == universe:
				block.append(f)
		for i in block.size():
			var e := block[i].duplicate()
			e["boss"] = i == block.size() - 1
			if e["boss"]:
				boss_ids[e["id"]] = true
			entries.append(e)


func _build_boss_rush(sorted: Array[Dictionary]) -> void:
	entries = sorted.duplicate(true)
	if not entries.is_empty():
		entries[entries.size() - 1]["boss"] = true
		boss_ids[entries[entries.size() - 1]["id"]] = true


func _build_survival(sorted: Array[Dictionary]) -> void:
	# Endless: base cycle repeated. Boss every SURVIVAL_BLOCK-th fight.
	for i in sorted.size():
		var e := sorted[i].duplicate()
		e["boss"] = (i + 1) % SURVIVAL_BLOCK == 0
		if e["boss"]:
			boss_ids[e["id"]] = true
		entries.append(e)


func _build_training(sorted: Array[Dictionary]) -> void:
	if not sorted.is_empty():
		var e := sorted[0].duplicate()
		e["boss"] = false
		entries.append(e)


## Opponent entry at index (0-based). Endless modes wrap by cycle.
## Returns {} past the end of a finite ladder.
func next_opponent(index: int) -> Dictionary:
	if entries.is_empty() or index < 0:
		return {}
	if index >= entries.size():
		if mode_id == "survival":
			return entries[index % entries.size()]
		return {}
	return entries[index]


## Total fights for finite modes; 0 for endless (survival).
func total() -> int:
	if mode_id == "survival":
		return 0
	return entries.size()


## Deterministic difficulty ramp for fight `index` (0-based).
## Non-survival: linear ramp clamped to difficulty_max.
## Survival: steps every SURVIVAL_BLOCK fights.
func difficulty_for(index: int, cfg: ModeConfig) -> float:
	if cfg == null:
		return 0.55
	if mode_id == "survival":
		var steps := floori(float(index) / float(SURVIVAL_BLOCK))
		return minf(cfg.difficulty_max, cfg.difficulty_start + cfg.survival_escalation_step * steps)
	var level := cfg.difficulty_start + cfg.difficulty_ramp * float(index)
	return minf(cfg.difficulty_max, level)


## Is the fight at `index` (opponent `id`) a boss fight? Id cross-checks the
## precomputed boss table; an unknown id falls back to index rules only.
func is_boss(index: int, id: String) -> bool:
	if mode_id == "survival":
		return (index + 1) % SURVIVAL_BLOCK == 0
	if index < 0 or index >= entries.size():
		return false
	var entry := entries[index]
	if id == "" or str(entry.get("id", "")) == id:
		return bool(entry.get("boss", false))
	return bool(entry.get("boss", false))


## Universe -> stage id mapping from stages.json (cached on first call).
func stage_for(universe: String) -> String:
	if _stage_by_universe.is_empty():
		_stage_by_universe = _load_stage_map()
	if _stage_by_universe.has(universe):
		return str(_stage_by_universe[universe])
	return "celestial-torii" # neutral fallback stage


static func _load_stage_map() -> Dictionary:
	var out: Dictionary = {}
	if not FileAccess.file_exists(STAGES_PATH):
		return out
	var raw = JSON.parse_string(FileAccess.get_file_as_string(STAGES_PATH))
	if raw is Array:
		for s in raw:
			if s is Dictionary and s.has("universe") and s.has("id"):
				out[str(s["universe"])] = str(s["id"])
	return out
