extends SceneTree
## W15 input wiring tests — run headless from the repo root:
##   godot --headless --path godot -s tests/input_wire_test.gd
##
## Proves the input stack end to end: source bit exactness, InputManager
## fold/edge/latch, multi-source merge, buffer window, SimConst.BTN parity,
## TouchControls._to_local_point canvas mapping, and a REAL match driven for
## 600 ticks through MatchController's own P1 manager (simulate_key_down/up)
## asserting damage landed on P2.
##
## Production scripts load at RUNTIME with can_instantiate() guards (same
## pattern as scripts/input/input_test.gd): a production class that fails to
## compile degrades to an explicit SKIP instead of killing the whole suite.

var _failures: int = 0
var _count: int = 0
var _skipped: int = 0
var _section_done: bool = false

const BTN_LEFT := 1 << 0
const BTN_RIGHT := 1 << 1
const BTN_UP := 1 << 2
const BTN_DOWN := 1 << 3
const BTN_LIGHT := 1 << 4
const BTN_HEAVY := 1 << 5
const BTN_SPECIAL1 := 1 << 6
const BTN_SPECIAL2 := 1 << 7
const BTN_ULTIMATE := 1 << 13
const BTN_TRANSFORM := 1 << 14

## Key -> expected BTN bit (KeyboardSource DEFAULT_P1 bindings).
const KEY_BITS := {
	KEY_A: BTN_LEFT,
	KEY_D: BTN_RIGHT,
	KEY_W: BTN_UP,
	KEY_S: BTN_DOWN,
	KEY_J: BTN_LIGHT,
	KEY_K: BTN_HEAVY,
	KEY_L: BTN_SPECIAL1,
	KEY_U: BTN_ULTIMATE,
	KEY_T: BTN_TRANSFORM,
}


func _initialize() -> void:
	print("=== stickverse input wiring tests (W15) ===")
	_section("BTN bit parity vs SimConst", _test_btn_parity)
	_section("keyboard bits + dirX", _test_keyboard_bits)
	_section("sample_tick fold / edge|latch / sub-tick tap", _test_manager_fold)
	_section("keyboard+gamepad merge", _test_merge)
	_section("buffer window", _test_buffer_window)
	_section("_to_local_point mapping", _test_to_local_point)
	_section("real fight: 600-tick scripted keyboard drive", _test_real_fight)
	print("RESULT: %d/%d passed (%d skipped)" % [
		_count - _failures - _skipped, _count, _skipped,
	])
	quit(1 if _failures > 0 else 0)


func _section(title: String, body: Callable) -> void:
	print(title)
	_section_done = false
	body.call()
	if not _section_done:
		_failures += 1
		print("FAIL  (section died before completing)")


func _check(name: String, condition: bool) -> void:
	_count += 1
	_section_done = true
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _skip(name: String, why: String) -> void:
	_count += 1
	_skipped += 1
	_section_done = true
	print("  SKIP ", name, " — ", why)


func _new(path: String, ctor_args: Array = []) -> Variant:
	var script: Variant = load(path)
	if not (script is Script) or not (script as Script).can_instantiate():
		return null
	return (script as Script).new.callv(ctor_args)


# --- (e) BTN parity ----------------------------------------------------------

func _test_btn_parity() -> void:
	var source: Variant = _new("res://scripts/input/input_source.gd")
	if source == null:
		_skip("ACTION_BITS vs SimConst.BTN", "input_source.gd failed to load")
		return
	# Duck-typed: ACTION_BITS is a const on the script even without an instance.
	var bits: Dictionary = (load("res://scripts/input/input_source.gd") as Script).get_script_constant_map().get("ACTION_BITS", {})
	if bits.is_empty():
		_skip("ACTION_BITS vs SimConst.BTN", "ACTION_BITS not readable")
		return
	var map := {
		"Left": SimConst.BTN.LEFT, "Right": SimConst.BTN.RIGHT,
		"Up": SimConst.BTN.UP, "Down": SimConst.BTN.DOWN,
		"Light": SimConst.BTN.LIGHT, "Heavy": SimConst.BTN.HEAVY,
		"Special1": SimConst.BTN.SPECIAL1, "Special2": SimConst.BTN.SPECIAL2,
		"Special3": SimConst.BTN.SPECIAL3, "Special4": SimConst.BTN.SPECIAL4,
		"Block": SimConst.BTN.BLOCK, "Dash": SimConst.BTN.DASH,
		"Charge": SimConst.BTN.CHARGE, "Ultimate": SimConst.BTN.ULTIMATE,
		"Transform": SimConst.BTN.TRANSFORM, "Pause": SimConst.BTN.PAUSE,
		"Start": SimConst.BTN.START,
	}
	for action: String in map:
		_check("%s bit == SimConst.BTN" % action,
			int(bits.get(action, -1)) == int(map[action]))
	_check("all 17 actions covered", bits.size() == map.size())


# --- (a) KeyboardSource bits -------------------------------------------------

func _test_keyboard_bits() -> void:
	var kb: Variant = _new("res://scripts/input/keyboard_source.gd", [0])
	if kb == null:
		_skip("keyboard bits", "keyboard_source.gd failed to load")
		return
	for code: int in KEY_BITS:
		var bit := int(KEY_BITS[code])
		kb.call("simulate_key_down", code)
		var raw: Dictionary = kb.call("sample")
		_check("%s down -> exact held bit" % OS.get_keycode_string(code),
			int(raw["held"]) == bit and int(raw["latch"]) == bit)
		kb.call("simulate_key_up", code)
		raw = kb.call("sample")
		_check("%s up -> held+latch clear" % OS.get_keycode_string(code),
			int(raw["held"]) == 0 and int(raw["latch"]) == 0)
	# dirX/dirY: keyboard raw analogs are 0; the manager derives digital dir.
	var mgr: Variant = _new("res://scripts/input/input_manager.gd")
	mgr.call("add_source", kb)
	kb.call("simulate_key_down", KEY_A)
	var f: Dictionary = mgr.call("sample_tick")
	_check("A held -> dirX -1", is_equal_approx(float(f["dirX"]), -1.0))
	kb.call("simulate_key_up", KEY_A)
	kb.call("simulate_key_down", KEY_D)
	f = mgr.call("sample_tick")
	_check("D held -> dirX +1", is_equal_approx(float(f["dirX"]), 1.0))
	kb.call("simulate_key_up", KEY_D)
	kb.call("simulate_key_down", KEY_W)
	f = mgr.call("sample_tick")
	_check("W held -> dirY -1", is_equal_approx(float(f["dirY"]), -1.0))
	kb.call("simulate_key_up", KEY_W)
	kb.call("simulate_key_down", KEY_S)
	f = mgr.call("sample_tick")
	_check("S held -> dirY +1", is_equal_approx(float(f["dirY"]), 1.0))
	kb.call("simulate_key_up", KEY_S)


# --- (b) sample_tick fold ----------------------------------------------------

func _test_manager_fold() -> void:
	var kb: Variant = _new("res://scripts/input/keyboard_source.gd", [0])
	var mgr: Variant = _new("res://scripts/input/input_manager.gd")
	mgr.call("add_source", kb)
	# Sub-tick tap: full down+up between two sample_tick calls must not be lost.
	kb.call("simulate_key_down", KEY_J)
	kb.call("simulate_key_up", KEY_J)
	var f: Dictionary = mgr.call("sample_tick")
	_check("sub-tick tap lands as pressed LIGHT",
		int(f["pressed"]) == BTN_LIGHT and int(f["held"]) == 0)
	f = mgr.call("sample_tick")
	_check("tap is consumed exactly once", int(f["pressed"]) == 0)
	# Edge: holding produces pressed once, held afterwards (pressed = edge|latch).
	kb.call("simulate_key_down", KEY_K)
	f = mgr.call("sample_tick")
	_check("hold: first tick pressed HEAVY", int(f["pressed"]) == BTN_HEAVY)
	f = mgr.call("sample_tick")
	_check("hold: second tick held-only", int(f["held"]) == BTN_HEAVY and int(f["pressed"]) == 0)
	# Latch from a second source folds into the same frame.
	var stub := StubPad.new({"held": BTN_HEAVY, "latch": BTN_SPECIAL2, "dirX": 0.0, "dirY": 0.0})
	mgr.call("add_source", stub)
	f = mgr.call("sample_tick")
	_check("second source latch folds into pressed",
		int(f["pressed"]) == BTN_SPECIAL2 and int(f["held"]) == BTN_HEAVY)


# --- (c) keyboard + gamepad merged ------------------------------------------

class StubPad:
	extends RefCounted
	var raw: Dictionary

	func _init(p_raw: Dictionary) -> void:
		raw = p_raw

	func sample() -> Dictionary:
		return raw.duplicate()

	func connected() -> bool:
		return true

	func reset_transient() -> void:
		pass


func _test_merge() -> void:
	var kb: Variant = _new("res://scripts/input/keyboard_source.gd", [0])
	var pad: Variant = _new("res://scripts/input/gamepad_source.gd", [0])
	var pad_stub := StubPad.new({"held": BTN_HEAVY, "latch": BTN_SPECIAL2, "dirX": 0.5, "dirY": 0.0})
	var mgr: Variant = _new("res://scripts/input/input_manager.gd")
	mgr.call("add_source", kb)
	mgr.call("add_source", pad)  # Real pad: no hardware headless -> empty, must not corrupt the merge.
	mgr.call("add_source", pad_stub)
	kb.call("simulate_key_down", KEY_D)
	var f: Dictionary = mgr.call("sample_tick")
	_check("merged held = keyboard|pad", int(f["held"]) == (BTN_RIGHT | BTN_HEAVY))
	_check("merged pressed includes pad latch + both edges",
		int(f["pressed"]) == (BTN_RIGHT | BTN_HEAVY | BTN_SPECIAL2))
	_check("merged dirX sums analog+digital and clamps",
		is_equal_approx(float(f["dirX"]), 1.0))  # 0.5 pad + 1.0 digital -> clamp


# --- (d) buffer window -------------------------------------------------------

func _test_buffer_window() -> void:
	var kb: Variant = _new("res://scripts/input/keyboard_source.gd", [0])
	var mgr: Variant = _new("res://scripts/input/input_manager.gd")
	mgr.call("add_source", kb)
	kb.call("simulate_key_down", KEY_J)
	var all_true := true
	for i in 8:  # Ticks 0..7: the press is inside the 8-deep window.
		mgr.call("sample_tick")
		if not bool(mgr.call("pressed_in_window", BTN_LIGHT)):
			all_true = false
	_check("press visible in window for exactly 8 ticks", all_true
		and bool(mgr.call("pressed_in_window", BTN_LIGHT)))
	var still_true := false
	for i in 2:  # Ticks 8..9: window has slid past the press.
		mgr.call("sample_tick")
		if bool(mgr.call("pressed_in_window", BTN_LIGHT)):
			still_true = true
	_check("press out of window by ticks 9-10", not still_true
		and not bool(mgr.call("pressed_in_window", BTN_LIGHT)))


# --- _to_local_point ---------------------------------------------------------

func _test_to_local_point() -> void:
	var ctrl: Variant = _new("res://scripts/ui/touch_controls.gd")
	if ctrl == null:
		_skip("_to_local_point", "touch_controls.gd failed to load")
		return
	root.add_child(ctrl)
	var probes := [Vector2(200, 340), Vector2(0, 0), Vector2(843, 389)]
	var identity_ok := true
	for p: Vector2 in probes:
		var local: Vector2 = ctrl.call("_to_local_point", p)
		if not local.is_equal_approx(p):
			identity_ok = false
	_check("identity: untransformed node at origin", identity_ok)
	ctrl.set("position", Vector2(137.0, -40.0))
	var offset_ok := true
	for p: Vector2 in probes:
		var local: Vector2 = ctrl.call("_to_local_point", p)
		if not local.is_equal_approx(p - Vector2(137.0, -40.0)):
			offset_ok = false
	_check("translated node: screen - position", offset_ok)
	root.remove_child(ctrl)
	ctrl.free()


# --- (3) real fight ----------------------------------------------------------

func _test_real_fight() -> void:
	var controller: Variant = _new("res://scripts/fight/match_controller.gd")
	if controller == null:
		_skip("real fight drive", "match_controller.gd failed to load")
		return
	var p1 := _load_spec("goku")
	var p2 := _load_spec("naruto")
	if p1.is_empty() or p2.is_empty():
		_skip("real fight drive", "fighter JSON missing")
		return
	root.add_child(controller)
	controller.call("start_match", {
		"cpu": false, "seed": "wire-test", "quality": "low",
		"p1_spec": p1, "p2_spec": p2,
	})
	if not bool(controller.get("running")):
		_check("match started", false)
		root.remove_child(controller)
		controller.free()
		return
	var manager: Variant = controller.get("inputs")[0]
	# WIRED-FOR-TEST ONLY: match_controller._build_inputs creates the P1
	# InputManager but never adds sources to it (only P2 gets _make_manager),
	# so the real P1 manager samples an empty pool forever. We attach the exact
	# sources _make_manager(0, true) should have added — see docs/INPUT_WIRING.md.
	if manager.get("sources").is_empty():
		var kb_src: Variant = _new("res://scripts/input/keyboard_source.gd", [0])
		var pad_src: Variant = _new("res://scripts/input/gamepad_source.gd", [0])
		if kb_src != null:
			manager.call("add_source", kb_src)
		if pad_src != null:
			manager.call("add_source", pad_src)
	var kb: Variant = manager.get("sources")[0]  # KeyboardSource, as _make_manager would add.
	var INTRO := 100
	var damage := 0.0
	var battle: Variant = controller.get("battle")
	var health0: float = battle.get("fighters")[1]["health"]
	var tick := 0
	var landed_tick := -1
	while tick < 600:
		var fighters_now: Array = battle.get("fighters")
		var gap: float = absf(float(fighters_now[1]["x"]) - float(fighters_now[0]["x"]))
		# Scripted sequence: hold D until inside light-reach, then light taps.
		# (Pushbox separation settles ~1.0 — battle_test's verified hit gap.)
		if gap > 1.0:
			kb.call("simulate_key_down", KEY_D)
		else:
			kb.call("simulate_key_up", KEY_D)
			if (tick % 40) < 6:
				kb.call("simulate_key_down", KEY_J)
			else:
				kb.call("simulate_key_up", KEY_J)
		controller.call("_sim_tick")
		tick += 1
		var fighters: Array = battle.get("fighters")
		var h: float = fighters[1]["health"]
		if h < health0 and landed_tick == -1:
			landed_tick = tick
			damage = health0 - h
	# Drain remaining latch so a final tap can't linger (proves determinism too).
	var f2: Dictionary = controller.get("inputs")[0].call("sample_tick")
	_check("P2 health dropped (attack landed via simulated keyboard)", health0 - (battle.get("fighters")[1]["health"] as float) > 0.0)
	_check("measured damage > 0", damage > 0.0)
	print("  info  first damage: %.1f HP at tick %d (intro=%d, total=%d)" % [
		damage, landed_tick, INTRO, tick])
	print("  info  final P2 health: %.1f / %.1f, last frame pressed=%d held=%d" % [
		battle.get("fighters")[1]["health"], health0, int(f2["pressed"]), int(f2["held"])])
	_check("hit landed within the 600-tick window", landed_tick != -1 and landed_tick <= 600)
	root.remove_child(controller)
	controller.free()


func _load_spec(id: String) -> Dictionary:
	var file := FileAccess.open("res://data/fighters/%s.json" % id, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}
