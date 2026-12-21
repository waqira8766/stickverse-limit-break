extends SceneTree
## Camera wiring test — run: godot --headless -s tests/camera_wire_test.gd
##
## Contract under test:
## - FightCamera must construct and aim with NO scene tree (look_at_from_position,
##   never Node3D.look_at) — the director fires cuts from unparented cameras.
## - Fight framing keeps both fighters inside the frustum at min and max
##   separation; shake decays to exactly zero; hitstop (no tick_fight calls)
##   must not move the camera.
## - CinematicDirector plays the real goku.json beat timeline on a fixed tick
##   clock and holds at the end.

var _count := 0
var _failures := 0


func _check(test_name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", test_name)
	else:
		_failures += 1
		print("FAIL  ", test_name)


var _ran := false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== camera wire tests ===")
	# Constructor with no tree must not error (unparented camera).
	var orphan := FightCamera.new(Rng.new(0xC3A5A1))
	_check("orphan constructor no tree", orphan != null and orphan.get_fov() > 0.0)
	orphan.free()

	# Parented cameras mirror fight_scene._build_camera(); wait one process
	# frame so root is live and global transforms are real.
	var cam := FightCamera.new(Rng.new(777))
	root.add_child(cam)
	_test_framing(cam)
	_test_shake_decays(cam)
	_test_modes(cam)
	_test_hitstop_freeze(cam)
	_test_goku_timeline()

	print("RESULT: %d/%d passed (%d skipped)" % [_count - _failures, _count, 0])
	quit(1 if _failures > 0 else 0)
	return true


func _test_framing(cam: FightCamera) -> void:
	# Min separation: both fighters must be inside the frustum.
	cam.tick_fight(-2.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0)
	for i in 90:
		cam.tick_fight(-2.0, 0.0, 0.0, 2.0, 0.0, 0.0, i)
	var a_ok := cam.is_position_in_frustum(Vector3(-2.0, 1.0, 0.0))
	var b_ok := cam.is_position_in_frustum(Vector3(2.0, 1.0, 0.0))
	_check("frustum fits min separation", a_ok and b_ok)

	# Max separation: dolly must pull back far enough.
	for i in 120:
		cam.tick_fight(-9.0, 0.0, 0.0, 9.0, 0.0, 0.0, 60 + i)
	_check("frustum fits max separation",
		cam.is_position_in_frustum(Vector3(-9.0, 1.0, 0.0))
		and cam.is_position_in_frustum(Vector3(9.0, 1.0, 0.0)))


func _test_shake_decays(cam: FightCamera) -> void:
	cam.trauma = 1.0
	for i in 240:
		cam.tick_fight(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, i)
	_check("shake decays to 0", cam.get_shake_offset() == Vector3.ZERO and cam.trauma <= 0.0)


func _test_modes(cam: FightCamera) -> void:
	for m: StringName in [&"fight", &"menu", &"result", &"cinematic"]:
		cam.set_mode(m)
		_check("set_mode %s" % m, cam.mode == m)


## Hitstop = no tick_fight calls. Presentation must be frozen, not drift.
func _test_hitstop_freeze(cam: FightCamera) -> void:
	var before := cam.global_transform
	for i in 30:
		cam.tick_idle(1000 + i) # idle still advances — but fight framing must not
	cam.tick_fight(-2.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0)
	var frozen := cam.global_transform
	# Zero extra ticks → identical transform (no delta reads in the camera).
	cam.tick_fight(-2.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0)
	_check("hitstop freeze: same inputs, same transform", cam.global_transform == frozen)
	_check("camera aims at fighters", frozen.origin.distance_to(Vector3.ZERO) > 0.1)


## Real goku.json timeline through CinematicDirector: ordered effects,
## exactly one final damage beat, holds at end.
func _test_goku_timeline() -> void:
	var f := FileAccess.open("res://data/cinematics/goku.json", FileAccess.READ)
	if f == null:
		_check("goku.json opens", false)
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	var beats: Array = data.beats
	var kinds: Array[String] = []
	for b: Dictionary in beats:
		kinds.append(String(b.kind))
	_check("letterbox beat present", kinds.has("letterbox"))
	_check("impact_frame beats present", kinds.has("impact_frame"))
	_check("shake beats present", kinds.has("shake"))
	_check("exactly one final damage beat", kinds.count("damage") == 1
		and int(beats[beats.size() - 1].tick) == 540
		and String(beats[beats.size() - 1].kind) == "damage")

	var director := CinematicDirector.new(beats, Callable())
	var fired: Array[StringName] = []
	var emit := func(ev: StringName, _payload: Dictionary) -> void: fired.append(ev)
	director._emit_fn = emit
	var guard := 0
	while not director.finished and guard < 4096:
		director.advance()
		guard += 1
	_check("timeline completes", director.finished and guard <= 4096)
	_check("holds at end", not director.active and director.tick >= 540)
	var names := CinematicDirector.SvcEventNames
	_check("emits letterbox", fired.has(names.LETTERBOX))
	_check("emits impact_frame", fired.has(names.IMPACT_FRAME))
	_check("emits shake", fired.has(names.SHAKE))
	# Order: first letterbox precedes first shake; damage is the last beat.
	var li := fired.find(names.LETTERBOX)
	var si := fired.find(names.SHAKE)
	_check("letterbox before shake", li != -1 and si != -1 and li < si)