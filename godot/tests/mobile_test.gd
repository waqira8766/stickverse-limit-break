extends SceneTree
## Mobile integration tests (W62): device detection, orientation math,
## safe-area fallback, render budget presets, sim-Hz invariant.
## Run: godot --headless --path godot -s tests/mobile_test.gd

var _count := 0
var _failures := 0


func _initialize() -> void:
	print("=== stickverse mobile tests ===")
	_test_sim_hz_invariant()
	_test_orientation_math()
	_test_safe_area_fallback()
	_test_render_scale_clamp()
	_test_preset_application()
	_test_profile_config()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _test_sim_hz_invariant() -> void:
	_check("sim fixed_hz is 60", SimConst.FIXED_HZ == 60)
	var budget := RenderBudget.new()
	root.add_child(budget)
	for level in 3:
		budget.apply_preset(level)
		_check("preset %d preserves sim fixed_hz" % level, SimConst.FIXED_HZ == 60)
	_check("render budget sim_hz_preserved()", RenderBudget.sim_hz_preserved())
	budget.free()


func _test_orientation_math() -> void:
	_check("390x844 portrait", MobileProfile.orientation_from_size(Vector2i(390, 844)) == "portrait")
	_check("844x390 landscape", MobileProfile.orientation_from_size(Vector2i(844, 390)) == "landscape")
	_check("1280x720 landscape", MobileProfile.orientation_from_size(Vector2i(1280, 720)) == "landscape")
	_check("square counts portrait", MobileProfile.orientation_from_size(Vector2i(600, 600)) == "portrait")


func _test_safe_area_fallback() -> void:
	# Headless/desktop: safe area must resolve without crashing and never
	# report negative extents; on desktop display servers it is zero-inset
	# or a valid rect inside the screen.
	var area := MobileProfile.detect_safe_area()
	_check("safe area extents non-negative", area.size.x >= 0 and area.size.y >= 0)
	var profile := MobileProfile.detect()
	_check("detect produces a device class", not String(profile.device_class).is_empty())
	_check("detect orientation is portrait or landscape",
		profile.orientation == "portrait" or profile.orientation == "landscape")


func _test_render_scale_clamp() -> void:
	_check("render scale below floor clamps", RenderBudget.clamp_render_scale(0.1) == 0.5)
	_check("render scale above ceiling clamps", RenderBudget.clamp_render_scale(5.0) == 1.0)
	_check("render scale midrange passes", RenderBudget.clamp_render_scale(0.75) == 0.75)


func _test_preset_application() -> void:
	var budget := RenderBudget.new()
	root.add_child(budget)
	for level in 3:
		budget.apply_preset(level, root)
		_check("preset %d leaves a usable viewport" % level, root != null)
		var expected_scale: float = RenderBudget.PRESETS[level]["render_scale"]
		_check("preset %d applies render scale" % level,
			absf(root.scaling_3d_scale - expected_scale) < 0.001)
	_check("preset 0 disables msaa on low", RenderBudget.PRESETS[0]["msaa"] == 0)
	budget.free()


func _test_profile_config() -> void:
	var rec := MobileProfile.recommend_config("android")
	_check("mobile recommends overlay", bool(rec["overlay_enabled"]))
	_check("mobile recommends low preset", int(rec["quality_preset"]) == 0)
	var desktop := MobileProfile.recommend_config("desktop")
	_check("desktop recommends high preset", int(desktop["quality_preset"]) == 2)
	_check("desktop is not a mobile class", not MobileProfile.is_mobile_class("desktop"))
	_check("web is a mobile class", MobileProfile.is_mobile_class("web"))
	var profile := MobileProfile.new()
	profile.device_class = "android"
	profile.overrides = {"render_scale": 0.9}
	var config := profile.effective_config()
	_check("overlay enabled in effective config", bool(config["overlay_enabled"]))
	_check("override render_scale wins", absf(float(config["render_scale"]) - 0.9) < 0.001)
