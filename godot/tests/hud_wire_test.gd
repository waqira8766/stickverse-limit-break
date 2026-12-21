extends SceneTree
## W11 HUD WIRING test — proves scenes/ui/hud.tscn tracks a LIVE Battle +
## FighterSim pair, exactly the way fight_scene.gd must feed it each frame:
##   hud.update(battle.fighters[0], battle.fighters[1], battle.hud_context())
##   hud.advance(delta)
## Run:  godot --headless --path . -s tests/hud_wire_test.gd

const InputFrame := preload("res://scripts/core/input_frame.gd")
const RngLib := preload("res://scripts/core/rng.gd")
const MoveLoader := preload("res://scripts/combat/move_loader.gd")

var _failures := 0
var _count := 0
var _hud: BattleHud
var _bus = null


func _initialize() -> void:
	print("=== hud wire test (W11) ===")
	_hud = (load("res://scenes/ui/hud.tscn") as PackedScene).instantiate() as BattleHud
	root.add_child(_hud)
	_bus = root.get_node_or_null("SvcEvents")
	_check("SvcEvents autoload available", _bus != null)
	_check("hud scene root is BattleHud", _hud != null)

	# Real defs from data/fighters + real FighterSim pair inside a real Battle.
	var def_a := MoveLoader.load_fighter("goku")
	var def_b := MoveLoader.load_fighter("ichigo")
	_check("fighter defs loaded", not def_a.is_empty() and not def_b.is_empty())
	var sim_a: Variant = load("res://scripts/fighters/fighter_sim.gd").new(def_a, 0, RngLib.new(411))
	var sim_b: Variant = load("res://scripts/fighters/fighter_sim.gd").new(def_b, 1, RngLib.new(412))
	# battle.gd references the bare SvcEvents global; load lazily like battle_test.
	var battle: Variant = load("res://scripts/combat/battle.gd").new(_bus, {"seed": 77})
	battle.start_match(def_a, def_b, {"sims": [sim_a, sim_b]})
	var guard := 0
	while battle.phase == "intro" and guard < 400:
		battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
		guard += 1
	_check("battle reached fight phase", battle.phase == "fight")
	_hud.update(battle.fighters[0], battle.fighters[1], battle.hud_context())
	_check("timer reads 99 at round start", int(_hud.debug_snapshot().get("timer", -1)) == 99)

	# --- 300 live ticks: scripted p1 pressure, real state dicts into the HUD ---
	var f0: Dictionary = battle.fighters[0]
	var f1: Dictionary = battle.fighters[1]
	var max_hp := maxf(float(f1.get("max_health", 1000.0)), 1.0)
	var damage_seen := false
	for tick in 300:
		var held := 0
		var pressed := 0
		var dir_x := 1.0 if float(f0.get("x", 0.0)) < float(f1.get("x", 0.0)) - 0.9 else 0.0
		if dir_x == 0.0 and tick % 30 == 0:
			pressed = SimConst.BTN.LIGHT
		var p1 := InputFrame.make(held, pressed, dir_x, 0.0)
		battle.tick(p1, InputFrame.EMPTY)
		var hp_before := float(f1.get("health", 1000.0))
		_hud.update(f0, f1, battle.hud_context())
		_hud.advance(1.0 / 60.0)
		if float(f1.get("health", 1000.0)) < hp_before - 0.5 or float(f1.get("health", 1000.0)) < float(f1.get("max_health", 1000.0)) - 0.5:
			damage_seen = true
	print("  info: real combat damage seen over 300 ticks: %s (p1 hp=%.0f p2 hp=%.0f)" % [
		damage_seen, float(f0.get("health", 0.0)), float(f1.get("health", 0.0))])

	# --- health bar tracks health (fresh drop, settled) ---
	f1["health"] = max_hp * 0.55
	_hud.update(f0, f1, battle.hud_context())
	for i in 30:
		_hud.advance(1.0 / 60.0)
	_hud.update(f0, f1, battle.hud_context())
	var shown := _hud.health_ratio(1)
	_check("health bar tracks health (shown=%.3f target=0.550)" % shown,
		absf(shown - 0.55) < 0.05)

	# --- ghost bar lags then catches up ---
	f1["health"] = max_hp * 0.20
	_hud.update(f0, f1, battle.hud_context())
	var ghost_early := _hud.ghost_ratio(1)
	var shown_early := _hud.health_ratio(1)
	_check("ghost lags after drop (ghost=%.3f shown=%.3f)" % [ghost_early, shown_early],
		ghost_early > shown_early + 0.05)
	for i in 180:
		_hud.advance(1.0 / 60.0)
	_hud.update(f0, f1, battle.hud_context())
	var ghost_late := _hud.ghost_ratio(1)
	_check("ghost caught up (ghost=%.3f shown=%.3f)" % [ghost_late, _hud.health_ratio(1)],
		absf(ghost_late - _hud.health_ratio(1)) < 0.02)

	# --- meter fills, ultimate flags ready ---
	f0["meter"] = 60.0
	_hud.update(f0, f1, battle.hud_context())
	var mid_meter := _hud.meter_value(0)
	var ready_mid := _hud.is_ultimate_ready(0)
	f0["meter"] = 100.0
	_hud.update(f0, f1, battle.hud_context())
	_check("meter reflects state (60 -> %.0f, 100 -> %.0f)" % [mid_meter, _hud.meter_value(0)],
		absf(mid_meter - 60.0) < 1.0 and absf(_hud.meter_value(0) - 100.0) < 1.0)
	_check("ultimate-ready flag at 100 meter", (not ready_mid) and _hud.is_ultimate_ready(0))

	# --- combo increments on real bus events ---
	f0["meter"] = 0.0
	_bus.emit_event(&"combo", {"side": "left", "hits": 2, "damage": 48.0})
	_hud.advance(1.0 / 60.0)
	_hud.update(f0, f1, battle.hud_context())
	var combo_a := _hud.combo_hits(0)
	_bus.emit_event(&"combo", {"side": "left", "hits": 5, "damage": 120.0})
	_hud.advance(1.0 / 60.0)
	_hud.update(f0, f1, battle.hud_context())
	_check("combo counts increments (%d -> %d)" % [combo_a, _hud.combo_hits(0)],
		combo_a == 2 and _hud.combo_hits(0) == 5)

	# --- timer counts down from 99 (any phase offset tolerated; 60 ticks = 1 s) ---
	var secs_start := int(_hud.debug_snapshot().get("timer", -1))
	for i in 60:
		battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
		_hud.update(f0, f1, battle.hud_context())
		_hud.advance(1.0 / 60.0)
	var secs_late := int(_hud.debug_snapshot().get("timer", -1))
	_check("timer counts down 1 s per 60 ticks (%d -> %d)" % [secs_start, secs_late],
		secs_start > 0 and secs_late == secs_start - 1 and secs_start <= 99)

	# --- layout switch: landscape vs portrait ---
	_hud.apply_layout_for_size(Vector2(1280, 720))
	var landscape_ok: bool = _hud.layout == "landscape" and float(_hud.debug_snapshot().get("side_width", 0.0)) > 300.0
	_hud.apply_layout_for_size(Vector2(390, 844))
	var portrait_ok: bool = _hud.layout == "portrait" and float(_hud.debug_snapshot().get("side_width", 0.0)) <= 220.0
	_hud.clear_forced_size()
	_check("1280x720 landscape layout", landscape_ok)
	_check("390x844 portrait layout", portrait_ok)

	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	_hud.queue_free()
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)
