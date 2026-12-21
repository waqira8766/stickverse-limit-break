class_name Replay
extends RefCounted
## Match replay recorder / verifier — W38 determinism core.
##
## REPLAYS STORE INPUT ONLY (plus periodic state hashes), NEVER RENDERED STATE.
## A replay is the per-tick input frames for both players plus checkpoint state
## hashes captured by the sim; nothing derived from rendering, audio, camera,
## quality settings or wall-clock time is recorded or consulted. `created_at`
## is an opaque value SUPPLIED by the caller — the simulation never reads it.
##
## Frame storage is lossless and platform-stable: held/pressed bitfields as
## ints and dirX/dirY as their exact 64-bit double bit patterns (encoded via
## PackedByteArray). Quantizing analog axes for storage would feed the replay
## sim different values than the original consumed and cause false desyncs.
##
## SCHEMA 2 — WIDE-INT ENCODING: Godot's JSON parser returns a float64 for
## EVERY numeric literal, so any int64 above 2^53 loses its low bits on
## `JSON.parse_string` (checkpoint hashes did — disk verify false-diverged at
## the first checkpoint). Schema 2 therefore stores every value that can
## exceed 2^53 (checkpoint state hashes, dirX/dirY double bit patterns) as a
## DECIMAL STRING, which `String.to_int()` parses back exactly into an int64.
## Schema 1 files still load: their numeric hash/frame fields go through
## int(), which is exact only below 2^53 — a warning is pushed on load.
##
## Checkpoint semantics: `checkpoint(tick, state)` records hash_battle(state)
## after `tick` sim steps (1..duration). `verify` replays every frame through
## the caller's step function and compares hashes at those ticks.

const SCHEMA_VERSION := 2
const MIN_LOAD_SCHEMA := 1
const KIND := "stickverse-replay"
const DEFAULT_DIR := "user://replays"

const StateHashGd := preload("res://scripts/core/state_hash.gd")

var _seed: int = 0
var _duration: int = 0
var _checkpoint_interval: int = 1
# Per tick: [held: int, pressed: int, dir_x_bits: int, dir_y_bits: int].
var _p1: Array = []
var _p2: Array = []
# Per checkpoint: [tick: int, state_hash: int], sorted by tick.
var _checkpoints: Array = []
var _meta_fighter_p1 := ""
var _meta_fighter_p2 := ""
var _meta_stage := ""
var _meta_created_at: int = 0
var _cursor: int = 0


# ------------------------------------------------------------------ recording

## Bulk-capture the match inputs. Frames are SimInput-shaped Dictionaries
## { "held": int, "pressed": int, "dirX": float, "dirY": float }.
## Checkpoints are added afterwards via checkpoint() as the match simulates.
func record(battle_seed: int, p1_frames: Array, p2_frames: Array, checkpoint_interval: int) -> void:
	_seed = battle_seed
	_checkpoint_interval = maxi(1, checkpoint_interval)
	_p1 = []
	_p2 = []
	_checkpoints = []
	_cursor = 0
	var n := mini(p1_frames.size(), p2_frames.size())
	if p1_frames.size() != p2_frames.size():
		push_error("Replay.record: p1/p2 frame counts differ (%d vs %d) — recording %d"
			% [p1_frames.size(), p2_frames.size(), n])
	for i in n:
		_p1.append(_compact_frame(p1_frames[i]))
		_p2.append(_compact_frame(p2_frames[i]))
	_duration = n


## Record the battle state hash after `tick` steps (1..duration_ticks()).
## Called by the recorder as the match simulates, every checkpoint_interval.
func checkpoint(tick: int, battle_state: Dictionary) -> void:
	checkpoint_hash(tick, StateHashGd.hash_battle(battle_state))


## Same, for a hash computed elsewhere (e.g. by a battle wrapper).
func checkpoint_hash(tick: int, state_hash: int) -> void:
	if tick < 1 or tick > _duration:
		push_error("Replay.checkpoint: tick %d outside 1..%d" % [tick, _duration])
		return
	_checkpoints.append([tick, state_hash])
	_checkpoints.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))


# ------------------------------------------------------------------ playback

## Frames for the next tick as [p1, p2]; advances the cursor. Empty array when
## the replay is exhausted.
func next_frame() -> Array[Dictionary]:
	if _cursor >= _duration:
		var exhausted: Array[Dictionary] = []
		return exhausted
	var f1 := _expand_frame(_p1[_cursor])
	var f2 := _expand_frame(_p2[_cursor])
	_cursor += 1
	var out: Array[Dictionary] = [f1, f2]
	return out


## Replay from the start (verify does this itself).
func rewind() -> void:
	_cursor = 0


## step_fn(p1_frame: Dictionary, p2_frame: Dictionary) -> Dictionary must
## advance the caller's battle by exactly one tick and return the new battle
## state Dictionary. State hashes are compared at every recorded checkpoint.
## Returns { "ok": bool, "first_divergence_tick": int, "expected_hash": int,
## "actual_hash": int }; tick is -1 when no divergence was found.
func verify(step_fn: Callable) -> Dictionary:
	rewind()
	var cp_index := 0
	var tick := 0
	var expected := 0
	while tick < _duration:
		var frames := next_frame()
		var state: Variant = step_fn.call(frames[0], frames[1])
		tick += 1
		if not (state is Dictionary):
			push_error("Replay.verify: step_fn must return a battle state Dictionary")
			return {"ok": false, "first_divergence_tick": tick, "expected_hash": expected, "actual_hash": 0}
		if cp_index < _checkpoints.size() and tick == int(_checkpoints[cp_index][0]):
			expected = int(_checkpoints[cp_index][1])
			var actual := StateHashGd.hash_battle(state)
			if actual != expected:
				return {"ok": false, "first_divergence_tick": tick, "expected_hash": expected, "actual_hash": actual}
			cp_index += 1
	if cp_index < _checkpoints.size():
		# Only possible with a hand-edited file: checkpoints past the frames.
		return {"ok": false, "first_divergence_tick": int(_checkpoints[cp_index][0]),
			"expected_hash": int(_checkpoints[cp_index][1]), "actual_hash": 0}
	return {"ok": true, "first_divergence_tick": -1, "expected_hash": expected, "actual_hash": expected}


# ------------------------------------------------------------------ metadata

func set_fighters(fighter_p1: String, fighter_p2: String) -> void:
	_meta_fighter_p1 = fighter_p1
	_meta_fighter_p2 = fighter_p2


func set_stage(stage: String) -> void:
	_meta_stage = stage


## Opaque value supplied by the caller (e.g. a unix timestamp). Stored
## as-is in the file; never read inside the simulation.
func set_created_at(value: int) -> void:
	_meta_created_at = value


func battle_seed() -> int:
	return _seed


func duration_ticks() -> int:
	return _duration


func checkpoint_interval() -> int:
	return _checkpoint_interval


func checkpoint_count() -> int:
	return _checkpoints.size()


## Stored checkpoint as [tick, hash] (sorted by tick), or [] when out of range.
## Lets callers assert hash exactness after a disk round-trip.
func checkpoint_at(index: int) -> Array:
	if index < 0 or index >= _checkpoints.size():
		return []
	return [_checkpoints[index][0], _checkpoints[index][1]]


func fighter_p1() -> String:
	return _meta_fighter_p1


func fighter_p2() -> String:
	return _meta_fighter_p2


func stage() -> String:
	return _meta_stage


func created_at() -> int:
	return _meta_created_at


# ------------------------------------------------------------------ save/load

## Accepts a bare name ("vs_vegeta"), "name.json", or a full user:// path.
## Bare names land in user://replays/<name>.json. Returns OK or an Error.
func save(path: String) -> int:
	var full := _resolve_path(path)
	if full.is_empty():
		return ERR_INVALID_PARAMETER
	var err := DirAccess.make_dir_recursive_absolute(full.get_base_dir())
	if err != OK and err != ERR_ALREADY_EXISTS:
		return err
	var f := FileAccess.open(full, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	var payload := {
		"kind": KIND,
		"schema": SCHEMA_VERSION,
		"meta": {
			"fighter_p1": _meta_fighter_p1,
			"fighter_p2": _meta_fighter_p2,
			"stage": _meta_stage,
			# NOTE: seed is a plain JSON number; callers must keep it below
			# 2^53 (project seeds are 32-bit) or it loses precision on load.
			"seed": _seed,
			"duration_ticks": _duration,
			"checkpoint_interval": _checkpoint_interval,
			"created_at": _meta_created_at,
		},
		"frames": {"p1": _encode_frames(_p1), "p2": _encode_frames(_p2)},
		"checkpoints": _encode_checkpoints(_checkpoints),
	}
	f.store_string(JSON.stringify(payload))
	f.close()
	return OK


@warning_ignore("shadowed_global_identifier")
static func load(path: String) -> Replay:
	var full := _resolve_path(path)
	if not FileAccess.file_exists(full):
		push_error("Replay.load: missing file " + full)
		return null
	var f := FileAccess.open(full, FileAccess.READ)
	if f == null:
		push_error("Replay.load: cannot open " + full)
		return null
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("Replay.load: file is not a JSON object: " + full)
		return null
	var root: Dictionary = parsed
	if str(root.get("kind", "")) != KIND:
		push_error("Replay.load: not a stickverse replay: " + full)
		return null
	var schema := int(root.get("schema", 0))
	if schema < MIN_LOAD_SCHEMA or schema > SCHEMA_VERSION:
		push_error("Replay.load: unsupported schema %d (want %d..%d)" % [schema, MIN_LOAD_SCHEMA, SCHEMA_VERSION])
		return null
	if schema < SCHEMA_VERSION:
		push_warning("Replay.load: schema %d replay — hashes/frame bits were stored as JSON floats and may be inexact above 2^53; re-save to upgrade" % schema)
	var meta: Dictionary = root.get("meta", {})
	var frames: Dictionary = root.get("frames", {})
	var replay := Replay.new()
	replay._seed = int(meta.get("seed", 0))
	replay._checkpoint_interval = maxi(1, int(meta.get("checkpoint_interval", 1)))
	replay._meta_fighter_p1 = str(meta.get("fighter_p1", ""))
	replay._meta_fighter_p2 = str(meta.get("fighter_p2", ""))
	replay._meta_stage = str(meta.get("stage", ""))
	replay._meta_created_at = int(meta.get("created_at", 0))
	replay._p1 = _coerce_frame_list(frames.get("p1", []))
	replay._p2 = _coerce_frame_list(frames.get("p2", []))
	# Frames are authoritative for duration; a mismatched header value loses.
	replay._duration = mini(replay._p1.size(), replay._p2.size())
	replay._checkpoints = []
	var cps: Array = root.get("checkpoints", [])
	for cp in cps:
		if cp is Array and (cp as Array).size() == 2:
			var tick := int(cp[0])
			if tick >= 1 and tick <= replay._duration:
				replay._checkpoints.append([tick, _int_from_json(cp[1], "checkpoint hash")])
		else:
			push_error("Replay.load: bad checkpoint entry (ignored)")
	replay.rewind()
	return replay


# ------------------------------------------------------------------ internals

## bare name | name.json | full path -> resolvable path ending in .json
static func _resolve_path(path: String) -> String:
	var p := path.strip_edges()
	if p.is_empty():
		push_error("Replay: empty path")
		return ""
	if not (p.begins_with("user://") or p.begins_with("res://") or p.is_absolute_path()):
		p = DEFAULT_DIR + "/" + p
	if p.get_extension() != "json":
		p += ".json"
	return p


static func _compact_frame(frame: Variant) -> Array:
	if not (frame is Dictionary):
		push_error("Replay: frame is not a Dictionary — recorded as neutral")
		return [0, 0, _float_bits(0.0), _float_bits(0.0)]
	var f: Dictionary = frame
	return [
		int(f.get("held", 0)),
		int(f.get("pressed", 0)),
		_float_bits(float(f.get("dirX", 0.0))),
		_float_bits(float(f.get("dirY", 0.0))),
	]


static func _expand_frame(compact: Array) -> Dictionary:
	return {
		"held": int(compact[0]),
		"pressed": int(compact[1]),
		"dirX": _bits_float(int(compact[2])),
		"dirY": _bits_float(int(compact[3])),
	}


## Exact double bit pattern as a signed int64 — lossless through JSON.
static func _float_bits(v: float) -> int:
	var buf := PackedByteArray()
	buf.resize(8)
	buf.encode_double(0, v)
	return buf.decode_s64(0)


static func _bits_float(bits: int) -> float:
	var buf := PackedByteArray()
	buf.resize(8)
	buf.encode_s64(0, bits)
	return buf.decode_double(0)


static func _coerce_frame_list(list: Variant) -> Array:
	var out: Array = []
	if not (list is Array):
		push_error("Replay.load: frame list is not an Array")
		return out
	for entry in list:
		var compact := [0, 0, 0, 0]
		if entry is Array and (entry as Array).size() >= 4:
			compact[0] = int(entry[0])
			compact[1] = int(entry[1])
			compact[2] = _int_from_json(entry[2], "dirX bits")
			compact[3] = _int_from_json(entry[3], "dirY bits")
		else:
			push_error("Replay.load: bad frame entry — neutral frame substituted")
		out.append(compact)
	return out


# ------------------------------------------------------ wide-int JSON coding

## Schema 2 disk encoding: in-memory frames are [held, pressed, dirX_bits,
## dirY_bits]; the double bit patterns go out as decimal strings.
static func _encode_frames(frames: Array) -> Array:
	var out: Array = []
	for frame in frames:
		var f: Array = frame
		out.append([int(f[0]), int(f[1]), str(int(f[2])), str(int(f[3]))])
	return out


## Checkpoints go out as [tick, "<hash>"] — hashes are 63-bit values, far
## above the float64 exact-integer range.
static func _encode_checkpoints(checkpoints: Array) -> Array:
	var out: Array = []
	for cp in checkpoints:
		out.append([int(cp[0]), str(int(cp[1]))])
	return out


## Exact int64 from parsed JSON. Schema 2 stores wide ints as decimal strings
## because JSON.parse_string returns float64 for EVERY numeric literal and
## silently drops bits above 2^53. String values must be in canonical decimal
## form (str(int) round-trip), else the entry is corrupt -> 0 + error. Numeric
## values (schema 1) go through int(); exact only below 2^53 — the schema-1
## warning on load covers the loss.
static func _int_from_json(value: Variant, context: String) -> int:
	if value is String:
		var parsed := (value as String).to_int()
		if str(parsed) != value:
			push_error("Replay.load: bad decimal int '%s' in %s — using 0" % [value, context])
			return 0
		return parsed
	return int(value)
