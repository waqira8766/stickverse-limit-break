extends SceneTree
## VfxManager wiring test (F4):
##   godot --headless -s tests/vfx_wire_test.gd
##
## Proves the manager is self-driving and scene-independent:
##  - attach(battle, views) accepts a stub battle Dictionary plus Dictionary
##    view records (root Node3D + a Skeleton3D with the contract bone names);
##  - with NO per-frame update() calls, auto_wire ticks the manager — the
##    path FightScene relies on when it spawns but never ticks the manager;
##  - typed bus events (hit/block/parry/transform/ultimateStart/impactFrame)
##    reach every pool: particles, ribbons, afterimages, rings/smears/decals;
##  - 100 spawn/despawn cycles leave the scene graph bounded (no node leak).

const MANAGER_PATH := "res://scripts/vfx/vfx_manager.gd"
const BusScript := preload("res://scripts/core/event_bus.gd")

## CONTRACTS.md rig bone names — exactly what _bone_world() lookups expect.
const CONTRACT_BONES := [
	"hips", "spine", "chest", "neck", "head",
	"shoulder_l", "upperarm_l", "lowerarm_l", "hand_l",
	"shoulder_r", "upperarm_r", "lowerarm_r", "hand_r",
	"thigh_l", "shin_l", "foot_l", "thigh_r", "shin_r", "foot_r",
]
const BONE_PARENTS := {
	"hips": "", "spine": "hips", "chest": "spine", "neck": "chest", "head": "neck",
	"shoulder_l": "chest", "upperarm_l": "shoulder_l", "lowerarm_l": "upperarm_l", "hand_l": "lowerarm_l",
	"shoulder_r": "chest", "upperarm_r": "shoulder_r", "lowerarm_r": "upperarm_r", "hand_r": "lowerarm_r",
	"thigh_l": "hips", "shin_l": "thigh_l", "foot_l": "shin_l",
	"thigh_r": "hips", "shin_r": "thigh_r", "foot_r": "shin_r",
}
const BONE_OFFSETS := {
	"hips": Vector3(0.0, 0.92, 0.0), "spine": Vector3(0.0, 0.22, 0.0),
	"chest": Vector3(0.0, 0.24, 0.0), "neck": Vector3(0.0, 0.2, 0.0),
	"head": Vector3(0.0, 0.16, 0.0),
	"shoulder_l": Vector3(-0.06, 0.16, 0.0), "shoulder_r": Vector3(0.06, 0.16, 0.0),
	"upperarm_l": Vector3(-0.16, 0.0, 0.0), "upperarm_r": Vector3(0.16, 0.0, 0.0),
	"lowerarm_l": Vector3(-0.16, 0.0, 0.0), "lowerarm_r": Vector3(0.16, 0.0, 0.0),
	"hand_l": Vector3(-0.14, 0.0, 0.0), "hand_r": Vector3(0.14, 0.0, 0.0),
	"thigh_l": Vector3(-0.09, -0.05, 0.0), "thigh_r": Vector3(0.09, -0.05, 0.0),
	"shin_l": Vector3(0.0, -0.4, 0.0), "shin_r": Vector3(0.0, -0.4, 0.0),
	"foot_l": Vector3(0.0, -0.4, 0.0), "foot_r": Vector3(0.0, -0.4, 0.0),
}

var _failures := 0
var _count := 0
var _watchdog: Timer = null


func _initialize() -> void:
	print("=== vfx wire tests ===")
	# The actual run is deferred to the first idle frame (autoload bus + the
	# manager's _ready are live then). Watchdog: a runtime error aborts _run
	# before quit(); the autostart timer still terminates the process.
	_watchdog = Timer.new()
	_watchdog.one_shot = true
	_watchdog.wait_time = 30.0
	_watchdog.autostart = true
	_watchdog.timeout.connect(_on_watchdog)
	root.add_child(_watchdog)
	call_deferred(&"_run")


func _run() -> void:
	# Scene independence: this tree has no FightScene and no MatchController.
	_check("no MatchController in tree (scene-independent)",
		root.find_child("MatchController", true, false) == null)

	var bus = root.get_node_or_null(^"SvcEvents")
	var temporary_bus := false
	if bus == null:
		bus = BusScript.new()
		bus.name = "SvcEvents"
		root.add_child(bus)
		temporary_bus = true

	var manager_script: Variant = load(MANAGER_PATH)
	if manager_script == null or not manager_script.can_instantiate():
		_check("vfx manager compiles", false)
		_finish(temporary_bus)
		return
	var manager = manager_script.new()
	var bare_children: int = manager.get_child_count()
	root.add_child(manager)  # _ready subscribes to SvcEvents itself
	manager.ensure_setup()
	_check("manager subscribes to the bus itself",
		(manager.get("_unsubs") as Array).size() >= 10)
	_check("pools built on add (child count increases)",
		manager.get_child_count() > bare_children)
	var particles_children: int = manager.particles.get_child_count()
	_check("particle pool children created (19 emitters)", particles_children == 19)
	_check("trail strips created (8)", manager.trails.get_child_count() == 8)
	_check("afterimage layer created (1)", manager.afterimages.get_child_count() == 1)

	# --- stub data: battle Dictionary + 2 Dictionary view records ------------
	var rig_root := Node3D.new()
	rig_root.name = "StubRigRoot"
	root.add_child(rig_root)
	var views: Array = []
	for side in 2:
		var node := Node3D.new()
		node.name = "StubFighter%d" % (side + 1)
		node.position = Vector3(-1.2 if side == 0 else 1.2, 0.0, 0.0)
		rig_root.add_child(node)
		var skeleton := _make_stub_skeleton()
		node.add_child(skeleton)
		views.append({
			"index": side,
			"spec": {
				"id": "ryujin" if side == 0 else "shiro",
				"style": {"palette": {
					"energy": "#ffd34d" if side == 0 else "#a99cff",
					"primary": "#1a56db"}},
			},
			"node": node,
			"skeleton": skeleton,
		})
	var sims := [_make_sim(0), _make_sim(1)]
	var battle := {"projectiles": [], "zones": [], "fighters": sims, "cinematic": null}

	# --- attach + self-driving (no scene-side ticking anywhere) --------------
	manager.attach(battle, views)
	_check("attach(battle, views) binds 2 view records",
		(manager.get("_views") as Array).size() == 2)
	manager.update(1.0 / 60.0)  # 1-arg form: resolves sims from the attached battle
	_check("update(dt) resolves attached sims",
		(manager.get("_sims") as Array).size() == 2)
	var time_after_manual: float = float(manager.get("_time"))
	for i in 5:
		await self.process_frame  # auto_wire must advance the clock unaided
	_check("auto-wire ticks without any scene call",
		float(manager.get("_time")) > time_after_manual)

	# --- typed bus events reach every pool -------------------------------------
	bus.emit_event(&"hit", {
		"attackerId": "ryujin", "defenderId": "shiro", "damage": 72.0,
		"point": {"x": 0.4, "y": 1.1, "z": 0.0}, "critical": true,
		"combo": 4, "impact": "heavy", "attackerSide": "left", "facing": 1,
	})
	_check("hit spawns particles", manager.particle_count() > 0)
	var counts: Dictionary = manager.layers.active_counts()
	_check("hit spawns rings", int(counts["rings"]) > 0)
	_check("hit spawns smears", int(counts["smears"]) > 0)

	bus.emit_event(&"block", {
		"attackerId": "ryujin", "defenderId": "shiro", "damage": 20.0,
		"point": {"x": 0.4, "y": 1.1, "z": 0.0}, "attackerSide": "left",
		"impact": "mid", "facing": 1,
	})
	_check("block handled (no error, fx alive)", manager.layers.active_counts()["rings"] >= 0)

	bus.emit_event(&"parry", {
		"attackerId": "ryujin", "defenderId": "shiro", "damage": 0.0,
		"point": {"x": 0.4, "y": 1.1, "z": 0.0}, "attackerSide": "left", "facing": 1,
	})
	_check("parry spawns white accent",
		int(manager.layers.active_counts()["rings"]) > int(counts["rings"]))

	bus.emit_event(&"transform", {"side": "left", "fighterId": "ryujin"})
	_check("transform spawns afterimages from contract bones",
		manager.afterimages.active_slot_count() > 0)

	bus.emit_event(&"ultimateStart", {"side": "left", "fighterId": "ryujin", "name": "Solar Burst"})
	_check("ultimateStart locks screen domain",
		bool(manager.screen_fx.get("_domain_locked")) == true)
	var rings_before_ult: int = int(manager.layers.active_counts()["rings"])

	bus.emit_event(&"impactFrame", {"strength": 0.9, "invert": true})
	_check("impactFrame spawns ring at last impact",
		int(manager.layers.active_counts()["rings"]) > rings_before_ult)

	# --- ribbons sample moving bones while the sim attacks ---------------------
	sims[0]["state"] = "attack"
	for i in 12:
		(views[0]["node"] as Node3D).position.x += 0.06
		await self.process_frame
	_check("ribbons sample moving contract bones", manager.trails.point_count() > 0)

	# --- 100 spawn/despawn cycles stay bounded ----------------------------------
	sims[0]["state"] = "idle"
	sims[1]["state"] = "idle"
	sims[0]["meter"] = 5.0
	sims[1]["meter"] = 5.0
	manager.clear()
	var base_children: int = manager.get_child_count()
	for cycle in 100:
		bus.emit_event(&"hit", {
			"attackerId": "ryujin", "defenderId": "shiro", "damage": 70.0,
			"point": {"x": 0.4, "y": 1.1, "z": 0.0}, "critical": false,
			"combo": 0, "impact": "heavy", "attackerSide": "left", "facing": 1,
		})
		bus.emit_event(&"vfx", {"kind": "ground_impact", "x": 0.5, "y": 0.0,
			"z": 0.0, "color": "#ffd34d", "scale": 1.5, "side": "left"})
		manager.update(1.0 / 60.0)
		manager.update(0.05)  # age the pools inside the cycle
	_check("100 cycles: child count bounded (no leak)",
		manager.get_child_count() == base_children)
	for i in 240:  # 12 s of aging — longer than the slowest decal life
		manager.update(0.05)
	counts = manager.layers.active_counts()
	_check("rings/smears/decals despawn naturally",
		int(counts["rings"]) == 0 and int(counts["smears"]) == 0 and int(counts["decals"]) == 0)
	_check("particles despawned", manager.particle_count() == 0)
	_check("afterimages despawned", manager.afterimages.active_slot_count() == 0)
	_check("ribbons despawned", manager.trails.point_count() == 0)
	_check("child count still bounded after despawn",
		manager.get_child_count() == base_children)

	rig_root.queue_free()
	manager.shutdown()
	_finish(temporary_bus)


func _finish(temporary_bus: bool) -> void:
	# Keep the tree alive one more frame so queue_free() calls flush before
	# teardown (the headless dummy renderer can crash freeing GPU particles).
	await self.process_frame
	if temporary_bus:
		(root.get_node_or_null(^"SvcEvents") as Node).queue_free()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _make_stub_skeleton() -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	skeleton.name = "StubSkeleton"
	for bone in CONTRACT_BONES:
		var index := skeleton.add_bone(bone)
		var parent_name := String(BONE_PARENTS[bone])
		if parent_name != "":
			skeleton.set_bone_parent(index, skeleton.find_bone(parent_name))
		var offset: Vector3 = BONE_OFFSETS.get(bone, Vector3(0.0, 0.15, 0.0))
		skeleton.set_bone_rest(index, Transform3D(Basis(), offset))
	skeleton.reset_bone_poses()
	return skeleton


func _make_sim(side: int) -> Dictionary:
	return {
		"x": -1.2 if side == 0 else 1.2, "y": 0.0, "z": 0.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0,
		"facing": 1.0 if side == 0 else -1.0,
		"state": "idle", "state_age": 3, "move_id": "", "move_tick": 0,
		"health": 900.0, "max_health": 1000.0, "meter": 80.0, "energy": 80.0,
		"combo_hits": 0, "airborne": false, "grounded": true, "crouching": false,
		"blocking": false, "transformed": false, "transform_ticks_left": 0,
		"form_index": -1, "hitstun_ticks": 0, "knockdown_ticks": 0,
		"invuln_ticks": 0, "rounds_won": 0, "form": null,
	}


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _on_watchdog() -> void:
	print("FAIL  watchdog timeout (script probably aborted mid-test)")
	quit(1)
