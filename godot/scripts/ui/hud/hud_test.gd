extends SceneTree
## Headless battle-HUD harness. Run through the project so SvcEvents exists:
##   godot --headless -s scripts/ui/hud/hud_test.gd
## Feeds synthetic fighter state and bus events directly; no rendering needed.

const HudScript := preload("res://scripts/ui/hud/battle_hud.gd")

var _failures := 0
var _count := 0
var _hud: BattleHud
var _bus = null


func _initialize() -> void:
	print("=== battle hud test ===")
	_hud = HudScript.new()
	_hud.name = "BattleHudTest"
	root.add_child(_hud)
	_bus = root.get_node_or_null("SvcEvents")
	_check("SvcEvents autoload available", _bus != null)

	_test_empty_state()
	_test_health_drop()
	_test_meter_and_timer()
	_test_combo_event()
	_test_hit_feedback()
	_test_transform_label()
	_test_transform_and_ultimate_events()
	_test_round_reset()
	_test_match_end()
	_test_damage_pool()
	_test_layouts()

	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	_hud.queue_free()
	quit(1 if _failures > 0 else 0)


func _emit(event_name: StringName, payload: Dictionary) -> void:
	if _bus != null:
		_bus.emit_event(event_name, payload)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _tick(count: int) -> void:
	for i in count:
		_hud.advance(1.0 / 60.0)


func _snapshot() -> Dictionary:
	return _hud.debug_snapshot()


func _test_empty_state() -> void:
	_hud.update({}, {}, {})
	_tick(1)
	var snap := _snapshot()
	_check("empty state renders", not snap.is_empty())
	_check("idle health full", is_equal_approx(_hud.health_ratio(0), 1.0))
	_check("idle ghost full", is_equal_approx(_hud.ghost_ratio(0), 1.0))
	_check("placeholder name P1", str(snap["p1"]["name"]) == "P1")
	_check("idle meter value", is_equal_approx(_hud.meter_value(0), 0.0))
	_check("idle meter label", _hud.meter_text(0) == "00")
	_check("idle timer 99", str(snap["timer_text"]) == "99")
	_check("idle phase fight", str(snap["phase"]) == "FIGHT")
	_check("idle layout landscape", str(snap["layout"]) == "landscape")


func _test_health_drop() -> void:
	for i in 30:
		var hp := 1000.0 - float(i + 1) * 10.0
		_hud.update(
			{"health": hp, "max_health": 1000.0, "name": "RYUJIN"},
			{},
			{"round": 1, "round_time_seconds": 87, "phase": "fight"}
		)
		_hud.advance(1.0 / 60.0)
	var snap := _snapshot()
	_check("health eases toward target", _hud.health_ratio(0) < 0.78)
	_check("ghost bar trails real bar", _hud.ghost_ratio(0) > _hud.health_ratio(0) + 0.02)
	_check("fighter name label", str(snap["p1"]["name"]) == "RYUJIN")
	_check("timer reads 87", str(snap["timer_text"]) == "87")
	_check("health target is 70%", absf(float(snap["p1"]["hp_target"]) - 0.7) < 0.0001)


func _test_meter_and_timer() -> void:
	_hud.update(
		{
			"health": 1000.0,
			"max_health": 1000.0,
			"meter": 100.0,
			"cooldowns": [{"remaining": 120.0, "total": 180.0, "cost": 25.0}],
		},
		{},
		{"round": 1, "round_time_seconds": 9, "phase": "fight"}
	)
	_hud.advance(1.0 / 60.0)
	var snap := _snapshot()
	_check("meter label 100", _hud.meter_text(0) == "100")
	_check("ultimate slot ready at 100", _hud.is_ultimate_ready(0))
	_check("timer low flag", bool(snap["timer_low"]))
	_check("timer padded 09", str(snap["timer_text"]) == "09")
	_check("special cooldown label", _hud.slot_state(0, 0) == "2s")
	_check("transform slot ready at 100", _hud.slot_state(0, 5) == "RDY")


func _test_combo_event() -> void:
	_emit(&"combo", {"side": "left", "hits": 5, "damage": 210.0})
	_hud.advance(1.0 / 60.0)
	_check("combo event hits", _hud.combo_hits(0) == 5)
	_check("combo event damage", is_equal_approx(_hud.combo_damage(0), 210.0))
	_check("combo visible", bool(_snapshot()["p1"]["combo_live"]))
	_tick(110)
	_check("combo expires", not bool(_snapshot()["p1"]["combo_live"]))
	_check("combo counter clears", _hud.combo_hits(0) == 0)


func _test_hit_feedback() -> void:
	_emit(&"hit", {"damage": 140.0, "attackerSide": "left", "impact": "heavy", "critical": true})
	_hud.advance(1.0 / 60.0)
	_check("heavy hit spawns damage number", _hud.damage_popup_count() == 1)
	_emit(&"block", {"damage": 12.0, "attackerSide": "left"})
	_emit(&"parry", {"damage": 0.0, "attackerSide": "left"})
	_hud.advance(1.0 / 60.0)
	_check("parry callout text", _hud.callout_text() == "PARRY")
	_emit(&"announce", {"text": "K.O.", "sub": "RYUJIN STANDS", "tone": "danger", "ticks": 120})
	_hud.advance(1.0 / 60.0)
	_check("announce text", _hud.announce_text() == "K.O.")
	_check("announce live", _hud.announce_visible())
	_tick(150)
	_check("announce expires", not _hud.announce_visible())
	_check("damage number expires", _hud.damage_popup_count() == 0)


func _test_transform_label() -> void:
	_hud.update(
		{
			"health": 900.0,
			"max_health": 1000.0,
			"transformed": true,
			"form_short": "SSJ",
			"form_index": 1,
			"transform_ticks_left": 1800.0,
			"meter": 60.0,
		},
		{},
		{"round": 1, "round_time_seconds": 60, "phase": "fight"}
	)
	_hud.advance(1.0 / 60.0)
	_check("form short name shown", _hud.form_text(0).begins_with("SSJ"))
	_check("form timer 30s", _hud.form_text(0) == "SSJ 30s")
	_hud.update(
		{
			"health": 900.0,
			"max_health": 1000.0,
			"transformed": true,
			"form_short": "SSJ",
			"form_index": 1,
			"transform_ticks_left": 1200.0,
			"meter": 60.0,
		},
		{},
		{"round": 1, "round_time_seconds": 59, "phase": "fight"}
	)
	_check("form timer counts down", _hud.form_text(0) == "SSJ 20s")
	_check("transform slot active", _hud.slot_state(0, 5) == "20s")


func _test_transform_and_ultimate_events() -> void:
	_emit(&"transform", {"side": "left", "fighterId": "goku"})
	_emit(&"ultimateStart", {"side": "right", "fighterId": "vegeta", "name": "FINAL FLASH"})
	_hud.advance(1.0 / 60.0)
	_check("ultimate callout name", _hud.callout_text() == "FINAL FLASH")


func _test_round_reset() -> void:
	_emit(&"roundStart", {"round": 2})
	_hud.update(
		{"health": 1000.0, "max_health": 1000.0},
		{"health": 1000.0, "max_health": 1000.0},
		{"round": 2, "round_time_seconds": 99, "phase": "intro", "rounds_to_win": 2}
	)
	_hud.advance(1.0 / 60.0)
	var snap := _snapshot()
	_check("round reset timer 99", str(snap["timer_text"]) == "99")
	_check("round reset intro phase", str(snap["phase"]) == "GET READY")
	_check("round reset clears combo", _hud.combo_hits(0) == 0)
	_check("round counter 2", int(snap["round"]) == 2)


func _test_match_end() -> void:
	_emit(&"roundEnd", {"winner": 0, "reason": "ko", "round": 2})
	_emit(&"matchEnd", {"winner": 0})
	_hud.update({}, {}, {"round": 2, "round_time_seconds": 0, "phase": "matchEnd"})
	_tick(2)
	var snap := _snapshot()
	_check("match end timer 00", str(snap["timer_text"]) == "00")
	_check("match end phase", str(snap["phase"]) == "MATCH END")


func _test_damage_pool() -> void:
	for i in 40:
		_emit(&"hit", {"damage": 30.0 + float(i), "attacker": 0, "impact": "light"})
	_hud.advance(1.0 / 60.0)
	_check("damage pool capped", _hud.damage_popup_count() <= 24)


func _test_layouts() -> void:
	_hud.apply_layout_for_size(Vector2(390.0, 844.0))
	var portrait := _snapshot()
	_check("portrait auto layout", str(portrait["layout"]) == "portrait")
	var portrait_width := float(portrait["side_width"])
	_hud.apply_layout_for_size(Vector2(844.0, 390.0))
	var landscape := _snapshot()
	_check("landscape auto layout", str(landscape["layout"]) == "landscape")
	var landscape_width := float(landscape["side_width"])
	_check("portrait lanes narrower", portrait_width < landscape_width)
	_check("portrait lanes valid", portrait_width > 80.0)
	_hud.clear_forced_size()
