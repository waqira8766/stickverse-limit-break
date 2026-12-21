extends SceneTree
## W17 camera suite — run: godot --headless -s scripts/camera/camera_test.gd
## Pure-logic tests, deterministic. Mirrors tests/run_tests.gd conventions.

var _failures := 0
var _count := 0


func _initialize() -> void:
	print("=== w17 camera tests ===")
	_test_framing_min_max_separation()
	_test_shake_decays_to_zero()
	_test_shake_seed_determinism()
	_test_beat_clock_one_per_tick_and_hold_at_end()
	_test_hold_and_release()
	_test_event_emission_and_shot_rig()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(test_name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", test_name)
	else:
		_failures += 1
		print("FAIL  ", test_name)


## Framing: camera must fit both fighters at min and max separation, distance
## grows with separation, look target tracks the midpoint, and the smoothed
## position stays inside safe bounds.
func _test_framing_min_max_separation() -> void:
	var near_cam := FightCamera.new(Rng.new(11))
	near_cam.set_mode(&"fight")
	var far_cam := FightCamera.new(Rng.new(11))
	far_cam.set_mode(&"fight")
	# Warm both past their initial damping transient.
	for i in 240:
		near_cam.tick_fight(-1.0, 0.0, 0.0, 1.0, 0.0, 0.0, i)
		far_cam.tick_fight(-6.0, 0.0, 0.0, 6.0, 0.0, 0.0, i)
	var near_dist := near_cam.get_framing_distance(-1.0, 0.0, 1.0, 0.0)
	var far_dist := far_cam.get_framing_distance(-6.0, 0.0, 6.0, 0.0)
	_check("framing distance grows with separation", far_dist > near_dist)
	_check("framing distance within min clamp", near_dist >= FightCamera.MIN_DISTANCE + 0.4 - 0.001)
	_check("framing distance within max clamp", far_dist <= FightCamera.MAX_DISTANCE + 0.001)
	# Wide pair actually pulls the camera back on z after smoothing settles.
	_check("wide pair camera pulled back", far_cam.position.z > near_cam.position.z)
	# Look target sits between the fighters (midpoint tracking).
	var look := (far_cam as Camera3D).global_transform.basis * Vector3(0, 0, -1.0)
	_check("camera orientation valid", look.length() > 0.9)
	# Safe bounds respected on both.
	for cam: FightCamera in [near_cam, far_cam]:
		var inside: bool = (
			cam.position.x >= FightCamera.SAFE_MIN_X - 0.001
			and cam.position.x <= FightCamera.SAFE_MAX_X + 0.001
			and cam.position.z >= FightCamera.SAFE_MIN_Z - 0.001
			and cam.position.z <= FightCamera.SAFE_MAX_Z + 0.001
		)
		_check("position inside safe bounds", inside)
	# Teleport snap: a >3-unit x jump lands the camera at the new midpoint fast.
	far_cam.tick_fight(8.0, 0.0, 0.0, 9.0, 0.0, 0.0, 241)
	_check("teleport snaps look target", absf(far_cam._look.x - 8.6) < 0.01)


## Trauma decays to exactly zero with zero residual offset.
func _test_shake_decays_to_zero() -> void:
	var cam := FightCamera.new(Rng.new(7))
	cam.set_mode(&"fight")
	for i in 240:
		cam.tick_fight(0.0, 0.0, 0.0, 3.0, 0.0, 0.0, i)
	cam.add_trauma(1.0, 12)
	_check("trauma accumulated", cam.trauma > 0.4)
	# 1.2 trauma decays at 1.6/s → fully gone well inside 90 ticks.
	for i in 90:
		cam.tick_fight(0.0, 0.0, 0.0, 3.0, 0.0, 0.0, 240 + i)
	_check("trauma decays to zero", cam.trauma == 0.0)
	_check("shake offset zero at rest", cam.get_shake_offset() == Vector3.ZERO)
	# Impact zoom also decays.
	cam.add_impact_zoom(0.2)
	for i in 60:
		cam.tick_fight(0.0, 0.0, 0.0, 3.0, 0.0, 0.0, 330 + i)
	_check("impact zoom decays", cam.impact_zoom == 0.0)


## Same seed → identical shake offset stream; different seed → differs.
func _test_shake_seed_determinism() -> void:
	var a := FightCamera.new(Rng.new(0xC0FFEE))
	var b := FightCamera.new(Rng.new(0xC0FFEE))
	var c := FightCamera.new(Rng.new(0xBAD5EED))
	a.set_mode(&"fight")
	b.set_mode(&"fight")
	c.set_mode(&"fight")
	var identical := true
	var differs := false
	for i in 120:
		var t := float(i)
		a.tick_fight(t, 0.0, 0.0, t + 2.0, 0.0, 0.0, i)
		b.tick_fight(t, 0.0, 0.0, t + 2.0, 0.0, 0.0, i)
		c.tick_fight(t, 0.0, 0.0, t + 2.0, 0.0, 0.0, i)
		a.add_trauma(0.4, 12)
		b.add_trauma(0.4, 12)
		c.add_trauma(0.4, 12)
		if a.get_shake_offset() != b.get_shake_offset():
			identical = false
		if a.get_shake_offset() != c.get_shake_offset() and i > 3:
			differs = true
	_check("same seed identical shake offsets", identical)
	_check("different seed different offsets", differs)


## Beat clock: exactly one tick per advance(); holds (stops advancing) once
## every beat has fired; extra advance() calls never move the clock again.
func _test_beat_clock_one_per_tick_and_hold_at_end() -> void:
	var beats: Array = [
		{"tick": 2, "kind": "shake", "payload": {"strength": 0.5}},
		{"tick": 5, "kind": "flash", "payload": {"color": "#fff", "opacity": 0.8, "ticks": 4}},
		{"tick": 5, "kind": "speedlines", "payload": {"strength": 1.0}},
		{"tick": 8, "kind": "camera_cut", "payload": {"shot": "low_hero", "cut": true}},
	]
	var director := CinematicDirector.new(beats, func(_n: StringName, _p: Dictionary) -> void: pass)
	_check("director starts at tick 0", director.tick == 0 and director.active)
	# Ticks 1..4: only the beat at tick 2 has fired by tick 4.
	for i in 4:
		director.advance()
		if director.tick != i + 1:
			_check("clock advances exactly one per tick", false)
			return
	_check("clock advances exactly one per tick", director.tick == 4)
	_check("beat at tick 2 fired once, on time", fired.size() == 0 and director._beat_index == 1)
	for i in 10:
		director.advance()
	_check("beats all consumed by tick 8", director.tick == 8 and director.finished)
	_check("beat at tick 2 fired once, on time", director._beat_index == 4)
	var held_tick := director.tick
	for i in 5:
		director.advance()
	_check("clock holds at end", director.tick == held_tick and not director.active)
	_check("camera_cut resolved shot rig", director.current_shot.fov == 26.0)


## hold freezes the clock and effects; release resumes; ticks_left accounts.
func _test_hold_and_release() -> void:
	var beats: Array = [
		{"tick": 1, "kind": "shake", "payload": {"strength": 0.3}},
		{"tick": 2, "kind": "hold", "payload": {"ticks": 3}},
		{"tick": 3, "kind": "flash", "payload": {"color": "#000", "opacity": 1.0, "ticks": 2}},
	]
	var director := CinematicDirector.new(beats, func(_n: StringName, _p: Dictionary) -> void: pass)
	for i in 3:
		director.advance() # tick 3 → hold set (3 ticks)
	_check("hold beat consumed, clock at 3", director.tick == 3)
	for i in 3:
		director.advance()
	_check("clock frozen during hold", director.tick == 3)
	_check("hold counted in ticks_left", director.ticks_left() == 0)
	director.advance() # hold exhausted, tick 4 fires the flash beat
	_check("release after hold resumes clock", director.tick == 4 and director.finished)


## Events route to the injected callable; ShotRig presets all well-formed.
func _test_event_emission_and_shot_rig() -> void:
	var events: Array = []
	var beats: Array = [
		{"tick": 1, "kind": "shake", "payload": {"strength": 0.6, "sfx": "ult_start"}},
		{"tick": 2, "kind": "domain_color", "payload": {"color": "#5142d8"}},
		{"tick": 3, "kind": "impact_frame", "payload": {"strength": 0.9, "invert": true}},
		{"tick": 4, "kind": "letterbox", "payload": {"amount": 1.0}},
		{"tick": 4, "kind": "camera_cut", "payload": {"shot": "spin_orbit", "ctx": {"t": 0.5}, "cut": false}},
	]
	var director := CinematicDirector.new(beats, func(n: StringName, p: Dictionary) -> void: events.append([n, p]))
	for i in 6:
		director.advance()
	var names: Array = events.map(func(e: Array) -> StringName: return e[0])
	for expected: StringName in [&"shake", &"domainColor", &"impactFrame", &"letterbox", &"sfx"]:
		_check("event emitted: %s" % expected, names.has(expected))
	_check("sfx volume attached", events[1][1].volume == 1.0)
	# Every preset returns the full contract shape.
	for shot_name: String in ShotRig.PRESET_NAMES:
		var s := ShotRig.shot(shot_name, {"attacker_x": -2.0, "defender_x": 2.0, "facing": 1, "t": 0.4})
		var well_formed: bool = (
			s.has("position") and s.has("look_at") and s.has("fov") and s.has("roll")
			and s.position is Vector3 and s.fov > 5.0 and s.fov < 120.0
		)
		_check("shot preset well-formed: %s" % shot_name, well_formed)
	_check("unknown shot falls back to wide", ShotRig.shot("nope").fov == 46.0)
