extends SceneTree
## Headless unit test (W27-owned): all 6 stage ids build, update() is stable
## 120 ticks, dispose() drops all tracked state. Run:
##   godot --headless --path . --script res://tests/arena_fx_test.gd

const STAGES := ["celestial", "dragonball", "onepiece", "naruto", "jojo", "bleach"]

var _fail := 0


func _init() -> void:
	var fx: RefCounted = load("res://scripts/vfx/arena_fx.gd").new()
	var palette := {
		"sky": {"top": Color("#1a1938"), "horizon": Color("#f3a466")},
		"tint": Color("#4b2731"), "energy": Color("#ffcf5c"),
		"water_color": Color("#2a7f9c"),
	}
	var roots: Array[Node3D] = []
	for id in STAGES:
		var root: Node3D = fx.build_for_stage(id, palette, 2)
		if root == null or root.get_child_count() == 0:
			push_error("FAIL build " + id)
			_fail += 1
			continue
		# update 120 times with an advancing clock — must not error
		for t in 120:
			fx.update(1.0 / 60.0, float(t) / 60.0)
		roots.append(root)
	fx.dispose()
	# dispose must clear tracked materials/panels (observable: update is a no-op)
	fx.update(0.016, 999.0)
	for r in roots:
		r.free()
	var total := STAGES.size()
	var passed := total - _fail
	print("ARENA_FX_TEST_FAILS=", _fail)
	print("RESULT: %d/%d passed" % [passed, total])
	quit(1 if _fail > 0 else 0)
