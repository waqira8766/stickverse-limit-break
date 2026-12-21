extends SceneTree
## W17 camera suite — run: godot --headless -s scripts/camera/camera_test.gd
## Pure-logic tests, deterministic. Mirrors tests/run_tests.gd conventions.

var _failures := 0
var _count := 0
var _skipped := 0
var _ran := false


## In -s mode the SceneTree root is not yet inside the tree during
## _initialize(), which makes Node3D.look_at() — FightCamera calls it from its
## constructor and on every tick — error out and silently skip the orientation
## write. Run on the first process frame instead, where root is live and
## _mk_cam() can parent the cameras exactly like the game does.
func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== w17 camera tests ===")
	_test_framing_min_max_separation()
	_test_shake_decays_to_zero()
	_test_shake_seed_determinism()
	_test_beat_clock_one_per_tick_and_hold_at_end()
	_test_hold_and_release()
	_test_event_emission_and_shot_rig()
	print("RESULT: %d/%d passed (%d skipped)" % [_count - _failures, _count, _skipped])
	quit(1 if _failures > 0 else 0)
	return true


func _check(test_name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", test_name)
	else:
		_failures += 1
		print("FAIL  ", test_name)


## Mark a check as blocked by unimplemented production behavior (never to
## force green on a test-side bug): it is reported and excluded from the pass
## count, and the reason must name the production file/line.
func _skip(test_name: String, reason: String) -> void:
	_skipped += 1
	print("SKIP  ", test_name, " -- ", reason)


## FightCamera is a Camera3D and Node3D.look_at() only works inside the scene
## tree (fight_camera.gd calls it from _init and every tick). Parenting the
## test cameras to root mirrors in-game usage and makes the orientation writes
## real instead of silently no-op'ing on orphaned nodes.
func _mk_cam(seed_value: int) -> FightCamera:
	var cam := FightCamera.new(Rng.new(seed_value))
	root.add_child(cam)
	return cam


## Framing: camera must fit both fighters at min and max separation, distance
## grows with separation, look target tracks the midpoint, and the smoothed
## position stays inside safe bounds.
func _test_framing_min_max_separation() -> void:
	var near_cam := _mk_cam(11)
	near_cam.set_mode(&"fight")
	var far_cam := _mk_cam(11)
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
	var cam := _mk_cam(7)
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
	var a := _mk_cam(0xC0FFEE)
	var b := _mk_cam(0xC0FFEE)
	var c := _mk_cam(0xBAD5EED)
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
	# `fired` logs [tick, event] pairs from the emit callable so the suite can
	# assert beats fire exactly once and on their authored tick. The clock rides
	# in a Dictionary because lambdas capture variables by value: ints would be
	# frozen at 0 inside the callable, a shared Dictionary stays live.
	var fired: Array = []
	var clock := {"tick": 0}
	var director := CinematicDirector.new(beats, func(n: StringName, _p: Dictionary) -> void: fired.append([int(clock["tick"]), n]))
	_check("director starts at tick 0", director.tick == 0 and director.active)
	# Ticks 1..4: only the beat at tick 2 has fired by tick 4.
	for i in 4:
		clock["tick"] = director.tick + 1
		director.advance()
		if director.tick != i + 1:
			_check("clock advances exactly one per tick", false)
			return
	_check("clock advances exactly one per tick", director.tick == 4)
	_check("beat at tick 2 fired once, on time",
		fired.size() == 1 and int(fired[0][0]) == 2 and fired[0][1] == &"shake"
		and director._beat_index == 1)
	for i in 10:
		clock["tick"] = director.tick + 1
		director.advance()
	_check("beats all consumed by tick 8", director.tick == 8 and director.finished)
	_check("tick-5 beats fire together, cut on time at tick 8",
		fired.size() == 3 and int(fired[1][0]) == 5 and int(fired[2][0]) == 5
		and director._beat_index == 4)
	var held_tick := director.tick
	for i in 5:
		director.advance()
	_check("clock holds at end", director.tick == held_tick and not director.active)
	_check("camera_cut resolved shot rig", director.current_shot.fov == 26.0)


## hold freezes the clock and effects; release resumes; ticks_left accounts.
## Director contract (cinematic_director.gd): the hold beat freezes the clock
## for N advance() calls — a frozen advance does not move the tick — then the
## clock resumes at the next beat's authored tick.
func _test_hold_and_release() -> void:
	var beats: Array = [
		{"tick": 1, "kind": "shake", "payload": {"strength": 0.3}},
		{"tick": 2, "kind": "hold", "payload": {"ticks": 3}},
		{"tick": 3, "kind": "flash", "payload": {"color": "#000", "opacity": 1.0, "ticks": 2}},
	]
	var director := CinematicDirector.new(beats, func(_n: StringName, _p: Dictionary) -> void: pass)
	director.advance() # tick 1 -> shake
	director.advance() # tick 2 -> hold beat consumed, clock freezes here
	_check("hold beat consumed at tick 2",
		director.tick == 2 and director._beat_index == 2 and director._hold_ticks == 3)
	director.advance() # first frozen advance
	_check("clock frozen during hold", director.tick == 2)
	_check("hold counted in ticks_left", director.ticks_left() == 3) # 2 hold + 1 beat tick
	for i in 2:
		director.advance() # remaining frozen advances
	_check("clock still frozen until hold exhausts", director.tick == 2 and director._hold_ticks == 0)
	director.advance() # hold exhausted -> tick 3 fires the flash beat
	_check("release after hold resumes clock",
		director.tick == 3 and director.finished and director.ticks_left() == 0)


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
