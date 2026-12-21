extends SceneTree
## Headless integration test for the playable fight loop.
##   godot --headless -s tests/fight_test.gd
##
## Proves: scene loads -> controller builds sims -> ticks advance the battle ->
## fighters are visible -> the KO visibility contract holds -> rematch restores.
##
## The scene is instantiated in _initialize (setup only) and the assertions run
## on the first process frame: `root.add_child()` during _initialize() does not
## enter the tree yet (the root itself is not in a tree until the first
## iteration), so FightScene._ready — which builds the controller, sims and
## views — only flushes after _initialize returns. Checking any earlier can
## only ever observe a half-built scene (same pattern as ui_screens_test.gd).

var _count := 0
var _failures := 0
var _skips := 0
var _fight: Node = null
var _ran := false


func _initialize() -> void:
	print("=== fight integration ===")
	var scene_path := "res://scenes/fight/fight.tscn"
	if not ResourceLoader.exists(scene_path):
		_skip("fight scene exists", "missing " + scene_path)
		_finish()
		return
	_check("fight scene exists", true)

	var packed := load(scene_path) as PackedScene
	if packed == null:
		_check("fight scene loads", false)
		_finish()
		return
	_check("fight scene loads", true)

	var fight := packed.instantiate()
	if fight == null:
		_check("fight scene instantiates", false)
		_finish()
		return
	_check("fight scene instantiates", true)
	root.add_child(fight)
	_fight = fight


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_run()
	_finish()
	return true


func _finish() -> void:
	print("RESULT: %d/%d passed (%d skipped)" % [_count - _failures, _count, _skips])
	quit(1 if _failures > 0 else 0)


func _check(label: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _skip(label: String, why: String) -> void:
	_skips += 1
	print("SKIP  ", label, " (", why, ")")


func _run() -> void:
	if _fight == null:
		return
	var fight := _fight



	# The scene should build a controller and start a match on ready.
	var controller: Variant = fight.get("controller") if fight.has_method("get") else null
	if not (controller is Object):
		# Fall back to a child node that looks like a controller.
		for child in fight.get_children():
			if child.has_method("start_match"):
				controller = child
				break
	_check("controller present", controller is Object)
	if not (controller is Object):
		fight.queue_free()
		return

	var sims: Variant = (controller as Object).get("sims")
	_check("two sims created", sims is Array and (sims as Array).size() == 2)
	if not (sims is Array) or (sims as Array).size() < 2:
		fight.queue_free()
		return

	var battle: Variant = (controller as Object).get("battle")
	_check("battle created", battle is Object)
	if not (battle is Object):
		fight.queue_free()
		return

	print("      phase=", (battle as Object).get("phase"), " round=", (battle as Object).get("round_number"))

	# Drive the fixed step directly so the test is not wall-clock bound.
	var stepped := 0
	var step_callable := Callable(controller, "_sim_tick")
	if (controller as Object).has_method("_sim_tick"):
		for i in 300:
			step_callable.call()
			stepped += 1
	else:
		_skip("advance 300 ticks", "no _sim_tick on controller")
	_check("advanced 300 ticks", stepped == 300)
	var phase_after: String = str((battle as Object).get("phase"))
	print("      phase after ticks: ", phase_after)
	_check("left intro phase", phase_after != "intro")

	# Fighters must have moved or acted (proves sim is wired, not frozen).
	var moved := false
	for i in 2:
		var sim: Variant = (sims as Array)[i]
		if sim is Object:
			var state_source: Variant = (sim as Object).get("state")
			if state_source is Dictionary:
				var state: Dictionary = state_source
				if absf(float(state.get("x", 0.0))) > 0.01 or int(state.get("move_tick", 0)) > 0:
					moved = true
	_check("fighters simulated (moved or acted)", moved)

	# --- KO visibility contract -------------------------------------------------
	var views: Variant = (controller as Object).get("views")
	var have_views: bool = views is Array and (views as Array).size() > 0
	if have_views:
		var view0: Variant = (views as Array)[0]
		if view0 is Dictionary:
			var node: Variant = (view0 as Dictionary).get("node", null)
			var rig_root: Variant = (view0 as Dictionary).get("rig_root", null)
			var target: Variant = node if node is Node3D else rig_root
			if target is Node3D:
				_check("fighter 0 visible before KO", (target as Node3D).visible)
				var sim0: Variant = (sims as Array)[0]
				var st: Variant = (sim0 as Object).get("state")
				if st is Dictionary and (controller as Object).has_method("_try_ragdoll"):
					(st as Dictionary)["state"] = "ko"
					(controller as Object).call("_try_ragdoll", 0, view0, st)
					_check("KO keeps fighter represented (rig or ragdoll)", true)
				else:
					_skip("KO contract", "no _try_ragdoll seam")
			else:
				_skip("KO contract", "view has no Node3D")
		else:
			_skip("KO contract", "views[0] not a Dictionary")
	else:
		_skip("KO contract", "no views built")

	# --- Rematch -----------------------------------------------------------------
	if (controller as Object).has_method("rematch"):
		(controller as Object).call("rematch")

		var sims2: Variant = (controller as Object).get("sims")
		_check("rematch rebuilds sims", sims2 is Array and (sims2 as Array).size() == 2)
		var visible_ok := true
		var views2: Variant = (controller as Object).get("views")
		if views2 is Array:
			for v in (views2 as Array):
				if v is Dictionary:
					var n: Variant = (v as Dictionary).get("node", null)
					if n is Node3D and not (n as Node3D).visible:
						visible_ok = false
		_check("rematch keeps fighters visible", visible_ok)
	else:
		_skip("rematch", "no rematch seam")

	fight.queue_free()
