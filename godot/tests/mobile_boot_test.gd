extends SceneTree
## Mobile BOOT wiring tests (W-F24): the contract main.gd must satisfy when it
## wires scripts/mobile/ at boot. Proves detection truth on this host, the
## presentation-only preset invariant, debounced orientation switching and the
## simulated-Android profile. Integration itself (main.gd) is orchestrator-owned;
## these are the guarantees boot wiring can rely on.
## Run: godot --headless --path godot -s tests/mobile_boot_test.gd
##
## NOTE: in `-s` SceneTree scripts, nodes added during _initialize are NOT yet
## inside the tree (verified: is_inside_tree()==false, get_viewport()==null), so
## Node._ready never fires there. Orientation tests therefore run after the
## first process_frame, when the tree is live.

var _count := 0
var _failures := 0


func _initialize() -> void:
	print("=== mobile boot wiring tests ===")
	_test_detect_reports_desktop_zero_insets()
	_test_render_presets_change_presentation_only()
	_test_simulated_android_profile()
	await process_frame
	_test_orientation_detection_and_debounce()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _test_detect_reports_desktop_zero_insets() -> void:
	# This host is a Linux CI container: detection must classify it as desktop
	# and report ZERO insets (headless display server answers nothing), so boot
	# wiring never fakes a cutout here.
	var profile := MobileProfile.detect()
	_check("host detects as desktop", profile.device_class == "desktop")
	_check("desktop is not a mobile class", not MobileProfile.is_mobile_class(profile.device_class))
	_check("insets are zero on this host", profile.safe_area == Rect2i())
	_check("detected screen size is non-degenerate", profile.screen_size.x > 0 and profile.screen_size.y > 0)
	_check("detected orientation is portrait or landscape",
		profile.orientation == "portrait" or profile.orientation == "landscape")


func _test_render_presets_change_presentation_only() -> void:
	var budget := RenderBudget.new()
	root.add_child(budget)
	_check("baseline sim fixed_hz is 60", SimConst.FIXED_HZ == 60)
	var seen_fps := {}
	var seen_scale := {}
	for level in 3:
		budget.apply_preset(level, root)
		var expected_fps: int = RenderBudget.PRESETS[level]["max_fps"]
		var expected_scale: float = RenderBudget.PRESETS[level]["render_scale"]
		_check("preset %d sets Engine.max_fps to %d" % [level, expected_fps],
			Engine.max_fps == expected_fps)
		_check("preset %d applies viewport scaling %0.2f" % [level, expected_scale],
			absf(root.scaling_3d_scale - expected_scale) < 0.001)
		# The invariant, asserted on EVERY level: presets are presentation-only.
		_check("preset %d preserves SimConst.FIXED_HZ == 60" % level, SimConst.FIXED_HZ == 60)
		_check("preset %d sim_hz_preserved()" % level, RenderBudget.sim_hz_preserved())
		seen_fps[level] = Engine.max_fps
		seen_scale[level] = root.scaling_3d_scale
	_check("max_fps actually changes across levels (60/60/0)",
		seen_fps[0] == 60 and seen_fps[1] == 60 and seen_fps[2] == 0)
	_check("viewport scaling actually changes across levels (0.75/0.85/1.0)",
		absf(float(seen_scale[0]) - 0.75) < 0.001
		and absf(float(seen_scale[1]) - 0.85) < 0.001
		and absf(float(seen_scale[2]) - 1.0) < 0.001)
	budget.free()
	_check("sim fixed_hz still 60 after budget freed", SimConst.FIXED_HZ == 60)


func _test_orientation_detection_and_debounce() -> void:
	# Called after the first process_frame: the tree is live, so _ready ran and
	# get_viewport() is valid (the resize path is the one boot wiring uses).
	var manager := OrientationManager.new()
	root.add_child(manager)
	_check("manager entered tree with viewport", manager.get_viewport() == root)
	_check("initial is_portrait matches root geometry",
		manager.is_portrait == (root.size.y >= root.size.x))
	var emissions: Array[bool] = []
	manager.orientation_changed.connect(func(portrait: bool) -> void: emissions.append(portrait))

	# Normalize to a known landscape baseline first (headless root size is
	# project-dependent, so the first flip count is not assumed).
	manager.force_orientation(Vector2i(1280, 720))
	manager._process(0.0)
	_check("1280x720 landscape", not manager.is_portrait)
	var baseline := emissions.size()
	_check("baseline flip count is 0 or 1", baseline <= 1)
	# Detection truth: 390x844 portrait, 844x390 landscape.
	manager.force_orientation(Vector2i(390, 844))
	manager._process(0.0)
	_check("390x844 settles portrait", manager.is_portrait)
	_check("390x844 emitted exactly once",
		emissions.size() == baseline + 1 and emissions.back() == true)
	manager.force_orientation(Vector2i(844, 390))
	manager._process(0.0)
	_check("844x390 settles landscape", not manager.is_portrait)
	_check("844x390 emitted exactly once",
		emissions.size() == baseline + 2 and emissions.back() == false)
	manager.force_orientation(Vector2i(1280, 720))
	manager._process(0.0)
	_check("same-orientation settle emits nothing", emissions.size() == baseline + 2)

	# Debounce: a resize SPAM storm (portrait<->landscape every frame) must
	# emit nothing until geometry settles for DEBOUNCE_FRAMES frames.
	var before := emissions.size()
	root.size = Vector2i(390, 844)
	manager._on_size_changed()
	for i in 4:
		root.size = Vector2i(844, 390) if i % 2 == 0 else Vector2i(390, 844)
		manager._on_size_changed()
		manager._process(0.0)
	_check("flapping resize storm emits nothing", emissions.size() == before)
	_check("is_portrait unchanged during debounce", not manager.is_portrait)
	# Settle portrait for DEBOUNCE_FRAMES frames: exactly ONE emission after
	# the storm — this is the single relayout call touch/HUD wiring hooks into.
	root.size = Vector2i(390, 844)
	manager._on_size_changed()
	for i in OrientationManager.DEBOUNCE_FRAMES:
		manager._process(0.0)
	_check("settled debounce emits exactly once", emissions.size() == before + 1)
	_check("settled orientation is portrait", manager.is_portrait and emissions.back() == true)
	# And an immediate same-size re-settle emits nothing (no double relayout).
	manager._on_size_changed()
	for i in OrientationManager.DEBOUNCE_FRAMES:
		manager._process(0.0)
	_check("re-settled same orientation emits nothing", emissions.size() == before + 1)
	manager.free()


func _test_simulated_android_profile() -> void:
	# Simulated Android device: effective config must demand the LOW preset,
	# touch overlay enabled and a capped fps — the contract main.gd boot wiring
	# applies on phones.
	var profile := MobileProfile.new()
	profile.device_class = "android"
	_check("simulated android is a mobile class", MobileProfile.is_mobile_class(profile.device_class))
	var cfg := profile.effective_config()
	_check("android profile selects low preset (0)", int(cfg["quality_preset"]) == 0)
	_check("android profile enables touch overlay", bool(cfg["overlay_enabled"]))
	_check("android profile caps target fps at 60", int(cfg["target_fps"]) == 60)
	_check("android profile uses reduced render scale",
		absf(float(cfg["render_scale"]) - 0.75) < 0.001)
	# Applying that recommendation through RenderBudget keeps the sim invariant.
	var budget := RenderBudget.new()
	root.add_child(budget)
	budget.apply_preset(int(cfg["quality_preset"]), root)
	_check("android preset leaves Engine.max_fps at 60", Engine.max_fps == 60)
	_check("android preset keeps SimConst.FIXED_HZ == 60", SimConst.FIXED_HZ == 60)
	budget.free()
	_check("android 390x844 classifies portrait",
		MobileProfile.orientation_from_size(Vector2i(390, 844)) == "portrait")
	# Restore desktop presentation so any later suite is unaffected.
	var desk := RenderBudget.new()
	root.add_child(desk)
	desk.apply_preset(2, root)
	desk.free()
