extends SceneTree
## W13 arena verification — run headless:
##   godot --headless --path godot -s res://scripts/arenas/arena_test.gd
##
## Covers the worker contract: all 6 stages build without errors, a lantern
## break emits Names.VFX {kind:"lantern_break"} and hides the prop, and theme
## switches dispose the previous layer (child counts stay stable and the same
## theme rebuilt later is identical). Rendering is headless, so checks are
## structural (node graphs, events, atmosphere state), never pixel output.

const StageManagerScript := preload("res://scripts/arenas/stage_manager.gd")
const ArenaScript := preload("res://scripts/arenas/celestial_arena.gd")
const ArenaThemesScript := preload("res://scripts/arenas/arena_themes.gd")
const EventBus := preload("res://scripts/core/event_bus.gd")

const ALL_STAGES := ["celestial-torii", "dragonball", "onepiece", "naruto", "jojo", "bleach"]

var _failures := 0
var _count := 0


func _initialize() -> void:
	print("=== W13 arena tests ===")
	_run()


func _run() -> void:
	var bus := root.get_node_or_null("SvcEvents") as EventBus
	if bus == null:
		push_error("[arena_test] SvcEvents autoload missing")
		quit(1)
		return

	# --- catalogue sanity (no node building yet).
	_check("stage ids valid", StageManagerScript.is_stage_id("celestial-torii") and StageManagerScript.is_stage_id("bleach"))
	_check("bogus stage rejected", not StageManagerScript.is_stage_id("namek"))
	_check("atmosphere table ported",
		float(ArenaThemesScript.get_atmosphere("naruto")["fog"]["near"]) == 38.0
		and ArenaThemesScript.get_atmosphere("dragonball")["sky"]["top"] == "#241433")

	# --- core stage builds.
	var mgr := StageManagerScript.new()
	mgr.quality = 1
	mgr.initial_stage = "celestial-torii"
	root.add_child(mgr)
	await process_frame
	_check("core stage builds", mgr.stage_id == "celestial-torii" and is_instance_valid(mgr.arena))
	_check("platform present on core", mgr.get_child_count() == 1 and mgr.theme_layer == null)
	_check("descriptor shape", mgr.stage_descriptor()["name"] == "Celestial Torii"
		and mgr.stage_descriptor()["universe"] == "limit-break"
		and str(mgr.stage_descriptor()["palette"]).length() > 0)
	_check("collision floor exists", mgr.arena.floor_collider() != null)
	_check("lanterns exported", mgr.arena.lantern_transforms.size() == 4 and mgr.arena.breakables.size() == 4)
	mgr.update(1.0 / 60.0, 0.0)
	for i in 30:
		mgr.update(1.0 / 60.0, 0.1 * float(i))
	_check("core update stable", true)

	# --- lantern break: emits VFX event and hides the prop.
	var hits: Array = []
	bus.subscribe(EventBus.Names.VFX, func(payload: Dictionary) -> void:
		hits.append(payload))
	var idx := mgr.nearest_breakable(-7.2, -2.2, 2.4)
	_check("nearest lantern found", idx >= 0)
	var lantern: Dictionary = mgr.arena.breakables[idx]
	_check("lantern visible before break", bool(lantern["node"].visible))
	mgr.break_lantern(idx)
	_check("lantern_break emitted", hits.size() == 1 and hits[0]["kind"] == "lantern_break")
	_check("event payload fields", float(hits[0]["x"]) == float(lantern["x"])
		and float(hits[0]["z"]) == float(lantern["z"])
		and (hits[0]["palette"] as Array).size() == 3)
	_check("prop hidden after break", not bool(lantern["node"].visible))
	mgr.break_lantern(idx)
	_check("re-break ignored", hits.size() == 1)
	_check("broken lantern skipped", mgr.nearest_breakable(-7.2, -2.2, 2.4) != idx)

	# --- all six stages build; child counts stay stable across switches.
	var baseline_children := mgr.get_child_count()
	var expected := 1
	for id: String in ALL_STAGES:
		mgr.set_stage(id)
		expected = 1 if id == "celestial-torii" else 2
		_check("stage switch to %s" % id, mgr.stage_id == id and mgr.get_child_count() == expected)
		mgr.update(1.0 / 60.0, 1.0)
	mgr.set_stage("namek")
	_check("unknown id is a no-op", mgr.stage_id == "bleach")

	# --- theme rebuild determinism + disposal of the previous layer.
	mgr.set_stage("dragonball")
	var db_layer: Node3D = mgr.theme_layer
	var db_count := _count_nodes(db_layer)
	_check("dragonball layer populated", db_count > 6)
	mgr.set_stage("jojo")
	_check("previous layer freed", not is_instance_valid(db_layer))
	_check("jojo layer populated", _count_nodes(mgr.theme_layer) > 6 and mgr.theme_layer != db_layer)
	mgr.set_stage("dragonball")
	_check("theme rebuild identical", _count_nodes(mgr.theme_layer) == db_count)
	_check("manager children stable", mgr.get_child_count() == baseline_children + 1)

	# --- fog/sky retint with restore on return to core.
	mgr.set_stage("celestial-torii")
	var env: Environment = mgr.arena.environment
	var sky: ProceduralSkyMaterial = mgr.arena.sky_material
	var core_fog: Color = env.fog_light_color
	var core_top: Color = sky.sky_top_color
	mgr.set_stage("bleach")
	_check("fog retinted by theme", env.fog_light_color != core_fog and sky.sky_top_color != core_top)
	mgr.set_stage("celestial-torii")
	_check("fog restored", env.fog_light_color == core_fog)
	_check("sky restored", sky.sky_top_color == core_top)

	# --- two managers with the same seed build identical platforms.
	var mgr_b := StageManagerScript.new()
	mgr_b.quality = 1
	root.add_child(mgr_b)
	await process_frame
	var same := mgr.arena.lantern_transforms.size() == mgr_b.arena.lantern_transforms.size()
	if same:
		for i in mgr.arena.lantern_transforms.size():
			if mgr.arena.lantern_transforms[i] != mgr_b.arena.lantern_transforms[i]:
				same = false
				break
	_check("platform deterministic across builds", same)

	# --- teardown.
	mgr.dispose()
	mgr_b.dispose()
	await process_frame
	_check("managers disposed", not is_instance_valid(mgr) and not is_instance_valid(mgr_b))
	_check("root restored", root.get_node_or_null("StageManager") == null)

	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(label: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _count_nodes(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var total := 1
	for child: Node in node.get_children():
		total += _count_nodes(child)
	return total
