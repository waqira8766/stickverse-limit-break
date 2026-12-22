extends SceneTree
## Headless unit tests for the W1 core-loop modules.
##   godot --headless -s scripts/core/core_test.gd
##
## Same shape as tests/run_tests.gd (which W22 owns) so these suites can be
## folded into the wave runner unchanged. Pure logic only: no rendering, no
## SceneTree frames beyond the root needed for the debug-attach test.

const FixedStepGd := preload("res://scripts/core/fixed_step.gd")
const SimMathGd := preload("res://scripts/core/math_util.gd")
const QualityGd := preload("res://scripts/core/settings.gd")
const DebugApiGd := preload("res://scripts/core/debug_api.gd")
const RngGd := preload("res://scripts/core/rng.gd")

var _failures: int = 0
var _count: int = 0


func _initialize() -> void:
	print("=== stickverse W1 core tests ===")
	_test_fixed_step_rate()
	_test_fixed_step_determinism()
	_test_fixed_step_controls()
	_test_sim_math()
	_test_quality_settings()
	await _test_debug_api()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


## 60 deltas of exactly one tick must produce exactly 60 ticks — the contract
## the whole combat sim depends on.
func _test_fixed_step_rate() -> void:
	var loop := FixedStepGd.new()
	var steps := 0
	for i in 60:
		loop.accumulate(1.0 / 60.0)
		steps += loop.tick()
	_check("1/60 delta => one tick per frame", steps == 60)
	_check("integer tick counter reaches 60", loop.tick_index() == 60)
	_check("alpha stays in [0,1)", loop.alpha() >= 0.0 and loop.alpha() < 1.0)

	# Sub-tick deltas carry the remainder: two half-frames make one tick.
	var half := FixedStepGd.new()
	half.accumulate(1.0 / 120.0)
	var first := half.tick()
	half.accumulate(1.0 / 120.0)
	var second := half.tick()
	_check("half-step deltas carry the accumulator", first == 0 and second == 1)
	_check("carry leaves a clean accumulator", is_zero_approx(half.accumulator()))

	# 120 fps rendering must not double the sim rate.
	var fast := FixedStepGd.new()
	var fast_steps := 0
	for i in 240:
		fast.accumulate(1.0 / 120.0)
		fast_steps += fast.tick()
	_check("240 half-deltas => 120 ticks", fast_steps == 120)


## FixedStep is the only wall-clock boundary, so equal input streams must give
## equal tick streams — that keeps replays and e2e helpers honest.
func _test_fixed_step_determinism() -> void:
	var a := FixedStepGd.new()
	var b := FixedStepGd.new()
	var rng_a := RngGd.new("w1-loop")
	var rng_b := RngGd.new("w1-loop")
	var streams_match := true
	for i in 240:
		var steps_a := a.advance(rng_a.range(0.002, 0.033))
		var steps_b := b.advance(rng_b.range(0.002, 0.033))
		if steps_a != steps_b:
			streams_match = false
	_check("identical delta streams => identical steps", streams_match)
	_check("identical delta streams => identical clock", a.tick_index() == b.tick_index())

	# Recorded input replayed after reset reproduces the same total.
	var recorded: Array[float] = []
	var rec_rng := RngGd.new("w1-replay")
	for i in 300:
		recorded.append(rec_rng.range(0.002, 0.033))
	a.reset()
	var replay_a := 0
	for dt in recorded:
		replay_a += a.advance(dt)
	b.reset()
	var replay_b := 0
	for dt in recorded:
		replay_b += b.advance(dt)
	_check("reset + replay is deterministic", replay_a == replay_b and a.tick_index() == replay_a)


func _test_fixed_step_controls() -> void:
	# A 1 s hitch is clamped to 0.1 s and then capped by MAX_STEPS_PER_FRAME.
	var loop := FixedStepGd.new()
	loop.accumulate(1.0)
	_check("hitch capped at max steps", loop.tick() == FixedStepGd.MAX_STEPS_PER_FRAME)
	_check("backlog dropped after cap", absf(loop.accumulator()) < 0.0001)

	# Paused frames still render but never advance combat.
	loop.set_paused(true)
	loop.accumulate(0.5)
	_check("paused loop produces no ticks", loop.tick() == 0 and loop.tick_index() == 4)
	loop.set_paused(false)
	loop.accumulate(1.0 / 60.0)
	_check("resume ticks again", loop.tick() == 1)

	# Negative deltas are ignored rather than eaten as catch-up.
	loop.accumulate(-0.5)
	_check("negative delta ignored", loop.tick() == 0)

	# Slow motion scales the tick rate for a fixed number of rendered frames.
	var slow := FixedStepGd.new()
	slow.set_slow_motion(0.5, 2)
	var slow_total := 0
	for i in 4:
		slow.accumulate(1.0 / 60.0)
		slow_total += slow.tick()
	_check("slow motion 0.5 halves ticks over its window", slow_total == 3)
	_check("slow motion window expires", slow.slow_motion_ticks() == 0)

	var scaled := FixedStepGd.new()
	scaled.set_time_scale(9.0)
	_check("time scale clamps high to 2", is_equal_approx(scaled.time_scale(), 2.0))
	scaled.set_time_scale(-3.0)
	_check("time scale clamps low to 0", is_equal_approx(scaled.time_scale(), 0.0))
	_check("ticks_for seconds parity", FixedStepGd.ticks_for(1.0) == 60 and FixedStepGd.ticks_for(0.75) == 45)

	loop.reset()
	_check("reset clears clock and accumulator", loop.tick_index() == 0 and loop.tick() == 0 and is_zero_approx(loop.accumulator()))


func _test_sim_math() -> void:
	_check("clamp01", SimMathGd.clamp01(-1.0) == 0.0 and SimMathGd.clamp01(0.25) == 0.25 and SimMathGd.clamp01(2.0) == 1.0)
	_check("inv_lerp degenerate is zero", SimMathGd.inv_lerp(3.0, 3.0, 3.0) == 0.0)
	_check("remap_range midpoint", is_equal_approx(SimMathGd.remap_range(5.0, 0.0, 10.0, 100.0, 200.0), 150.0))
	_check("sign_or_zero", SimMathGd.sign_or_zero(-3.0) == -1.0 and SimMathGd.sign_or_zero(0.0) == 0.0 and SimMathGd.sign_or_zero(0.2) == 1.0)
	_check("direction_to ties resolve forward", SimMathGd.direction_to(2.0, 2.0) == 1 and SimMathGd.direction_to(2.0, 1.0) == -1)
	_check("approach clamps without overshoot", is_equal_approx(SimMathGd.approach(0.0, 1.0, 0.25), 0.25) and is_equal_approx(SimMathGd.approach(0.9, 1.0, 0.25), 1.0))
	_check("approach handles negative targets", is_equal_approx(SimMathGd.approach(0.0, -1.0, 0.3), -0.3))
	_check("damp dt=0 is identity", SimMathGd.damp(0.2, 0.9, 12.0, 0.0) == 0.2)

	var damped := SimMathGd.damp(0.0, 1.0, 8.0, 1.0 / 60.0)
	var monotonic := damped > 0.0 and damped < 1.0
	for i in 120:
		var prev := damped
		damped = SimMathGd.damp(damped, 1.0, 8.0, 1.0 / 60.0)
		if damped < prev or damped > 1.0:
			monotonic = false
	_check("damp monotonic and bounded", monotonic and absf(damped - 1.0) < 0.01)

	_check("angle_diff wraps across zero", absf(SimMathGd.angle_diff(0.0, TAU - 0.1) - 0.1) < 0.00001)
	_check("angle_diff stays within (-PI, PI]", absf(SimMathGd.angle_diff(PI, 0.0)) <= PI + 0.000001)
	_check("wrap_angle normalises 3*PI", absf(SimMathGd.wrap_angle(3.0 * PI)) <= PI + 0.000001)
	_check("shortest_delta matches angle_diff", is_equal_approx(SimMathGd.shortest_delta(0.4, 1.1), SimMathGd.angle_diff(1.1, 0.4)))

	# THE shortest-path assertion: 3PI/2 is the same heading as -PI/2 but the
	# long numeric way round. A naive lerp walks +4.7 rad; damp_angle must step
	# negative and small.
	var target := TAU * 0.75
	var step := SimMathGd.damp_angle(0.0, target, 14.0, 1.0 / 60.0)
	_check("damp_angle takes the short way round", step < 0.0 and absf(step) < 0.5)

	# Starting just inside +PI toward just inside -PI must cross the seam, not
	# spin the long way.
	var angle := PI - 0.02
	var seam_target := -PI + 0.02
	for i in 240:
		angle = SimMathGd.damp_angle(angle, seam_target, 12.0, 1.0 / 60.0)
	_check("damp_angle converges across the PI seam", absf(SimMathGd.angle_diff(angle, seam_target)) < 0.01)

	_check("damp_angle saturates at the shortest delta", is_equal_approx(SimMathGd.damp_angle(0.0, 1.0, 500.0, 1.0), 1.0))
	_check("damp_angle dt=0 is identity", SimMathGd.damp_angle(2.5, -2.5, 10.0, 0.0) == 2.5)
	_check("damp_angle_wrapped stays normalised", absf(SimMathGd.damp_angle_wrapped(PI - 0.01, -PI + 0.01, 60.0, 1.0 / 60.0)) <= PI + 0.000001)
	_check("distance_xz", is_equal_approx(SimMathGd.distance_xz(0.0, 0.0, 3.0, 4.0), 5.0))
	_check("round_to snaps and zero step is a no-op", is_equal_approx(SimMathGd.round_to(1.24, 0.5), 1.0) and SimMathGd.round_to(1.24, 0.0) == 1.24)


func _test_quality_settings() -> void:
	_check("four tiers", QualityGd.TIERS.size() == 4)
	var q := QualityGd.new()
	_check("default tier is high", q.tier == "high")
	_check("high mirrors TS Cinematic", q.label() == "Cinematic" and is_equal_approx(q.pixel_ratio(), 1.5) and q.shadow_map_size() == 2048 and q.bloom() and q.outlines() and is_equal_approx(q.particle_scale(), 1.0))

	var low := QualityGd.new("low")
	_check("low mirrors TS Swift", low.label() == "Swift" and is_equal_approx(low.pixel_ratio(), 1.0) and low.shadow_map_size() == 0 and not low.bloom() and low.outlines() and not low.rim_light() and is_equal_approx(low.particle_scale(), 0.38))
	var ultra := QualityGd.new("ultra")
	_check("ultra mirrors TS Limit Break", ultra.label() == "Limit Break" and is_equal_approx(ultra.pixel_ratio(), 2.0) and is_equal_approx(ultra.particle_scale(), 1.4) and ultra.anisotropy() == 16)
	_check("unknown tier falls back to high", QualityGd.new("l33t").tier == "high")
	_check("particle budget scales", ultra.particle_budget(100) == 140 and low.particle_budget(100) == 38)

	# Dictionary parse: tier selection + clamped overrides + string bools.
	var parsed := QualityGd.new()
	parsed.apply_dict({"tier": "medium", "particleScale": 5.0, "bloom": "false", "shadowMap": 99999, "pixelRatio": 0.1})
	_check("apply_dict selects the tier", parsed.tier == "medium")
	_check("apply_dict clamps particleScale", is_equal_approx(parsed.particle_scale(), 2.0))
	_check("apply_dict parses string bools", not parsed.bloom())
	_check("apply_dict clamps shadow map", parsed.shadow_map_size() == 2048)
	_check("apply_dict clamps pixel ratio", is_equal_approx(parsed.pixel_ratio(), 0.25))
	_check("apply_dict ignores unknown keys", not parsed.preset().has("nonsense"))

	var auto_parsed := QualityGd.new()
	auto_parsed.apply_dict({"quality": "auto", "mobile": true, "dpr": 3.0})
	_check("apply_dict resolves auto on high-DPR mobile", auto_parsed.tier == "low")

	_check("auto on desktop is high", QualityGd.resolve_tier("auto", false, 1.0, 16.0) == "high")
	_check("auto on low-memory desktop is medium", QualityGd.resolve_tier("auto", false, 1.0, 4.0) == "medium")
	_check("explicit tier bypasses auto", QualityGd.resolve_tier("ultra", true, 3.0, 2.0) == "ultra")

	var defaults := QualityGd.defaults()
	_check("settings defaults mirror TS", defaults.get("quality") == "auto" and is_equal_approx(float(defaults.get("masterVolume", 0.0)), 0.8) and is_equal_approx(float(defaults.get("touchDeadzone", 0.0)), 0.14))
	var merged := QualityGd.merge_settings(defaults, {"masterVolume": 0.3, "leftHanded": true})
	_check("merge_settings overlays and keeps defaults", is_equal_approx(float(merged.get("masterVolume", 0.0)), 0.3) and bool(merged.get("leftHanded", false)) and is_equal_approx(float(merged.get("sfxVolume", 0.0)), 0.85))
	_check("to_dict round-trips the tier", QualityGd.new("low").to_dict().get("tier") == "low")


func _test_debug_api() -> void:
	var api := DebugApiGd.new()
	_check("debug starts detached", not api.is_attached())

	for i in 250:
		api.log_event(&"hit", {"damage": i})
	var logged: Array = api.entries()
	_check("log ring caps at 200", logged.size() == DebugApiGd.LOG_CAPACITY)
	var oldest: Dictionary = logged[0]
	var newest: Dictionary = logged[logged.size() - 1]
	var oldest_payload: Dictionary = oldest["payload"]
	var newest_payload: Dictionary = newest["payload"]
	_check("ring keeps the newest entry", int(newest_payload.get("damage", -1)) == 249)
	_check("ring drops the oldest entry", int(oldest_payload.get("damage", -1)) == 50)

	var dump := api.dump()
	_check("dump exposes the debug surface", dump.has("entries") and dump.has("values") and dump.has("commands") and bool(dump.get("enabled", false)))
	_check("dump_text renders entries", api.dump_text().find("hit") != -1)

	api.set_value("phase", "fight")
	_check("values round-trip", api.get_value("phase", "") == "fight" and api.get_value("missing", "fallback") == "fallback")
	api.register_command("set_meter", func(side: int, value: int) -> int: return side * 1000 + value)
	_check("commands dispatch", int(api.call_command("set_meter", [1, 77])) == 1077)
	_check("unknown command returns null", api.call_command("nope", []) == null and api.command_names().has("set_meter"))

	api.set_tick(42)
	api.log_event(&"ko", {})
	var ticked: Dictionary = api.entries().back()
	_check("log stamps the sim tick", int(ticked.get("tick", -1)) == 42)

	api.enabled = false
	var before := api.entries().size()
	api.log_event(&"hit", {})
	_check("disabled surface drops entries", api.entries().size() == before)
	api.enabled = true

	# attach publishes the dictionary on the SceneTree root (headless-safe).
	if root == null:
		print("  skip  debug attach (no SceneTree root)")
		return
	# Root only joins the tree after the first frame in -s mode.
	await process_frame
	var host := Node.new()
	root.add_child(host)
	var attached := api.attach(host) and root.has_meta(DebugApiGd.META_KEY)
	_check("attach registers root meta", attached)
	if not attached:
		host.free()
		return
	var surface: Dictionary = root.get_meta(DebugApiGd.META_KEY)
	var surface_log: Array = surface.get("log", [])
	_check("surface mirrors log and enabled", surface_log.size() == DebugApiGd.LOG_CAPACITY and bool(surface.get("enabled", false)))
	_check("surface exposes dump as a Callable", surface.get("dump") is Callable)
	var dump_fn: Callable = surface["dump"]
	var snapshot: Dictionary = dump_fn.call()
	_check("surface dump works from meta", snapshot.has("entries") and snapshot.has("version"))
	api.detach()
	_check("detach removes root meta", not root.has_meta(DebugApiGd.META_KEY) and not api.is_attached())
	host.free()
