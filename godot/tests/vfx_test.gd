extends SceneTree
## Headless VFX smoke test:
##   godot --headless -s tests/vfx_test.gd
##
## Verifies the manager builds without a renderer, synthetic typed/VFX events
## reach every pool, caps hold under overflow, projectiles/zones mirror battle
## dictionaries, and 100 spawn/despawn cycles never churn scene nodes. No
## rendering assertions — this suite is about wiring, pooling and leaks.

const MANAGER_PATH := "res://scripts/vfx/vfx_manager.gd"
const BusScript := preload("res://scripts/core/event_bus.gd")
const SHADER_PATHS := [
	"res://shaders/toon_body.gdshader",
	"res://shaders/toon_outline.gdshader",
	"res://shaders/aura_flame.gdshader",
	"res://shaders/projectile.gdshader",
	"res://shaders/zone.gdshader",
	"res://shaders/shockwave_ring.gdshader",
	"res://shaders/smear_arc.gdshader",
	"res://shaders/afterimage.gdshader",
	"res://shaders/speedlines_screen.gdshader",
	"res://shaders/impact_frame.gdshader",
	"res://shaders/ground_decal.gdshader",
	"res://shaders/particle_add.gdshader",
	"res://shaders/particle_ink.gdshader",
]

var _failures := 0
var _count := 0
var _watchdog: Timer = null


func _initialize() -> void:
	print("=== vfx tests ===")
	# Nodes are not inside the tree during _initialize, so the actual run is
	# deferred to the first idle frame (bus autoload + manager _ready are live).
	# Watchdog: a runtime error aborts _run before quit(); the autostart timer
	# still terminates the headless process.
	_watchdog = Timer.new()
	_watchdog.one_shot = true
	_watchdog.wait_time = 30.0
	_watchdog.autostart = true
	_watchdog.timeout.connect(_on_watchdog)
	root.add_child(_watchdog)
	call_deferred(&"_run")


func _run() -> void:
	var manager_script: Variant = load(MANAGER_PATH)
	if manager_script == null or not manager_script.can_instantiate():
		_check("vfx manager compiles", false)
		print("RESULT: %d/%d passed" % [_count - _failures, _count])
		quit(1)
		return

	var bus = root.get_node_or_null(^"SvcEvents")
	var temporary_bus := false
	if bus == null:
		bus = BusScript.new()
		bus.name = "SvcEvents"
		root.add_child(bus)
		temporary_bus = true

	var manager = manager_script.new()
	manager.name = "VfxTestManager"
	root.add_child(manager)
	manager.ensure_setup()
	_check("manager builds", manager.get_child_count() > 0)
	_check("screen fx attached", manager.screen_fx != null)

	# Force every shader through the material compiler (headless dummy renderer
	# still validates render_mode/uniform syntax).
	var compiled := 0
	for shader_path: String in SHADER_PATHS:
		var shader: Variant = load(shader_path)
		if shader is Shader:
			var material := ShaderMaterial.new()
			material.shader = shader
			compiled += 1
	_check("all shaders load", compiled == SHADER_PATHS.size())

	var sims := [_make_sim(0.0, 0, "idle", 40.0, false), _make_sim(4.0, 1, "attack", 80.0, true)]
	var battle := {"projectiles": [], "zones": [], "fighters": sims, "cinematic": null}
	manager.update(1.0 / 60.0, sims, battle)
	_check("update with empty battle", true)

	_emit_events(bus)
	for i in 6:
		manager.update(1.0 / 60.0, sims, battle)
	var counts: Dictionary = manager.layers.active_counts()
	_check("hit/parry rings spawned", int(counts["rings"]) > 0)
	_check("particle budget active", manager.particle_count() > 0)

	var projectiles := [{
		"id": 7, "kind": "solar_lance", "x": 2.5, "y": 1.1, "z": 0.0,
		"vx": 8.0, "vy": 0.0, "life": 40.0, "maxLife": 60.0,
		"radius": 0.35, "color": "#ffd34d", "consumed": false,
	}]
	var zones := [{
		"id": 3, "x": -2.0, "y": 0.0, "z": 0.0, "radius": 1.6,
		"color": "#a99cff", "age": 12.0, "delay": 40.0, "exploded": false,
	}]
	manager.update(1.0 / 60.0, sims, {"projectiles": projectiles, "zones": zones, "fighters": sims})
	counts = manager.layers.active_counts()
	_check("projectile mirrored", int(counts["projectiles"]) == 1)
	_check("zone mirrored", int(counts["zones"]) == 1)
	manager.update(1.0 / 60.0, sims, {"projectiles": [], "zones": [], "fighters": sims})
	counts = manager.layers.active_counts()
	_check("projectile released", int(counts["projectiles"]) == 0)
	_check("zone released", int(counts["zones"]) == 0)

	# Overflow every impact layer: fixed capacities must hold.
	var layers = manager.layers
	for i in 200:
		layers.spawn_ring(Vector3(float(i) * 0.02, 1.0, 0.0), Color.WHITE, 0.2, 1.0, 0.4, 0.8, 1)
		layers.spawn_smear(Vector3(float(i) * 0.02, 1.0, 0.0), Color.WHITE, 1.0, 0.0, 1.4, 0.1, 0.2, 0.7)
		layers.spawn_decal(Vector3(float(i) * 0.02, 0.0, 0.0), Color.WHITE, 1.0, 5.0, 0.5)
	layers.update(1.0 / 60.0)
	counts = layers.active_counts()
	_check("ring cap", int(counts["rings"]) <= layers.ring_capacity)
	_check("smear cap", int(counts["smears"]) <= layers.smear_capacity)
	_check("decal cap", int(counts["decals"]) <= layers.decal_capacity)

	# Quality gates slot counts and afterimage slots exactly per README.
	manager.set_quality("low")
	_check("quality tier low", String(manager.quality_tier) == "low")
	_check("afterimage slots low", int(manager.afterimages.max_slots) == 3)
	var spark_rng := Rng.new(4242)
	for i in 40:
		manager.particles.spark_burst(Vector3.ZERO, Color.WHITE, 1.0, 1.0, spark_rng)
	_check("spark emitters capped", manager.particles.active_slot_count(0) <= 4)
	manager.set_quality("high")
	_check("afterimage slots high", int(manager.afterimages.max_slots) == 9)

	# Bone-driven layers: fake Dictionary views with a real Skeleton3D (the shape
	# FightScene view records use) exercise ribbons and afterimages.
	var rig_holder := Node3D.new()
	root.add_child(rig_holder)
	var factory: Variant = load("res://scripts/render/skeleton_factory.gd")
	var skeleton: Skeleton3D = null
	if factory != null and factory.has_method("build_skeleton"):
		var built: Variant = factory.call("build_skeleton", {})
		if built is Skeleton3D:
			skeleton = built
	if skeleton != null:
		rig_holder.add_child(skeleton)
	var fake_views: Array = []
	for side in 2:
		if skeleton != null:
			fake_views.append({"skeleton": skeleton, "node": rig_holder, "palette": {"energy": "#ffd34d"}})
	manager.attach_fighters(fake_views)
	var action_sims := [
		_make_sim(0.0, 0, "attack", 60.0, true),
		_make_sim(3.0, 1, "dash", 60.0, true),
	]
	for i in 24:
		manager.update(1.0 / 60.0, action_sims, battle)
	_check("bone trails sampled", int(manager.trails.point_count()) > 0)
	_check("afterimages spawned", int(manager.afterimages.active_slot_count()) > 0)
	manager.clear()
	manager.attach_fighters([])

	var base_children: int = manager.get_child_count()
	for cycle in 100:
		manager.debug_hit(Vector3(1.0, 1.1, 0.0), 80.0)
		manager.update(1.0 / 60.0, sims, battle)
		manager.clear()
	_check("no node leak after 100 cycles", manager.get_child_count() == base_children)
	counts = manager.layers.active_counts()
	_check("pools empty after clear", int(counts["rings"]) == 0 and int(counts["smears"]) == 0 and int(counts["decals"]) == 0)

	manager.shutdown()
	if temporary_bus:
		bus.queue_free()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _emit_events(bus) -> void:
	var point := {"x": 1.0, "y": 1.1, "z": 0.0}
	bus.emit_event(&"hit", {
		"attackerId": "ryujin", "defenderId": "shiro", "damage": 72.0,
		"rawDamage": 80.0, "point": point, "guard": false, "parry": false,
		"critical": true, "combo": 4, "impact": "heavy",
		"attackerSide": "left", "facing": 1,
	})
	bus.emit_event(&"block", {
		"attackerId": "ryujin", "defenderId": "shiro", "damage": 8.0,
		"rawDamage": 30.0, "point": point, "guard": true, "parry": false,
		"critical": false, "combo": 1, "impact": "mid",
		"attackerSide": "left", "facing": 1,
	})
	bus.emit_event(&"parry", {
		"attackerId": "ryujin", "defenderId": "shiro", "damage": 0.0,
		"rawDamage": 40.0, "point": point, "guard": false, "parry": true,
		"critical": true, "combo": 0, "impact": "parry",
		"attackerSide": "left", "facing": 1,
	})
	bus.emit_event(&"transform", {"side": "left", "fighterId": "ryujin"})
	bus.emit_event(&"ultimateStart", {"side": "left", "fighterId": "ryujin", "name": "Solar Burst"})
	bus.emit_event(&"combo", {"side": "left", "hits": 4, "damage": 90.0})
	bus.emit_event(&"shake", {"strength": 1.3, "ticks": 20})
	bus.emit_event(&"impactFrame", {"strength": 0.8, "invert": true})
	bus.emit_event(&"flash", {"color": "#ffd34d", "opacity": 0.4, "ticks": 4})
	bus.emit_event(&"speedlines", {"strength": 0.6, "ticks": 10})
	bus.emit_event(&"letterbox", {"amount": 0.7, "ticks": 20})
	bus.emit_event(&"vfx", {"kind": "ground_impact", "x": 1.0, "y": 0.0, "z": 0.0,
		"color": "#ffd34d", "scale": 1.8, "side": "left"})
	bus.emit_event(&"vfx", {"kind": "dash_burst", "x": 0.0, "y": 1.0, "z": 0.0,
		"color": "#a99cff", "scale": 1.0, "side": "right", "dirX": -1.0})
	bus.emit_event(&"vfx", {"kind": "void_zone_open", "x": -3.0, "y": 0.0, "z": 0.0,
		"color": "#8f7bff", "scale": 1.2, "side": "left"})
	bus.emit_event(&"ultimateEnd", {"side": "left"})


func _make_sim(x: float, side: int, state: String, meter: float, transformed: bool) -> Dictionary:
	return {
		"x": x, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
		"facing": 1.0 if side == 0 else -1.0, "state": state, "state_age": 4,
		"move_id": ("ryujin_n3" if state == "attack" else ""), "move_tick": 8,
		"health": 800.0, "max_health": 1000.0, "meter": meter, "energy": 40.0,
		"combo_hits": 0, "airborne": false, "grounded": true, "crouching": false,
		"blocking": false, "transform_ticks_left": 0, "form_index": 0 if transformed else -1,
		"hitstun_ticks": 0, "knockdown_ticks": 0, "invuln_ticks": 0, "rounds_won": 0,
		"transformed": transformed, "form": null,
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
