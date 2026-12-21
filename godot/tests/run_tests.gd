extends SceneTree
## Minimal headless test runner: godot --headless -s tests/run_tests.gd
## Workers append suites; orchestrator runs the full set each wave.
## Pure-logic tests only (no rendering). Deterministic by contract.

var _failures: int = 0
var _count: int = 0


func _initialize() -> void:
	print("=== stickverse godot tests ===")
	_test_rng()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _test_rng() -> void:
	# Same seed → identical stream (xorshift128 parity with src/core/Rng.ts).
	var a := Rng.new("godot-seed-test")
	var b := Rng.new("godot-seed-test")
	var same := true
	for i in 64:
		if a.next_uint() != b.next_uint():
			same = false
			break
	_check("rng deterministic stream", same)
	var r := Rng.new(12345)
	var in_range := true
	for i in 256:
		var v := r.next()
		if v < 0.0 or v >= 1.0:
			in_range = false
			break
	_check("rng next() in [0,1)", in_range)
	_check("rng hash stable", Rng.hash_text("stickverse") == Rng.hash_text("stickverse"))
	_check("sim constants fixed_hz", SimConst.FIXED_HZ == 60)
	_check("btn bits match ts", SimConst.BTN.LIGHT == 1 << 4 and SimConst.BTN.TRANSFORM == 1 << 14)
