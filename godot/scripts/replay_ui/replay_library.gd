class_name ReplayLibrary
extends RefCounted
## Replay listing / metadata model for the replay browser — W60 replay UI.
##
## The listing reads `user://replays/*.json` DIRECTLY against the documented
## schema (see godot/docs/REPLAY_UI.md) so it works even if W38's core module
## is absent, and so scanning a directory never materializes full frame data.
## W38's `Replay` is used on demand — for play and verify — through
## `replay_script()`, which returns null when the core module is missing.
##
## Verify state ("hash status") is per-session, in memory: a replay is
## UNVERIFIED until someone runs `verify()` against a sim stepper.

const REPLAY_SCRIPT_PATH := "res://scripts/core/replay.gd"
const DIR_PATH := "user://replays"

const STATUS_UNVERIFIED := "unverified"
const STATUS_CLEAN := "clean"
const STATUS_DIVERGED := "diverged"
const STATUS_INVALID := "invalid"

signal library_changed

var entries: Array = []  # of Entry, sorted per sort_mode
var sort_mode := "date"  # "date" | "name"


## W38's Replay script, or null when the determinism core is not shipped.
static func replay_script() -> GDScript:
	if ResourceLoader.exists(REPLAY_SCRIPT_PATH):
		var script: Variant = load(REPLAY_SCRIPT_PATH)
		if script is GDScript:
			return script
	return null


# ------------------------------------------------------------------ metadata

class Entry:
	extends RefCounted
	## One replay file's metadata + in-memory verify status.

	var path := ""
	var fighter_p1 := ""
	var fighter_p2 := ""
	var stage := ""
	var seed := 0
	var duration_ticks := 0
	var checkpoint_interval := 1
	var created_at := 0
	var checkpoint_count := 0
	var frame_count := 0
	var schema := 0
	var valid := true
	var parse_error := ""
	var status := ReplayLibrary.STATUS_UNVERIFIED
	var first_divergence_tick := -1

	## "Goku vs Vegeta · CRATER OF BROKEN LIMITS"
	func title() -> String:
		var left := fighter_p1 if not fighter_p1.is_empty() else "P1"
		var right := fighter_p2 if not fighter_p2.is_empty() else "P2"
		var stage_label := stage if not stage.is_empty() else "???"
		return "%s vs %s · %s" % [left, right, stage_label.to_upper()]

	## "0:42 · seed 0BEEF"
	func detail() -> String:
		return "%s · seed %X" % [ReplayLibrary.format_duration(duration_ticks), seed]

	func date_label() -> String:
		if created_at <= 0:
			return "UNKNOWN DATE"
		var t := Time.get_datetime_dict_from_unix_time(created_at)
		return "%04d-%02d-%02d %02d:%02d" % [
			t.get("year", 0), t.get("month", 0), t.get("day", 0),
			t.get("hour", 0), t.get("minute", 0),
		]

	## Short colorable status token for the row.
	func status_label() -> String:
		match status:
			ReplayLibrary.STATUS_CLEAN:
				return "OK"
			ReplayLibrary.STATUS_DIVERGED:
				return "DIVERGED @%d" % first_divergence_tick
			ReplayLibrary.STATUS_INVALID:
				return "INVALID"
			_:
				return "UNVERIFIED"

	func duration_seconds() -> float:
		return float(duration_ticks) / 60.0


static func format_duration(ticks: int) -> String:
	var total_seconds := ticks / 60
	return "%d:%02d" % [total_seconds / 60, total_seconds % 60]


## Parse one replay file's text into an Entry. Never throws: a malformed file
## yields a valid=false Entry so the browser can show it as INVALID instead of
## silently hiding user data.
static func parse(path: String, text: String) -> Entry:
	var entry := Entry.new()
	entry.path = path
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		entry.valid = false
		entry.parse_error = "not JSON"
		entry.status = STATUS_INVALID
		return entry
	var root: Dictionary = parsed
	if str(root.get("kind", "")) != "stickverse-replay":
		entry.valid = false
		entry.parse_error = "not a stickverse replay"
		entry.status = STATUS_INVALID
		return entry
	entry.schema = int(root.get("schema", 0))
	if entry.schema < 1 or entry.schema > 2:
		entry.valid = false
		entry.parse_error = "schema %d" % entry.schema
		entry.status = STATUS_INVALID
		return entry
	var meta: Dictionary = root.get("meta", {})
	entry.fighter_p1 = str(meta.get("fighter_p1", ""))
	entry.fighter_p2 = str(meta.get("fighter_p2", ""))
	entry.stage = str(meta.get("stage", ""))
	entry.seed = int(meta.get("seed", 0))
	entry.duration_ticks = int(meta.get("duration_ticks", 0))
	entry.checkpoint_interval = maxi(1, int(meta.get("checkpoint_interval", 1)))
	entry.created_at = int(meta.get("created_at", 0))
	var frames: Dictionary = root.get("frames", {})
	var p1: Array = frames.get("p1", []) if frames.get("p1", []) is Array else []
	var p2: Array = frames.get("p2", []) if frames.get("p2", []) is Array else []
	# Frames are authoritative for duration (mirrors Replay.load).
	entry.frame_count = mini(p1.size(), p2.size())
	entry.duration_ticks = entry.frame_count
	var cps: Array = root.get("checkpoints", [])
	for cp in cps:
		if cp is Array and (cp as Array).size() == 2:
			entry.checkpoint_count += 1
	return entry


# -------------------------------------------------------------------- listing

## Rescan the replay directory. Returns the number of entries (valid or not).
func refresh() -> int:
	entries = []
	DirAccess.make_dir_recursive_absolute(DIR_PATH)
	var dir := DirAccess.open(DIR_PATH)
	if dir == null:
		push_warning("ReplayLibrary: cannot open %s (%d)" % [DIR_PATH, DirAccess.get_open_error()])
		apply_sort()
		return 0
	for file in dir.get_files():
		if not file.ends_with(".json"):
			continue
		var full := DIR_PATH + "/" + file
		var f := FileAccess.open(full, FileAccess.READ)
		if f == null:
			continue
		var text := f.get_as_text()
		f.close()
		entries.append(parse(full, text))
	apply_sort()
	return entries.size()


func apply_sort() -> void:
	if sort_mode == "name":
		entries.sort_custom(func(a: Entry, b: Entry) -> bool:
			return a.title().naturalnocasecmp_to(b.title()) < 0)
	else:
		# Newest first; ties break on path for a stable order.
		entries.sort_custom(func(a: Entry, b: Entry) -> bool:
			if a.created_at != b.created_at:
				return a.created_at > b.created_at
			return a.path < b.path)
	library_changed.emit()


func entry_at(index: int) -> Entry:
	if index < 0 or index >= entries.size():
		return null
	return entries[index]


func find(path: String) -> Entry:
	for entry in entries:
		if entry.path == path:
			return entry
	return null


# --------------------------------------------------------------- file actions

## Materialize W38's Replay for playback/verification, or null.
func load_replay(path: String) -> Replay:
	var script := replay_script()
	if script == null:
		push_error("ReplayLibrary: determinism core missing — cannot load " + path)
		return null
	return script.call("load", path) as Replay


## Run W38's verify with the caller-supplied stepper
## (step_fn(p1: Dictionary, p2: Dictionary) -> Dictionary battle state).
## Updates the entry's in-memory hash status.
##
## KNOWN CORE ISSUE (W38): Godot's JSON parser returns floats for int64
## literals above 2^53, so checkpoint hashes round-tripped through
## `Replay.load` lose precision and disk verify can flag a false divergence
## at the first checkpoint. W38's own `replay_test.gd` already fails on this.
## Until the core stores hashes split (hi/lo 32-bit or string), prefer
## `verify_replay()` on the in-memory recording.
func verify(path: String, step_fn: Callable) -> Dictionary:
	var entry := find(path)
	if entry == null:
		return {"ok": false, "first_divergence_tick": -1, "error": "unknown entry"}
	var replay := load_replay(path)
	if replay == null:
		entry.status = STATUS_INVALID
		return {"ok": false, "first_divergence_tick": -1, "error": "replay core unavailable"}
	return verify_replay(replay, step_fn, entry)


## Verify an already-materialized (e.g. just-recorded) Replay — no disk
## round-trip, so checkpoint hashes are exact. `entry` optionally receives
## the status update; pass the library Entry for a fresh recording.
func verify_replay(replay: Replay, step_fn: Callable, entry: Entry = null) -> Dictionary:
	var result: Dictionary = replay.verify(step_fn)
	var ok := bool(result.get("ok", false))
	if entry != null:
		entry.status = STATUS_CLEAN if ok else STATUS_DIVERGED
		entry.first_divergence_tick = -1 if ok else int(result.get("first_divergence_tick", -1))
	return result


## Bare name or name.json; returns the new path ("" on failure).
func rename_entry(path: String, new_name: String) -> String:
	var clean := new_name.strip_edges().trim_suffix(".json").strip_edges()
	if clean.is_empty():
		return ""
	clean = clean.replace("/", "_").replace("\\", "_")
	var target := DIR_PATH + "/" + clean + ".json"
	if target == path:
		return path
	if FileAccess.file_exists(target):
		return ""
	var err := DirAccess.rename_absolute(path, target)
	if err != OK:
		return ""
	refresh()
	return target


## Removes the file. The browser supplies the confirm dialog; this is the
## irreversibly-destructive seam.
func delete_entry(path: String) -> bool:
	var err := DirAccess.remove_absolute(path)
	refresh()
	return err == OK
