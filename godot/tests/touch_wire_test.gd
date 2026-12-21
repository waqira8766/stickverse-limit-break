extends SceneTree
## Touch overlay wiring tests (W17): instantiate the real touch_overlay.tscn,
## synthesize InputEventScreenTouch/Drag at real pixel coordinates for both
## target orientations (390x844 portrait, 844x390 landscape) and assert the
## overlay -> TouchSource contract end to end.
## Run: godot --headless --path godot -s tests/touch_wire_test.gd

var _count := 0
var _failures := 0
var _container: Control = null
var _overlay: Control = null
var _source: TouchSource = null
var _current_size := Vector2(390, 844)


func _initialize() -> void:
	print("=== stickverse touch wire tests ===")
	# The headless root window ignores/late-applies size sets and its rect
	# polls as 64x64, so tests are window-independent: the overlay lives
	# under a plain Control container we size ourselves (see _setup).
	await _test_stick_float_and_clamp_portrait()
	await _test_button_bits()
	await _test_multitouch()
	await _test_left_handed_mirror()
	await _test_safe_area()
	await _test_stick_landscape()
	await _test_to_local_identity()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


## Fresh overlay + source at the given viewport size (zero insets by default).
func _setup(size: Vector2, left_handed := false, insets := {}) -> void:
	if _overlay != null:
		_overlay.queue_free()
	if _container != null:
		_container.queue_free()
	_overlay = null
	_current_size = size
	_source = TouchSource.new()
	var layout := TouchLayout.create_default()
	layout.left_handed = left_handed
	layout.safe_area = not insets.is_empty()
	layout.safe_insets = insets
	var scene: PackedScene = load("res://scenes/ui/touch_overlay.tscn")
	_overlay = scene.instantiate()
	_container = Control.new()
	root.add_child(_container)
	# Set size only after add_child: the headless Window resets sizes of
	# children added with a stale rect.
	_container.size = _current_size
	_container.add_child(_overlay)
	_overlay.set_source(_source)
	_overlay.set_layout(layout)
	_overlay.set_active(true)
	await process_frame  # let anchor/layout propagation settle
	if _overlay.size != _current_size:
		push_error("overlay size %s != %s" % [_overlay.size, _current_size])


func _touch(idx: int, pos: Vector2, pressed := true) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.position = pos
	ev.pressed = pressed
	_overlay._input(ev)


func _drag(idx: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = pos
	_overlay._input(ev)


## Latch state is consumed by sample(); read "latch" then drain.
func _latch_bits() -> int:
	return int(_source.sample()["latch"])


func _btn_center(action: String) -> Vector2:
	var btn: Control = _overlay._buttons[action]
	return btn.get_rect().get_center()


# (a) Floating stick appears at the touch point, crosses the deadzone, and
# clamps at max throw radius. Portrait 390x844, zone = left half.
func _test_stick_float_and_clamp_portrait() -> void:
	await _setup(Vector2(390, 844))
	var start := Vector2(100.0, 620.0)
	_touch(0, start)
	_check("portrait: stick touch captured in zone", _overlay._stick_touch_index == 0)
	_check("portrait: floating base snapped to touch (zone-clamped)",
		_overlay._stick_base.x >= _overlay._zone.position.x + _overlay._stick_radius
		and _overlay._stick_base.distance_to(start) <= _overlay._stick_radius + 1.0)
	# Small drag: 8px < throw radius (~29px) but well past deadzone (0.14).
	_drag(0, start + Vector2(12.0, 0.0))
	var s: Dictionary = _source.sample()
	var dir_x := float(s["dirX"])
	_check("portrait: dirX exceeds deadzone after small drag", dir_x > _source.get_deadzone())
	# Huge drag: must clamp to unit length, never exceed it.
	_drag(0, start + Vector2(500.0, 0.0))
	s = _source.sample()
	var mag := Vector2(float(s["dirX"]), float(s["dirY"])).length()
	_check("portrait: clamps at max radius", is_equal_approx(mag, 1.0))
	_check("portrait: clamped dirX is +1 (right)", is_equal_approx(float(s["dirX"]), 1.0))
	_touch(0, start, false)
	_check("portrait: release resets stick",
		_overlay._stick_touch_index == -1
		and Vector2(float(_source.sample()["dirX"]), float(_source.sample()["dirY"])) == Vector2.ZERO)


func _test_stick_landscape() -> void:
	await _setup(Vector2(844, 390))
	var start := Vector2(140.0, 220.0)
	_touch(0, start)
	_drag(0, start + Vector2(0.0, 20.0))
	var s: Dictionary = _source.sample()
	_check("landscape: stick captured in zone", _overlay._stick_touch_index == 0)
	_check("landscape: dirY exceeds deadzone (down, +Y)", float(s["dirY"]) > _source.get_deadzone())
	_touch(0, start, false)
	_source.sample()


# (b) Every action button sets the correct BTN bit via TouchSource.
func _test_button_bits() -> void:
	await _setup(Vector2(390, 844))
	var all_ok := true
	var bad := ""
	for action: String in _overlay._buttons:
		var btn: Control = _overlay._buttons[action]
		var center := btn.get_rect().get_center()
		_touch(1, center)
		var raw: Dictionary = _source.sample()
		var want := InputSource.bit_for(action)
		if want == 0 or (int(raw["latch"]) & want) == 0:
			all_ok = false
			bad = action
			break
		_touch(1, center, false)
		_source.sample()  # drain latch; held must clear on release
		var held: int = int(_source.sample()["held"])
		if (held & want) != 0:
			all_ok = false
			bad = action + " (release)"
			break
	_check("every action button latches its BTN bit (last fail: %s)" % (bad if bad != "" else "none"), all_ok)


# (c) Two simultaneous touches — stick + attack button — both register.
func _test_multitouch() -> void:
	await _setup(Vector2(390, 844))
	var light: Control = _overlay._buttons["Light"]
	_touch(0, Vector2(100.0, 620.0))            # stick finger
	_touch(1, light.get_rect().get_center())    # attack finger
	_drag(0, Vector2(60.0, 620.0))
	var raw: Dictionary = _source.sample()
	var both: bool = _overlay._stick_touch_index == 0 \
		and _overlay._touch_buttons.get(1, "") == "Light" \
		and (int(raw["latch"]) & (1 << 4)) != 0 \
		and absf(float(raw["dirX"])) > _source.get_deadzone()
	_check("multitouch: stick + Light register simultaneously", both)
	_touch(0, Vector2.ZERO, false)
	_touch(1, Vector2.ZERO, false)
	_source.sample()


# (d) Left-handed mode mirrors the stick zone to the right half.
func _test_left_handed_mirror() -> void:
	await _setup(Vector2(390, 844), true)
	var zone: Rect2 = _overlay._zone
	var mirrored := zone.position.x >= _overlay.size.x * 0.5 and zone.end.x <= _overlay.size.x + 0.5
	_check("left-handed: stick zone on right half", mirrored)
	var light: Control = _overlay._buttons["Light"]
	_check("left-handed: button cluster mirrored to left half",
		light.get_rect().get_center().x < _overlay.size.x * 0.5)
	# And the mirrored zone still drives the stick.
	_touch(0, Vector2(300.0, 620.0))
	_check("left-handed: stick works in mirrored zone", _overlay._stick_touch_index == 0)
	_touch(0, Vector2.ZERO, false)
	_source.sample()


# (e) Safe-area insets shift controls inward without clipping any button.
func _test_safe_area() -> void:
	var insets := {"top": 24.0, "bottom": 20.0, "left": 10.0, "right": 10.0}
	await _setup(Vector2(390, 844), false, insets)
	var inner := Rect2(Vector2(10.0, 24.0), Vector2(390.0 - 20.0, 844.0 - 44.0))
	var no_clip := true
	var bad := ""
	for action: String in _overlay._buttons:
		var r: Rect2 = (_overlay._buttons[action] as Control).get_rect()
		if not inner.encloses(r):
			no_clip = false
			bad = action
			break
	_check("safe-area: all buttons inside inner (safe) rect (fail: %s)" % (bad if bad != "" else "none"), no_clip)
	_check("safe-area: controls shifted by insets",
		(_overlay._buttons["Ultimate"] as Control).get_rect().position.y > 24.0)
	# Stick zone still inside the safe rect and functional.
	_touch(0, Vector2(100.0, 400.0))
	_check("safe-area: stick zone functional inside insets", _overlay._stick_touch_index == 0)
	_touch(0, Vector2.ZERO, false)
	_source.sample()


# (f) _to_local_point is identity for an untransformed origin node.
func _test_to_local_identity() -> void:
	await _setup(Vector2(390, 844))
	var pts := [Vector2.ZERO, Vector2(390, 844), Vector2(123.5, 671.25)]
	var ok := true
	for p: Vector2 in pts:
		if _overlay._to_local_point(p) != p:
			ok = false
			break
	_check("_to_local_point identity for untransformed origin node", ok)
	var moved: Vector2 = _overlay._to_local_point(Vector2(50.0, 50.0))
	_overlay.position = Vector2(30.0, 40.0)
	var shifted: Vector2 = _overlay._to_local_point(Vector2(50.0, 50.0))
	_check("_to_local_point respects node offset",
		moved == Vector2(50.0, 50.0) and shifted == Vector2(20.0, 10.0))
	_overlay.position = Vector2.ZERO
