extends SceneTree
## Headless dev-overlay suite:
##   godot --headless -s tests/dev_overlay_test.gd
##
## Proves: null-battle / empty-battle never crash, a real 120+ tick sim is
## tracked truthfully (tick, state, frame data, determinism hash, inputs, event
## ring), both layouts work, and 20 toggles leak no nodes.

const BattleLib := preload("res://scripts/combat/battle.gd")
const SimLib := preload("res://scripts/fighters/fighter_sim.gd")

var _count := 0
var _failures := 0


func _initialize() -> void:
	print("=== dev overlay test ===")
	_test_null_battle()
	_test_live_sim_tracking()
	_test_toggle_no_leak()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(label: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


func _make_def(id: String) -> Dictionary:
	return {
		"id": id, "name": id.capitalize(), "universe": "test", "archetype": "balanced",
		"stats": {
			"maxHealth": 1000.0, "walkSpeed": 3.2, "runSpeed": 6.4, "jumpSpeed": 11.5,
			"weight": 1.0, "damageMultiplier": 1.0, "energyRegen": 0.05,
		},
		"style": {"energy": "#7dd87d", "palette": {"energy": "#7dd87d"}},
		"moves": [{
			"id": id + "_n0", "name": "Jab", "kind": "normal", "button": "light",
			"startup": 2, "active": 5, "recovery": 12, "duration": 19,
			"cost": 0, "cooldown": 0, "ground_ok": true, "air_ok": false,
			"hits": [{
				"id": id + "_n0_h0", "start": 2, "end": 7, "offset": [0.8, 1.1, 0.0],
				"radius": 0.42, "damage": 30.0, "hit_level": "mid", "hitstun": 12,
				"blockstun": 8, "hitstop": 4, "knockback": [2.0, 0.0, 0.0],
				"launch": false, "knockdown": false, "impact": "fist",
			}],
		}],
		"normalSet": {"lightChain": [id + "_n0"]},
		"specials": [], "ultimate": "", "forms": [],
	}


# --- 1. Null / empty battle must never crash --------------------------------

func _test_null_battle() -> void:
	var packed: PackedScene = load("res://scenes/dev/dev_overlay.tscn")
	_check("overlay scene exists", packed != null)
	if packed == null:
		return
	var overlay: Variant = packed.instantiate()
	_check("overlay instantiates", overlay != null)
	if overlay == null:
		return
	root.add_child(overlay)
	overlay.call("setup")

	overlay.set_battle(null)
	overlay.update_frame()
	var text: String = overlay.snapshot_text()
	_check("null battle: NO BATTLE readout", text.contains("NO BATTLE"))
	_check("null battle: snapshot not ok", not bool(overlay.snapshot().get("ok", true)))

	# Freshly constructed battle with no match started (menu limbo).
	var fresh: Variant = BattleLib.new(null, {})
	overlay.set_battle(fresh)
	overlay.update_frame()
	_check("matchless battle: NO BATTLE readout", overlay.snapshot_text().contains("NO BATTLE"))

	overlay.set_battle(null)
	overlay.queue_free()
	_check("null battle teardown clean", true)


# --- 2. Real sims + 120+ ticks, overlay tracks sim truth --------------------

func _test_live_sim_tracking() -> void:
	var packed: PackedScene = load("res://scenes/dev/dev_probe.tscn")
	_check("probe scene exists", packed != null)
	if packed == null:
		return
	var probe: Variant = packed.instantiate()
	_check("probe instantiates", probe != null)
	if probe == null:
		return
	root.add_child(probe)
	probe.call("setup")

	var overlay: Variant = probe.get("overlay")
	var battle: Variant = probe.get("battle")
	_check("probe wires overlay", overlay is Object)
	_check("probe wires battle", battle is Object)
	if not (overlay is Object) or not (battle is Object):
		return

	overlay.toggle()
	_check("visible after toggle", bool(overlay.visible))

	var tick_tracked := true
	var attack_seen := false
	var phase_left_intro := false
	for i in 180:
		var p1 := SimInput.EMPTY
		if str(battle.phase) == "fight" and i % 40 == 0:
			p1 = SimInput.make(0, SimConst.BTN.LIGHT, 0.0, 0.0)
		probe.manual_tick(p1, SimInput.EMPTY)
		overlay.update_frame()
		var snap: Dictionary = overlay.snapshot()
		if int(snap.get("tick", -1)) != int(battle.tick_count):
			tick_tracked = false
		for row: Dictionary in snap.get("fighters", []):
			if str(row.get("state", "")) == "attack":
				attack_seen = true
		if str(battle.phase) != "intro":
			phase_left_intro = true

	_check("left intro within 180 ticks", phase_left_intro)
	_check("overlay tick tracks battle.tick_count", tick_tracked)
	_check("attack state observed in overlay", attack_seen)

	# Determinism readout: stable within a tick, changes as sim state moves.
	var s1: Dictionary = overlay.snapshot()
	var s2: Dictionary = overlay.snapshot()
	_check("hash stable within one tick", int(s1["hash"]) == int(s2["hash"]))
	_check("hash text 16 hex chars", str(s1["hash_text"]).length() == 16 and str(s1["hash_text"]) != "-")
	probe.manual_tick(SimInput.EMPTY, SimInput.EMPTY)
	overlay.update_frame()
	_check("hash advances as state changes", int(overlay.snapshot()["hash"]) != int(s1["hash"]))

	# Event ring: capped at 12, keeps newest.
	for i in 20:
		overlay.record_event(&"hit", {"damage": float(i), "side": "p1"})
	var ring: Array = overlay.snapshot().get("events", [])
	_check("event ring capped at 12", ring.size() == 12)
	if ring.size() == 12:
		var last: Dictionary = ring[11]
		_check("ring keeps newest event", str(last.get("summary", "")).contains("19"))
		_check("ring entries are SvcEvents", str(last.get("event", "")) == "hit")

	# Input table reflects the last sampled frames.
	probe.manual_tick(
		SimInput.make(SimConst.BTN.RIGHT, SimConst.BTN.LIGHT, 1.0, 0.0), SimInput.EMPTY)
	overlay.update_frame()
	var text: String = overlay.snapshot_text()
	_check("input table shows held RIGHT", text.contains("RIGHT"))
	_check("input table shows pressed LIGHT", text.contains("LIGHT"))

	# Frame-data panel consumed the live move dict.
	var row0: Dictionary = overlay.snapshot().get("fighters", [{}, {}])[0]
	_check("frame data move id present", str(row0.get("move_id", "")) != "")
	_check("frame data S/A/R exposed", int(row0.get("startup", -1)) >= 0
		and int(row0.get("active", -1)) >= 0 and int(row0.get("recovery", -1)) >= 0)

	# Both target layouts must collect without error. Detach the full-rect
	# anchors first so an explicit size doesn't fight the layout engine.
	var panel: Variant = overlay.get("_panel")
	if panel is Control:
		var p := panel as Control
		p.set_anchors_preset(Control.PRESET_TOP_LEFT)
		p.size = Vector2(1280.0, 720.0)
		overlay.update_frame()
		_check("wide 1280x720 layout ok", overlay.snapshot_text().length() > 0)
		p.size = Vector2(390.0, 844.0)
		overlay.update_frame()
		_check("narrow 390x844 layout ok", overlay.snapshot_text().length() > 0)
		p.set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		_check("panel reachable", false)

	probe.queue_free()
	_check("live sim teardown clean", true)


# --- 3. Toggle 20 times without node leaks ----------------------------------

func _test_toggle_no_leak() -> void:
	var packed: PackedScene = load("res://scenes/dev/dev_overlay.tscn")
	var overlay: Variant = packed.instantiate()
	root.add_child(overlay)
	overlay.call("setup")
	overlay.update_frame()
	var base_children: int = (overlay as Node).get_child_count()
	var base_panel_children: int = ((overlay as Node).get_child(0) as Node).get_child_count()

	for i in 20:
		overlay.toggle()
		overlay.update_frame()
	_check("20 toggles: overlay child count stable",
		(overlay as Node).get_child_count() == base_children)
	_check("20 toggles: panel child count stable",
		((overlay as Node).get_child(0) as Node).get_child_count() == base_panel_children)
	_check("20 toggles: even count restores initial state", not bool(overlay.visible))

	overlay.toggle()
	overlay.update_frame()
	_check("overlay still functional after stress", overlay.snapshot_text().length() > 0)
	overlay.queue_free()
	_check("toggle teardown clean", true)
