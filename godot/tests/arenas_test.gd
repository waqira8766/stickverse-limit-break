extends SceneTree
## Headless arenas test suite (W13).
##   godot --headless --path godot -s res://tests/arenas_test.gd
##
## Proves: all 6 stages build; the platform is the spec'd 30x0.4x12 slab at
## y=0 with 6 breakable lanterns; break_lantern hides a prop; set_stage
## switches ids without leaking children; dispose is safe; ArenaThemes
## builds every theme directly.

const StageManagerScript := preload("res://scripts/arenas/stage_manager.gd")
const ArenaScript := preload("res://scripts/arenas/celestial_arena.gd")
const ThemesScript := preload("res://scripts/arenas/arena_themes.gd")
const RngScript := preload("res://scripts/core/rng.gd")

const STAGE_IDS: Array[String] = ["celestial-torii", "dragonball", "onepiece", "naruto", "jojo", "bleach"]
const THEMED_IDS: Array[String] = ["dragonball", "onepiece", "naruto", "jojo", "bleach"]

var _count := 0
var _failures := 0
var _watchdog: Timer = null
# SceneTree.root is a Window (not a Node3D), so typed parents go through
# this holder node.
var _stage_root: Node3D


func _initialize() -> void:
	print("=== arenas test ===")
	# Nodes added during _initialize() do not get NOTIFICATION_READY until
	# the tree's first iteration (same caveat as fight_test.gd), and the
	# arena/manager build in _ready(). Defer the whole run; the watchdog
	# still terminates the process if a runtime error aborts _run.
	_watchdog = Timer.new()
	_watchdog.one_shot = true
	_watchdog.wait_time = 60.0
	_watchdog.autostart = true
	_watchdog.timeout.connect(_on_watchdog)
	root.add_child(_watchdog)
	call_deferred(&"_run")


func _run() -> void:
	_stage_root = Node3D.new()
	_stage_root.name = "ArenasTestRoot"
	root.add_child(_stage_root)
	await _test_platform()
	_test_all_stages_build()
	_test_manager_break_hooks()
	_test_set_stage_no_leak()
	_test_dispose_safe()
	_test_direct_theme_build()
	_watchdog.stop()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


## Safety net: a runtime error aborts _run before quit(); this still ends
## the headless process with a failure code.
func _on_watchdog() -> void:
	print("FAIL  watchdog timeout")
	quit(1)


func _check(label: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _free_manager(manager: Variant) -> void:
	if manager == null or not is_instance_valid(manager):
		return
	manager.free()


# --- CelestialArena platform -------------------------------------------------

func _test_platform() -> void:
	var arena: Variant = ArenaScript.new()
	_stage_root.add_child(arena)
	_check("platform builds scenery", arena.get_child_count() > 0)
	_check("lantern_count is 6", arena.lantern_count() == 6)

	var body: Variant = arena.floor_collider()
	var slab_ok := false
	if body is StaticBody3D and body.get_child_count() > 0:
		var cs: Variant = body.get_child(0)
		if cs is CollisionShape3D and cs.shape is BoxShape3D:
			var box: BoxShape3D = cs.shape
			# 30 x 0.4 x 12 with the top face exactly at y = 0.
			slab_ok = box.size.is_equal_approx(Vector3(30.0, 0.4, 12.0)) \
				and absf(body.position.y + 0.2) < 0.0001
	_check("floor slab 30x0.4x12 top at y=0", slab_ok)

	var near: int = arena.nearest_breakable(0.0, 0.0, 30.0)
	_check("nearest_breakable finds a lantern", near >= 0 and near < 6)
	var rec: Variant = arena.break_lantern(near)
	var rec_ok: bool = rec is Dictionary and not (rec as Dictionary).is_empty() \
		and (rec as Dictionary).has("x") and (rec as Dictionary).has("height") and (rec as Dictionary).has("z")
	_check("break_lantern returns {x,height,z,...}", rec_ok)
	var node: Variant = arena.breakables[near]["node"]
	_check("break_lantern hides the prop", node is MeshInstance3D and not (node as MeshInstance3D).visible)
	var again: Variant = arena.break_lantern(near)
	_check("re-breaking returns {}", again is Dictionary and (again as Dictionary).is_empty())
	if rec_ok:
		var after: int = arena.nearest_breakable(float(rec["x"]), float(rec["z"]), 2.4)
		_check("nearest_breakable skips broken", after != near)
	else:
		_check("nearest_breakable skips broken", false)
	arena.update(1.0 / 60.0, 0.5)
	arena.update(1.0 / 60.0, 1.5)
	arena.dispose()
	await process_frame
	_check("platform dispose frees itself", not is_instance_valid(arena))


# --- all six stages build ----------------------------------------------------

func _test_all_stages_build() -> void:
	for id in STAGE_IDS:
		var manager: Variant = StageManagerScript.new(2, id)
		_stage_root.add_child(manager)
		var built: bool = manager.arena != null
		_check("stage builds: " + id, built)
		if built:
			_check("descriptor id: " + id, String(manager.stage_descriptor().get("id", "")) == id)
			_check("descriptor label: " + id, String(manager.stage_descriptor().get("label", "")).length() > 0)
			_check("lanterns live on stage: " + id, manager.lantern_count() == 6)
			manager.update(1.0 / 60.0, 0.25)
		manager.dispose()
		_free_manager(manager)


# --- manager break hooks -----------------------------------------------------

func _test_manager_break_hooks() -> void:
	var manager: Variant = StageManagerScript.new(2, "dragonball")
	_stage_root.add_child(manager)
	var near: int = manager.nearest_breakable(0.0, 0.0, 30.0)
	_check("manager nearest_breakable works", near >= 0)
	var rec: Variant = manager.break_lantern(near)
	_check("manager break_lantern returns record", rec is Dictionary and not (rec as Dictionary).is_empty())
	var node: Variant = manager.arena.breakables[near]["node"]
	_check("manager break hides prop", node is MeshInstance3D and not (node as MeshInstance3D).visible)
	manager.ring_bell(1.0)
	manager.follow_camera(Vector3(0.0, 3.0, 9.0))
	_check("bell + follow_camera safe", true)
	manager.dispose()
	_free_manager(manager)


# --- set_stage switching without leaks ---------------------------------------

func _test_set_stage_no_leak() -> void:
	var manager: Variant = StageManagerScript.new(2, "celestial-torii")
	_stage_root.add_child(manager)
	var core_children: int = manager.get_child_count()
	_check("core stage owns only the platform", core_children == 1 and manager.arena != null)
	_check("no theme on the core stage", manager.theme() == "")
	var arena_children: int = manager.arena.get_child_count()

	var themed_children := -1
	for id in THEMED_IDS:
		manager.set_stage(id)
		manager.update(1.0 / 60.0, 1.0)
		var children: int = manager.get_child_count()
		if themed_children < 0:
			themed_children = children
		_check("child count stable switching to " + id,
			children == themed_children and children > core_children)
		_check("platform kept across switch to " + id,
			manager.arena != null and manager.arena.get_child_count() == arena_children)
		_check("stage_id tracks: " + id, String(manager.stage_id) == id)
		_check("descriptor tracks: " + id, String(manager.stage_descriptor().get("id", "")) == id)
		_check("theme tracks: " + id, String(manager.theme()) == id)

	manager.set_stage("celestial-torii")
	_check("core switch drops the layer", manager.get_child_count() == core_children)
	_check("core switch clears the theme", manager.theme() == "")
	manager.set_stage("dragonball")
	manager.set_stage("dragonball")
	_check("same-id switch is a no-op",
		manager.get_child_count() == themed_children and String(manager.stage_id) == "dragonball")
	manager.set_stage("not-a-stage")
	_check("unknown id ignored", String(manager.stage_id) == "dragonball")
	manager.dispose()
	_free_manager(manager)


# --- dispose safety ----------------------------------------------------------

func _test_dispose_safe() -> void:
	var manager: Variant = StageManagerScript.new(2, "jojo")
	_stage_root.add_child(manager)
	manager.dispose()
	_check("dispose clears the platform", manager.get_child_count() == 0 and manager.arena == null)
	manager.dispose()
	_check("double dispose safe", true)
	manager.update(1.0 / 60.0, 2.0)
	manager.set_stage("bleach")
	manager.break_lantern(0)
	manager.nearest_breakable(0.0, 0.0, 2.4)
	_check("post-dispose calls are safe no-ops", true)
	_free_manager(manager)

	var created: Variant = StageManagerScript.create(_stage_root, 3, "bleach")
	var created_ok: bool = created != null and created.arena != null \
		and String(created.stage_id) == "bleach" and created.lantern_count() == 6
	_check("create() factory builds under parent", created_ok)
	created.dispose()
	_free_manager(created)


# --- direct ArenaThemes builds ----------------------------------------------

func _test_direct_theme_build() -> void:
	_check("atmosphere data present", ThemesScript.atmosphere("dragonball").has("sky"))
	for id in THEMED_IDS:
		var rng := RngScript.new(RngScript.hash_text("arena-theme:" + id))
		var layer: Variant = ThemesScript.build_theme(_stage_root, id, rng, 2)
		var layer_ok: bool = layer is Node3D and layer.get_child_count() >= 5
		_check("theme layer builds 5+ props: " + id, layer_ok)
		layer.update(1.0 / 60.0, 0.5)
		layer.update(1.0 / 60.0, 1.5)
		_check("theme layer ticks: " + id, true)
		layer.free()
	var neutral: Variant = ThemesScript.build_theme(_stage_root, "unknown", RngScript.new(1), 2)
	_check("unknown theme id builds neutral layer", neutral is Node3D and neutral.get_child_count() > 0)
	neutral.free()
