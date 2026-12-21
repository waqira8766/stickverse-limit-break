extends SceneTree
## Headless unit tests for the W38 replay/determinism modules.
##   godot --headless -s scripts/core/replay_test.gd
##
## Same shape as scripts/core/core_test.gd so the suites fold into the wave
## runner unchanged. Pure logic: two synthetic battles step a deterministic
## counter function; the replay is recorded, saved, loaded back FROM DISK and
## verified, then one input frame is corrupted on disk and verify must flag
## the first checkpoint after the corruption. Checkpoint hashes are 63-bit
## values far above 2^53, so a clean disk verify passing proves the schema-2
## decimal-string wide-int encoding round-trips exactly.

const ReplayGd := preload("res://scripts/core/replay.gd")
const StateHashGd := preload("res://scripts/core/state_hash.gd")
const RngGd := preload("res://scripts/core/rng.gd")
const SimInputGd := preload("res://scripts/core/input_frame.gd")

const TICKS := 120
const INTERVAL := 30
const SEED := 0xBEEF
const CREATED_AT := 1766265600
const CLEAN_NAME := "w38_replay_test"
const CORRUPT_NAME := "w38_replay_corrupt"

var _failures := 0
var _count := 0


## Deterministic synthetic battle: two accumulators driven by the input
## frames plus a slow float drift, so checkpoint hashes exercise quantized
## floats, nested dicts and ints. No time reads, no randi/randf — a corrupted
## input frame MUST change the state from that tick on.
class CounterBattle extends RefCounted:
	var tick := 0
	var a := 0
	var b := 0
	var drift := 0.0

	func step(p1: Dictionary, p2: Dictionary) -> Dictionary:
		tick += 1
		a += int(p1.get("held", 0)) + int(p1.get("pressed", 0)) * 2 \
			+ int(roundf(float(p1.get("dirX", 0.0)) * 100.0))
		b += int(p2.get("held", 0)) * 3 + int(p2.get("pressed", 0)) \
			+ int(roundf(float(p2.get("dirY", 0.0)) * 50.0))
		drift += 0.33333
		return {
			"tick": tick,
			"p1": {"counter": a, "x": float(a) * 0.05, "health": 1000.0 - float(b) * 0.1},
			"p2": {"counter": b, "x": float(b) * -0.07, "health": 1000.0 - float(a) * 0.1},
			"meter": fmod(drift, 1.0),
		}

	func step_fn() -> Callable:
		return Callable(self, "step")


func _initialize() -> void:
	print("=== stickverse W38 replay tests ===")
	_test_state_hash_basics()
	_test_state_hash_key_order()
	_test_record_save_load_verify()
	_test_corrupt_frame_divergence()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _test_state_hash_basics() -> void:
	_check("hash is deterministic", StateHashGd.hash_fighter({"x": 1.5, "health": 1000}) == StateHashGd.hash_fighter({"x": 1.5, "health": 1000}))
	# 1e-4 quantization: closer than one quantum hashes equal, further differs.
	_check("floats within 1e-4 quantize together", StateHashGd.hash_fighter({"x": 1.234561}) == StateHashGd.hash_fighter({"x": 1.234562}))
	_check("floats beyond 1e-4 differ", StateHashGd.hash_fighter({"x": 1.234561}) != StateHashGd.hash_fighter({"x": 1.234661}))
	_check("-0.0 and 0.0 hash equal", StateHashGd.hash_fighter({"x": -0.0}) == StateHashGd.hash_fighter({"x": 0.0}))

	# Type tags: same printed value, different types, different hashes.
	var h_int := StateHashGd.hash_fighter({"v": 1})
	var h_float := StateHashGd.hash_fighter({"v": 1.0})
	var h_bool := StateHashGd.hash_fighter({"v": true})
	var h_str := StateHashGd.hash_fighter({"v": "1"})
	_check("int/float/bool/string never collide", h_int != h_float and h_float != h_bool and h_bool != h_str and h_int != h_str)

	# Domain separation: identical content, different domain tag.
	var d := {"tick": 3, "meter": 0.5}
	_check("battle and fighter domains differ", StateHashGd.hash_battle(d) != StateHashGd.hash_fighter(d))

	# Nested containers are canonical too.
	var nested_a := {"p1": {"x": 1.0, "y": 2.0}, "log": [1, 2, 3], "meter": 0.25}
	var nested_b := {"meter": 0.25, "log": [1, 2, 3], "p1": {"y": 2.0, "x": 1.0}}
	_check("nested containers order-independent", StateHashGd.hash_battle(nested_a) == StateHashGd.hash_battle(nested_b))


## THE stability assertion: identical states built with different key
## insertion orders must hash identically (GODOT dicts are insertion-ordered,
## so this is what catches accidental iteration-order hashing).
func _test_state_hash_key_order() -> void:
	var a := {"x": 1.5, "y": -2.25, "facing": 1, "state": "idle", "airborne": false, "combo_hits": 0}
	var b := {}
	b["airborne"] = false
	b["combo_hits"] = 0
	b["state"] = "idle"
	b["facing"] = 1
	b["y"] = -2.25
	b["x"] = 1.5
	var c := {}
	for key in ["state", "y", "airborne", "x", "combo_hits", "facing"]:
		c[key] = a[key]
	_check("hash stable across key insertion order", StateHashGd.hash_fighter(a) == StateHashGd.hash_fighter(b) and StateHashGd.hash_fighter(b) == StateHashGd.hash_fighter(c))
	_check("battle hash stable across key insertion order", StateHashGd.hash_battle(a) == StateHashGd.hash_battle(c))


func _test_record_save_load_verify() -> void:
	# Inputs come from the seeded Rng — never randf, same rule as the sim.
	var rng := RngGd.new("w38-replay")
	var p1_frames: Array = []
	var p2_frames: Array = []
	for i in TICKS:
		p1_frames.append(SimInputGd.make(rng.int_in(0, 256), rng.int_in(0, 256), rng.range(-1.0, 1.0), rng.range(-1.0, 1.0)))
		p2_frames.append(SimInputGd.make(rng.int_in(0, 256), rng.int_in(0, 256), rng.range(-1.0, 1.0), rng.range(-1.0, 1.0)))

	var replay := ReplayGd.new()
	replay.record(SEED, p1_frames, p2_frames, INTERVAL)
	replay.set_fighters("goku", "vegeta")
	replay.set_stage("celestial_torii")
	replay.set_created_at(CREATED_AT)

	# Recording battle: step the real counter sim, checkpoint every INTERVAL.
	var rec := CounterBattle.new()
	var recorded_hashes: Array = []
	for t in TICKS:
		var state: Dictionary = rec.step(p1_frames[t], p2_frames[t])
		if (t + 1) % INTERVAL == 0:
			replay.checkpoint(t + 1, state)
			recorded_hashes.append(StateHashGd.hash_battle(state))
	_check("recorded duration matches frames", replay.duration_ticks() == TICKS)
	_check("recorded a checkpoint per interval", replay.checkpoint_count() == TICKS / INTERVAL)

	var err := replay.save(CLEAN_NAME)
	_check("save returns OK", err == OK)

	# Playback battle: fresh sim, verify from the file that landed on disk.
	var loaded = ReplayGd.load(CLEAN_NAME)
	_check("load returns a Replay", loaded != null)
	if loaded == null:
		return
	_check("metadata round-trips", loaded.battle_seed() == SEED and loaded.duration_ticks() == TICKS and loaded.fighter_p1() == "goku" and loaded.fighter_p2() == "vegeta" and loaded.stage() == "celestial_torii" and loaded.created_at() == CREATED_AT and loaded.checkpoint_interval() == INTERVAL)
	# Exact int64 equality per checkpoint — impossible with the old float form.
	var cps_exact := loaded.checkpoint_count() == recorded_hashes.size()
	for i in loaded.checkpoint_count():
		var cp := loaded.checkpoint_at(i)
		cps_exact = cps_exact and int(cp[0]) == (i + 1) * INTERVAL and int(cp[1]) == int(recorded_hashes[i])
	_check("checkpoints round-trip exactly (int64 via decimal string)", cps_exact)

	var verify_sim := CounterBattle.new()
	var result: Dictionary = loaded.verify(verify_sim.step_fn())
	_check("clean replay verifies ok", bool(result.get("ok", false)) and int(result.get("first_divergence_tick", -2)) == -1)

	# Playback frames are bit-exact (dirX/dirY survive the JSON round trip
	# losslessly) and exhaust exactly at duration_ticks.
	loaded.rewind()
	var count := 0
	var first_p1 := {}
	var first_p2 := {}
	while true:
		var frames := loaded.next_frame()
		if frames.is_empty():
			break
		if count == 0:
			first_p1 = frames[0]
			first_p2 = frames[1]
		count += 1
	_check("next_frame yields exactly duration ticks", count == TICKS)
	_check("next_frame empty when exhausted", loaded.next_frame().is_empty())
	_check("frames round-trip losslessly", int(first_p1.get("held", -1)) == int((p1_frames[0] as Dictionary).get("held", -2)) and int(first_p1.get("pressed", -1)) == int((p1_frames[0] as Dictionary).get("pressed", -2)) and float(first_p1.get("dirX", 1.0)) == float((p1_frames[0] as Dictionary).get("dirX", 2.0)) and float(first_p2.get("dirY", 1.0)) == float((p2_frames[0] as Dictionary).get("dirY", 2.0)))


## Copy the saved replay, flip one held bit at tick 45 — between the
## checkpoints at 30 and 60 — and verify must flag the tick-60 checkpoint.
## The copy goes through JSON.stringify again, so the schema-2 decimal-string
## hashes survive untouched and only the input bit differs.
func _test_corrupt_frame_divergence() -> void:
	var src := FileAccess.open("user://replays/" + CLEAN_NAME + ".json", FileAccess.READ)
	if src == null:
		_check("saved replay readable for corruption", false)
		return
	var parsed: Variant = JSON.parse_string(src.get_as_text())
	src.close()
	if not (parsed is Dictionary):
		_check("saved replay parses for corruption", false)
		return
	var root: Dictionary = parsed
	var frames_block: Dictionary = root["frames"]
	var p1_list: Array = frames_block["p1"]
	var entry: Array = p1_list[44]  # 0-based index 44 == tick 45
	entry[0] = int(entry[0]) ^ 4  # toggle one held bit
	var dst := FileAccess.open("user://replays/" + CORRUPT_NAME + ".json", FileAccess.WRITE)
	if dst == null:
		_check("corrupt copy writable", false)
		return
	dst.store_string(JSON.stringify(root))
	dst.close()

	var corrupted = ReplayGd.load(CORRUPT_NAME)
	_check("corrupted replay loads", corrupted != null)
	if corrupted == null:
		return
	var bad_sim := CounterBattle.new()
	var bad: Dictionary = corrupted.verify(bad_sim.step_fn())
	_check("corrupted replay fails verify", not bool(bad.get("ok", true)))
	_check("divergence at first checkpoint after corruption (60)", int(bad.get("first_divergence_tick", -1)) == 60)
	_check("divergence reports differing hashes", int(bad.get("expected_hash", 0)) != int(bad.get("actual_hash", 1)))
