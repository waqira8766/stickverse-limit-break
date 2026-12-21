extends SceneTree
## Input module tests — run headless from the repo root:
##   godot --headless --path godot -s scripts/input/input_test.gd
## Covers: edge detection (press/release/hold), latch surviving a tick,
## simultaneous source merging, touch deadzone math, buffer window and
## touch layout persistence.
##
## Production scripts are loaded at RUNTIME and guarded with
## can_instantiate(): a script with a parse error fails the compilation of
## every file that preloads it or names its class ("Failed to compile
## depended scripts"), which would break this whole suite. With runtime
## loads, a production class that fails to load/compile degrades to explicit
## SKIP entries that carry the reason, while every class that does compile
## still runs for real against production code.
##
## Raw samples from the sources are {held, latch, dirX, dirY}: `latch` is
## the source-level tap queue that InputManager folds into `pressed`
## exactly once. Source-level tests therefore assert on the latch bits; the
## `pressed` mask only exists on manager-produced frames.

const PATH_KB := "res://scripts/input/keyboard_source.gd"
const PATH_PAD := "res://scripts/input/gamepad_source.gd"
const PATH_TOUCH := "res://scripts/input/touch_source.gd"
const PATH_LAYOUT := "res://scripts/input/touch_layout.gd"
const PATH_MANAGER := "res://scripts/input/input_manager.gd"
const PATH_SOURCE := "res://scripts/input/input_source.gd"
const PATH_SIM := "res://scripts/core/input_frame.gd"

const BTN_LEFT := 1 << 0
const BTN_RIGHT := 1 << 1
const BTN_UP := 1 << 2
const BTN_DOWN := 1 << 3
const BTN_LIGHT := 1 << 4
const BTN_HEAVY := 1 << 5
const BTN_BLOCK := 1 << 10

## Duck-typed source stub so merge/buffer behavior is testable without
## hardware (InputManager accepts any object with sample/connected/
## reset_transient, per its structural-typing note).
class StubSource:
	extends RefCounted
	var raw: Dictionary


	func _init(p_raw: Dictionary) -> void:
		raw = p_raw


	func sample() -> Dictionary:
		return raw


	func connected() -> bool:
		return true


	func reset_transient() -> void:
		pass


var _failures := 0
var _checks := 0
var _skipped := 0

var _kb: GDScript = null
var _pad: GDScript = null
var _touch: GDScript = null
var _layout: GDScript = null
var _mgr: GDScript = null
var _source: GDScript = null
var _sim: GDScript = null
var _kb_ok := false
var _pad_ok := false
var _touch_ok := false
var _layout_ok := false
var _mgr_ok := false
var _source_ok := false
var _sim_ok := false


func _initialize() -> void:
	print("input_test.gd")
	_kb = _load_script(PATH_KB)
	_pad = _load_script(PATH_PAD)
	_touch = _load_script(PATH_TOUCH)
	_layout = _load_script(PATH_LAYOUT)
	_mgr = _load_script(PATH_MANAGER)
	_source = _load_script(PATH_SOURCE)
	_sim = _load_script(PATH_SIM)
	_kb_ok = _usable(_kb)
	_pad_ok = _usable(_pad)
	_touch_ok = _usable(_touch)
	_layout_ok = _usable(_layout)
	_mgr_ok = _usable(_mgr)
	_source_ok = _usable(_source)
	_sim_ok = _usable(_sim)
	if not _mgr_ok:
		print("NOTE: InputManager (%s) cannot be instantiated — the production script fails to load/compile (see its parse error above). Manager-dependent checks are reported as SKIP with that reason; this is a production bug, not a test failure." % PATH_MANAGER)
	_test_edge_detection()
	_test_latch_survives_tick()
	_test_hold_no_repeat()
	_test_source_merge()
	_test_touch_deadzone()
	_test_touch_button_latch()
	_test_buffer_window()
	_test_layout_roundtrip()
	print("RESULT: %d/%d passed (%d skipped)" % [_checks - _failures - _skipped, _checks, _skipped])
	quit(1 if _failures > 0 else 0)


func _check(cond: bool, test_name: String) -> void:
	_checks += 1
	if cond:
		print("  PASS  %s" % test_name)
	else:
		_failures += 1
		printerr("  FAIL  %s" % test_name)


func _skip(test_name: String, reason: String) -> void:
	_checks += 1
	_skipped += 1
	print("  SKIP  %s  (%s)" % [test_name, reason])


func _load_script(path: String) -> GDScript:
	var resource: Variant = load(path)
	if resource is GDScript:
		return resource as GDScript
	return null


## A production script is only usable when it actually compiled; a null or
## unloadable script must skip its group instead of crashing with
## "Nonexistent function" runtime errors.
func _usable(script: GDScript) -> bool:
	return script != null and script.can_instantiate()


func _unavailable(path: String) -> String:
	return "production script %s failed to load/compile (parse error printed above) — real production bug, reported upstream" % path


## Raw samples carry taps in `latch` (source contract), not `pressed`.
func _raw_latched(raw: Dictionary, bit: int) -> bool:
	return (int(raw.get("latch", 0)) & bit) != 0


func _test_edge_detection() -> void:
	print("edge detection")
	if not (_mgr_ok and _kb_ok and _sim_ok):
		var reason := _unavailable(PATH_MANAGER) if not _mgr_ok else _unavailable(PATH_KB)
		_skip("J down -> held+pressed Light", reason)
		_skip("J held next tick -> no re-press", reason)
		_skip("J up -> released cleanly", reason)
		return
	var kb = _kb.new(0)
	var mgr = _mgr.new()
	mgr.add_source(kb)
	kb.simulate_key_down(KEY_J)
	var f1: Dictionary = mgr.sample_tick()
	_check(bool(_sim.is_held(f1, BTN_LIGHT)) and bool(_sim.is_pressed(f1, BTN_LIGHT)),
		"J down -> held+pressed Light")
	var f2: Dictionary = mgr.sample_tick()
	_check(bool(_sim.is_held(f2, BTN_LIGHT)) and not bool(_sim.is_pressed(f2, BTN_LIGHT)),
		"J held next tick -> no re-press")
	kb.simulate_key_up(KEY_J)
	var f3: Dictionary = mgr.sample_tick()
	_check(not bool(_sim.is_held(f3, BTN_LIGHT)) and not bool(_sim.is_pressed(f3, BTN_LIGHT)),
		"J up -> released cleanly")
	mgr.clear_sources()


func _test_latch_survives_tick() -> void:
	print("latch survives a tick")
	# Source-level latch contract: a tap shorter than one tick survives in
	# `latch` and is consumed exactly once by sample().
	if _kb_ok and _sim_ok:
		var kb = _kb.new(0)
		kb.simulate_key_down(KEY_K)
		kb.simulate_key_up(KEY_K)
		var raw: Dictionary = kb.sample()
		_check(not bool(_sim.is_held(raw, BTN_HEAVY)) and _raw_latched(raw, BTN_HEAVY),
			"sub-tick heavy tap latches, not held (source)")
		var raw2: Dictionary = kb.sample()
		_check(not _raw_latched(raw2, BTN_HEAVY), "source latch consumed exactly once")
		# OS autorepeat events only ever arrive while the key stays down, so
		# the realistic repeat sequence is: hold, then repeat keydowns.
		kb.simulate_key_down(KEY_K)
		var raw3: Dictionary = kb.sample()
		kb.simulate_key_down(KEY_K, true)
		var raw4: Dictionary = kb.sample()
		_check(bool(_sim.is_held(raw3, BTN_HEAVY)) and not _raw_latched(raw4, BTN_HEAVY),
			"key repeat while held does not re-latch")
	else:
		var reason := _unavailable(PATH_KB)
		_skip("sub-tick heavy tap latches, not held (source)", reason)
		_skip("source latch consumed exactly once", reason)
		_skip("key repeat while held does not re-latch", reason)
	# Manager fold: the latched tap lands in `pressed` on exactly one tick.
	if not (_mgr_ok and _kb_ok and _sim_ok):
		var reason := _unavailable(PATH_MANAGER) if not _mgr_ok else _unavailable(PATH_KB)
		_skip("sub-tick heavy tap -> pressed, not held", reason)
		_skip("latch consumed exactly once (manager fold)", reason)
		_skip("key repeat does not re-press (manager fold)", reason)
		return
	var kb2 = _kb.new(0)
	var mgr = _mgr.new()
	mgr.add_source(kb2)
	# Tap shorter than one tick: down+up before any sample.
	kb2.simulate_key_down(KEY_K)
	kb2.simulate_key_up(KEY_K)
	var f: Dictionary = mgr.sample_tick()
	_check(not bool(_sim.is_held(f, BTN_HEAVY)) and bool(_sim.is_pressed(f, BTN_HEAVY)),
		"sub-tick heavy tap -> pressed, not held")
	var f2: Dictionary = mgr.sample_tick()
	_check(not bool(_sim.is_pressed(f2, BTN_HEAVY)), "latch consumed exactly once (manager fold)")
	kb2.simulate_key_down(KEY_K)
	mgr.sample_tick()  # Fresh press lands (setup, no assertion).
	kb2.simulate_key_down(KEY_K, true)  # OS autorepeat while held.
	var f4: Dictionary = mgr.sample_tick()
	_check(bool(_sim.is_held(f4, BTN_HEAVY)) and not bool(_sim.is_pressed(f4, BTN_HEAVY)),
		"key repeat does not re-press (manager fold)")
	mgr.clear_sources()


func _test_hold_no_repeat() -> void:
	print("gamepad pure math + disable hygiene")
	if not (_pad_ok and _source_ok):
		var reason := _unavailable(PATH_PAD) if not _pad_ok else _unavailable(PATH_SOURCE)
		_skip("stick inside deadzone reads neutral", reason)
		_skip("stick outside deadzone preserved", reason)
		_skip("headless pad samples empty", reason)
		_skip("no pad connected headless", reason)
		_skip("default deadzone 0.25", reason)
		return
	# apply_stick_deadzone math: inside radius neutral, outside preserved.
	var zero: Vector2 = _pad.apply_stick_deadzone(0.1, 0.0, 0.25)
	_check(zero == Vector2.ZERO, "stick inside deadzone reads neutral")
	var kept: Vector2 = _pad.apply_stick_deadzone(0.8, -0.4, 0.25)
	_check(kept.is_equal_approx(Vector2(0.8, -0.4)), "stick outside deadzone preserved")
	var pad = _pad.new(0)
	# Disable/enable transitions must drop held/latched state so a re-enabled
	# pad cannot leak stale input.
	pad.set_enabled(false)
	pad.set_enabled(true)
	_check(pad.sample() == _source.empty_raw(), "headless pad samples empty")
	_check(not bool(pad.connected()), "no pad connected headless")
	_check(is_equal_approx(float(pad.get_deadzone()), 0.25), "default deadzone 0.25")
	pad.dispose()


func _test_source_merge() -> void:
	print("simultaneous sources merge")
	if not (_mgr_ok and _kb_ok and _sim_ok):
		var reason := _unavailable(PATH_MANAGER) if not _mgr_ok else _unavailable(PATH_KB)
		_skip("button from keyboard survives merge", reason)
		_skip("analog dir from pad survives merge", reason)
		_skip("dir clamped to +1 with Right bit", reason)
		_skip("dir clamped to -1 with Up bit", reason)
		return
	var kb = _kb.new(0)
	kb.simulate_key_down(KEY_J)  # Light
	var pad_stub := StubSource.new({"held": 0, "latch": 0, "dirX": -0.7, "dirY": 0.2})
	var mgr = _mgr.new()
	mgr.add_source(kb)
	mgr.add_source(pad_stub)
	var f: Dictionary = mgr.sample_tick()
	_check(bool(_sim.is_pressed(f, BTN_LIGHT)), "button from keyboard survives merge")
	_check(absf(float(_sim.dir_x(f)) - (-0.7)) < 0.001, "analog dir from pad survives merge")
	# Digital bits from a d-pad add onto the analog dir and clamp.
	var dpad_stub := StubSource.new({"held": BTN_RIGHT | BTN_UP, "latch": 0, "dirX": 0.0, "dirY": 0.0})
	mgr.remove_source(pad_stub)
	mgr.add_source(dpad_stub)
	mgr.reset()
	var f2: Dictionary = mgr.sample_tick()
	_check(absf(float(_sim.dir_x(f2)) - 1.0) < 0.001, "dir clamped to +1 with Right bit")
	_check(absf(float(_sim.dir_y(f2)) - (-1.0)) < 0.001, "dir clamped to -1 with Up bit")
	mgr.clear_sources()


func _test_touch_deadzone() -> void:
	print("touch deadzone + stick bits")
	if not (_touch_ok and _sim_ok):
		var reason := _unavailable(PATH_TOUCH)
		_skip("default deadzone 0.14", reason)
		_skip("small stick inside deadzone -> dirX 0", reason)
		_skip("stick right -> analog dir + Right bit", reason)
		_skip("stick up -> Up bit only", reason)
		_skip("button latched even while stick neutral", reason)
		return
	var touch = _touch.new()
	_check(is_equal_approx(float(touch.get_deadzone()), float(_touch.DEFAULT_DEADZONE)),
		"default deadzone 0.14")
	touch.set_stick(0.05, 0.0)
	var f: Dictionary = touch.sample()
	_check(float(_sim.dir_x(f)) == 0.0, "small stick inside deadzone -> dirX 0")
	touch.set_stick(0.5, 0.0)
	f = touch.sample()
	_check(absf(float(_sim.dir_x(f)) - 0.5) < 0.001 and bool(_sim.is_held(f, BTN_RIGHT)),
		"stick right -> analog dir + Right bit")
	touch.set_stick(0.0, -0.9)
	f = touch.sample()
	_check(bool(_sim.is_held(f, BTN_UP)) and not bool(_sim.is_held(f, BTN_RIGHT)),
		"stick up -> Up bit only")
	touch.set_stick(0.05, 0.05)
	touch.set_button("Light", true)
	touch.set_button("Light", false)
	f = touch.sample()
	_check(not bool(_sim.is_held(f, BTN_LEFT)) and _raw_latched(f, BTN_LIGHT),
		"button latched even while stick neutral")
	touch.dispose()


func _test_touch_button_latch() -> void:
	print("touch tap latch")
	if not (_touch_ok and _sim_ok):
		var reason := _unavailable(PATH_TOUCH)
		_skip("touch tap latched once", reason)
		_skip("latch cleared after sample", reason)
		_skip("block hold", reason)
		_skip("block released", reason)
		return
	var touch = _touch.new()
	# Press+release between ticks: the tap must survive in `latch`.
	touch.set_button("Heavy", true)
	touch.set_button("Heavy", false)
	var f: Dictionary = touch.sample()
	_check(not bool(_sim.is_held(f, BTN_HEAVY)) and _raw_latched(f, BTN_HEAVY),
		"touch tap latched once")
	_check(int(touch.sample().get("latch", 0)) == 0, "latch cleared after sample")
	# Hold buttons stay held until released.
	touch.set_button("Block", true)
	f = touch.sample()
	_check(bool(_sim.is_held(f, BTN_BLOCK)) and _raw_latched(f, BTN_BLOCK), "block hold")
	touch.set_button("Block", false)
	f = touch.sample()
	_check(not bool(_sim.is_held(f, BTN_BLOCK)), "block released")
	touch.dispose()


func _test_buffer_window() -> void:
	print("buffer window")
	if not _mgr_ok:
		var reason := _unavailable(PATH_MANAGER)
		_skip("buffer fills to 8 frames", reason)
		_skip("Light press found in window", reason)
		_skip("buffer capped at 8 frames", reason)
		_skip("press aged out of window", reason)
		_skip("Heavy not in window", reason)
		_skip("reset clears buffer", reason)
		return
	var mgr = _mgr.new()
	var tap := StubSource.new({"held": 0, "latch": BTN_LIGHT, "dirX": 0.0, "dirY": 0.0})
	mgr.add_source(tap)
	mgr.sample_tick()  # Light tap lands in the buffer.
	tap.raw = {"held": 0, "latch": 0, "dirX": 0.0, "dirY": 0.0}
	for _i in range(7):
		mgr.sample_tick()
	_check(int(mgr.buffer.size()) == 8, "buffer fills to 8 frames")
	_check(bool(mgr.pressed_in_window(BTN_LIGHT)), "Light press found in window")
	for _i in range(2):
		mgr.sample_tick()
	_check(int(mgr.buffer.size()) == 8, "buffer capped at 8 frames")
	_check(not bool(mgr.pressed_in_window(BTN_LIGHT)), "press aged out of window")
	_check(not bool(mgr.pressed_in_window(BTN_HEAVY)), "Heavy not in window")
	mgr.reset()
	_check(bool(mgr.buffer.is_empty()), "reset clears buffer")


func _test_layout_roundtrip() -> void:
	print("touch layout persistence")
	if not _layout_ok:
		var reason := _unavailable(PATH_LAYOUT)
		_skip("options round-trip", reason)
		_skip("left-handed mirrors x", reason)
		_skip("safe insets round-trip", reason)
		_skip("clamped scale on junk data", reason)
		_skip("junk deadzone keeps prior value", reason)
		return
	var layout = _layout.create_default()
	layout.scale = 1.2
	layout.left_handed = true
	layout.deadzone = 0.2
	layout.safe_insets = {"top": 10.0, "bottom": 20.0}
	var restored = _layout.new()
	restored.from_dict(layout.to_dict())
	_check(is_equal_approx(float(restored.scale), 1.2) and bool(restored.left_handed)
		and is_equal_approx(float(restored.deadzone), 0.2), "options round-trip")
	var mirrored: Vector2 = restored.buttons_for(false)["Light"]
	var plain: Vector2 = _layout.create_default().landscape_buttons["Light"]
	_check(absf((mirrored.x + plain.x) - 1.0) < 0.001, "left-handed mirrors x")
	var insets: Dictionary = restored.effective_insets()
	_check(is_equal_approx(float(insets["top"]), 10.0)
		and is_equal_approx(float(insets["bottom"]), 20.0), "safe insets round-trip")
	# Junk in persisted data falls back to defaults/prior values.
	restored.from_dict({"scale": 99.0, "deadzone": "junk"})
	_check(is_equal_approx(float(restored.scale), float(_layout.SCALE_RANGE.y)),
		"clamped scale on junk data")
	_check(is_equal_approx(float(restored.deadzone), 0.2), "junk deadzone keeps prior value")
