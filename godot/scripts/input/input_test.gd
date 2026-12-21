extends SceneTree
## Input module tests — run headless:
##   godot --headless -s res://scripts/input/input_test.gd
## Covers: edge detection (press/release/hold), latch surviving a tick,
## simultaneous source merging, touch deadzone math, buffer window.

const KBSrc := preload("res://scripts/input/keyboard_source.gd")
const PadSrc := preload("res://scripts/input/gamepad_source.gd")
const TouchSrc := preload("res://scripts/input/touch_source.gd")
const LayoutRes := preload("res://scripts/input/touch_layout.gd")
const InputManagerScript := preload("res://scripts/input/input_manager.gd")
const InputSourceScript := preload("res://scripts/input/input_source.gd")
const SimInputScript := preload("res://scripts/core/input_frame.gd")

var _failures := 0
var _checks := 0


func _check(cond: bool, test_name: String) -> void:
	_checks += 1
	if cond:
		print("  PASS  %s" % test_name)
	else:
		_failures += 1
		printerr("  FAIL  %s" % test_name)


func _initialize() -> void:
	print("input_test.gd")
	_test_edge_detection()
	_test_latch_survives_tick()
	_test_hold_no_repeat()
	_test_source_merge()
	_test_touch_deadzone()
	_test_touch_button_latch()
	_test_buffer_window()
	_test_layout_roundtrip()
	print("%d/%d checks passed" % [_checks - _failures, _checks])
	quit(1 if _failures > 0 else 0)


func _test_edge_detection() -> void:
	print("edge detection")
	var kb := KBSrc.new(0)
	var mgr := InputManagerScript.new()
	mgr.add_source(kb)
	kb.simulate_key_down(KEY_J)
	var f1: Dictionary = mgr.sample_tick()
	_check(SimInputScript.is_held(f1, 1 << 4) and SimInputScript.is_pressed(f1, 1 << 4),
		"J down -> held+pressed Light")
	var f2: Dictionary = mgr.sample_tick()
	_check(SimInputScript.is_held(f2, 1 << 4) and not SimInputScript.is_pressed(f2, 1 << 4),
		"J held next tick -> no re-press")
	kb.simulate_key_up(KEY_J)
	var f3: Dictionary = mgr.sample_tick()
	_check(not SimInputScript.is_held(f3, 1 << 4) and not SimInputScript.is_pressed(f3, 1 << 4),
		"J up -> released cleanly")
	mgr.clear_sources()


func _test_latch_survives_tick() -> void:
	print("latch survives a tick")
	var kb := KBSrc.new(0)
	var mgr := InputManagerScript.new()
	mgr.add_source(kb)
	# Tap shorter than one tick: down+up before any sample.
	kb.simulate_key_down(KEY_K)
	kb.simulate_key_up(KEY_K)
	var f: Dictionary = mgr.sample_tick()
	_check(not SimInputScript.is_held(f, 1 << 5) and SimInputScript.is_pressed(f, 1 << 5),
		"sub-tick heavy tap -> pressed, not held")
	var f2: Dictionary = mgr.sample_tick()
	_check(not SimInputScript.is_pressed(f2, 1 << 5), "latch consumed exactly once")
	# Autorepeat must not re-latch.
	kb.simulate_key_down(KEY_K, true)
	var f3: Dictionary = mgr.sample_tick()
	_check(SimInputScript.is_held(f3, 1 << 5) and not SimInputScript.is_pressed(f3, 1 << 5),
		"key repeat does not re-press")
	mgr.clear_sources()


func _test_hold_no_repeat() -> void:
	print("gamepad pure math + disable hygiene")
	# applyStickDeadzone port: inside radius neutral, outside preserved.
	var dz: Vector2 = PadSrc.apply_stick_deadzone(0.1, 0.0, 0.25)
	_check(dz == Vector2.ZERO, "stick inside deadzone reads neutral")
	var kept: Vector2 = PadSrc.apply_stick_deadzone(0.8, -0.4, 0.25)
	_check(kept.is_equal_approx(Vector2(0.8, -0.4)), "stick outside deadzone preserved")
	var pad := PadSrc.new(0)
	pad.set_enabled(false)
	pad.set_enabled(true)
	_check(pad.sample() == InputSourceScript.empty_raw(), "headless pad samples empty")
	_check(not pad.connected(), "no pad connected headless")
	_check(is_equal_approx(pad.get_deadzone(), 0.25), "default deadzone 0.25")


## Stub backend so merge behavior is testable without hardware.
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


func _test_source_merge() -> void:
	print("simultaneous sources merge")
	var kb := KBSrc.new(0)
	kb.simulate_key_down(KEY_J)  # Light
	var pad_stub := StubSource.new({"held": 0, "latch": 0, "dirX": -0.7, "dirY": 0.2})
	var mgr := InputManagerScript.new()
	mgr.add_source(kb)
	mgr.add_source(pad_stub)
	var f: Dictionary = mgr.sample_tick()
	_check(SimInputScript.is_pressed(f, 1 << 4), "button from keyboard survives merge")
	_check(absf(SimInputScript.dir_x(f) - (-0.7)) < 0.001, "analog dir from pad survives merge")
	# Digital bits from the pad add onto analog dir and clamp.
	var dpad_stub := StubSource.new({"held": (1 << 1) | (1 << 2), "latch": 0, "dirX": 0.0, "dirY": 0.0})
	mgr.remove_source(pad_stub)
	mgr.add_source(dpad_stub)
	mgr.reset()
	var f2: Dictionary = mgr.sample_tick()
	_check(absf(SimInputScript.dir_x(f2) - 1.0) < 0.001, "dir clamped to +1 with Right bit")
	_check(absf(SimInputScript.dir_y(f2) - (-1.0)) < 0.001, "dir clamped to -1 with Up bit")
	mgr.clear_sources()


func _test_touch_deadzone() -> void:
	print("touch deadzone + stick bits")
	var touch := TouchSrc.new()
	_check(is_equal_approx(touch.get_deadzone(), TouchSrc.DEFAULT_DEADZONE), "default deadzone 0.14")
	touch.set_stick(0.05, 0.0)
	var f: Dictionary = touch.sample()
	_check(SimInputScript.dir_x(f) == 0.0, "small stick inside deadzone -> dirX 0")
	touch.set_stick(0.5, 0.0)
	f = touch.sample()
	_check(absf(SimInputScript.dir_x(f) - 0.5) < 0.001 and SimInputScript.is_held(f, 1 << 1),
		"stick right -> analog dir + Right bit")
	touch.set_stick(0.0, -0.9)
	f = touch.sample()
	_check(SimInputScript.is_held(f, 1 << 2) and not SimInputScript.is_held(f, 1 << 1),
		"stick up -> Up bit only")
	touch.set_stick(0.05, 0.05)
	touch.set_button("Light", true)
	touch.set_button("Light", false)
	f = touch.sample()
	_check(not SimInputScript.is_held(f, 1 << 0) and SimInputScript.is_pressed(f, 1 << 4),
		"button latched even while stick neutral")
	touch.dispose()


func _test_touch_button_latch() -> void:
	print("touch tap latch")
	var touch := TouchSrc.new()
	# Press+release between ticks.
	touch.set_button("Heavy", true)
	touch.set_button("Heavy", false)
	var f: Dictionary = touch.sample()
	_check(not SimInputScript.is_held(f, 1 << 5) and SimInputScript.is_pressed(f, 1 << 5),
		"touch tap latched once")
	_check(touch.sample().get("latch") == 0, "latch cleared after sample")
	# Hold buttons stay held until released.
	touch.set_button("Block", true)
	f = touch.sample()
	_check(SimInputScript.is_held(f, 1 << 10) and SimInputScript.is_pressed(f, 1 << 10), "block hold")
	touch.set_button("Block", false)
	f = touch.sample()
	_check(not SimInputScript.is_held(f, 1 << 10), "block released")
	touch.dispose()


func _test_buffer_window() -> void:
	print("buffer window")
	var mgr := InputManagerScript.new()
	var tap := StubSource.new({"held": 0, "latch": 1 << 4, "dirX": 0.0, "dirY": 0.0})
	mgr.add_source(tap)
	mgr.sample_tick()  # Light tap lands
	tap.raw = InputSourceScript.empty_raw()
	for i in range(9):
		mgr.sample_tick()
	_check(mgr.buffer.size() == 8, "buffer capped at 8 frames")
	_check(mgr.pressed_in_window(1 << 4), "Light press found in window")
	_check(not mgr.pressed_in_window(1 << 5), "Heavy not in window")
	mgr.reset()
	_check(mgr.buffer.is_empty(), "reset clears buffer")


func _test_layout_roundtrip() -> void:
	print("touch layout persistence")
	var layout := LayoutRes.create_default()
	layout.scale = 1.2
	layout.left_handed = true
	layout.deadzone = 0.2
	layout.safe_insets = {"top": 10.0, "bottom": 20.0}
	var restored := LayoutRes.new()
	restored.from_dict(layout.to_dict())
	_check(is_equal_approx(restored.scale, 1.2) and restored.left_handed and is_equal_approx(restored.deadzone, 0.2),
		"options round-trip")
	var mirrored: Vector2 = restored.buttons_for(false)["Light"]
	var plain: Vector2 = LayoutRes.create_default().landscape_buttons["Light"]
	_check(absf((mirrored.x + plain.x) - 1.0) < 0.001, "left-handed mirrors x")
	var insets: Dictionary = restored.effective_insets()
	_check(is_equal_approx(float(insets["top"]), 10.0) and is_equal_approx(float(insets["bottom"]), 20.0),
		"safe insets round-trip")
	# Junk in persisted data falls back to defaults.
	restored.from_dict({"scale": 99.0, "deadzone": "junk"})
	_check(is_equal_approx(restored.scale, LayoutRes.SCALE_RANGE.y), "clamped scale on junk data")
	_check(is_equal_approx(restored.deadzone, 0.2), "junk deadzone keeps prior value")
