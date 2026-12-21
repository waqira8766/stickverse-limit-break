extends SceneTree
## W16 ability-layer headless suite: godot --headless -s scripts/abilities/abilities_test.gd
## Pure logic — no rendering, no editor/import pass, deterministic Rng only.
##
## References the module scripts via preload (not class_name identifiers) so
## the suite runs even before the orchestrator's import pass refreshes the
## global script class cache.

const AS := preload("res://scripts/abilities/ability_system.gd")
const AG := preload("res://scripts/abilities/ability_geometry.gd")
const CU := preload("res://scripts/abilities/cinematic_ultimate.gd")

var _failures := 0
var _count := 0
var _vfx_kinds: Dictionary = {}
var _vfx_hooked := false


func _initialize() -> void:
	print("=== abilities_test (W16) ===")
	_hook_bus()
	_test_geometry()
	_test_all_kinds_resolve()
	_test_projectile_travel_and_expire()
	_test_zone_delay_and_life()
	_test_teleport_invuln_and_snap()
	_untest_hook_bus()
	_test_ultimate_timeline()
	_test_ultimate_director()
	_test_roster_moves_resolve()
	_test_same_seed_same_projectiles()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------

func _make_fighter(index: int, x: float) -> Dictionary:
	return {
		"index": index,
		"x": x, "y": 0.0, "z": 0.0,
		"vx": 0.0, "vy": 0.0, "vz": 0.0, "prev_x": x,
		"facing": 1 if index == 0 else -1,
		"state": "idle", "state_age": 0, "move_tick": 0, "move_id": "",
		"health": 1000.0, "max_health": 1000.0,
		"meter": 50.0, "energy": 100.0, "guard": 40.0,
		"invuln_ticks": 0, "invulnerable": false,
		"grounded": true, "crouching": false,
		"hitstun_ticks": 0, "combo_hits": 0, "combo_damage": 0.0, "combo_timer": 0,
		"used_hits": {},
		"definition": {
			"id": "fighter%d" % index,
			"style": {"energy": "#ffd34d", "accent": "#ff5a1a"},
			"stats": {"maxHealth": 1000.0},
		},
	}


func _make_battle(attacker: Dictionary, defender: Dictionary) -> Dictionary:
	return {"fighters": [attacker, defender], "projectiles": [], "zones": []}


func _make_move(id: String, kind: String, ability_extra: Dictionary = {}, hit_windows: Array = []) -> Dictionary:
	var ability := {
		"kind": kind, "element": "energy", "damage": 90, "speed": 20, "radius": 0.4,
		"projectileLife": 30, "zoneRadius": 1.2, "zoneDelay": 12,
		"teleportDistance": 0, "color": "#ffd34d", "accent": "#ffb21f", "hits": 1,
	}
	ability.merge(ability_extra, true)
	var hits: Array = hit_windows.duplicate(true)
	if hits.is_empty():
		hits = [{"start": 20, "end": 23, "damage": 60}]
	return {
		"id": id, "name": id, "kind": "special", "duration": 70, "startup": 20,
		"hits": hits, "ability": ability,
	}


## Runs `ticks` fixed ticks of resolve+tick, optionally recording per-tick
## snapshots of projectile positions (index → "x,y,z" strings).
func _run(system, battle: Dictionary, attacker: Dictionary, move: Dictionary, ticks: int, record: Array = []) -> void:
	var rng := Rng.new(20261221)
	attacker["state"] = "attack"
	record.clear()
	for t: int in ticks:
		attacker["move_tick"] = t
		system.resolve(attacker, move, battle, rng)
		system.tick(battle)
		var frame: Array = []
		for p: Dictionary in system.projectiles:
			frame.append("%.6f,%.6f,%.6f" % [float(p["x"]), float(p["y"]), float(p["z"])])
		record.append(frame)


func _load_definition(fighter_id: String) -> Dictionary:
	var path := "res://data/fighters/%s.json" % fighter_id
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ---------------------------------------------------------------------------
# Geometry fallback
# ---------------------------------------------------------------------------

func _test_geometry() -> void:
	_check("sphere_capsule_hit contact", AG.sphere_capsule_hit(0.0, 1.0, 0.0, 0.5, 0.0, 1.0, 0.0, 0.2, 0.2))
	_check("sphere_capsule_hit miss", not AG.sphere_capsule_hit(0.0, 0.0, 0.0, 0.5, 0.0, 1.0, 0.0, 0.2, 0.2))
	var standing := _make_fighter(0, 0.0)
	_check("standing body hit at chest", AG.sphere_touches_fighter(0.0, 1.1, 0.0, 0.3, standing))
	_check("standing head reaches an overhead sphere", AG.sphere_touches_fighter(0.0, 2.0, 0.0, 0.2, standing))
	var crouching := _make_fighter(0, 0.0)
	crouching["crouching"] = true
	_check("crouching ducks an overhead sphere", not AG.sphere_touches_fighter(0.0, 2.0, 0.0, 0.2, crouching))
	var down := _make_fighter(0, 0.0)
	down["state"] = "knockdown"
	_check("knockdown body stays hittable on the floor", AG.sphere_touches_fighter(0.0, 0.3, 0.0, 0.3, down))


# ---------------------------------------------------------------------------
# All 15 kinds resolve
# ---------------------------------------------------------------------------

func _test_all_kinds_resolve() -> void:
	var kinds := [
		"beam", "projectile", "bomb", "rush", "barrage", "teleport", "slam",
		"zone", "counter", "grab", "stand", "clone", "buff", "meteor", "ultimate",
	]
	for kind: String in kinds:
		var attacker := _make_fighter(0, -4.0)
		var defender := _make_fighter(1, 11.5)
		var battle := _make_battle(attacker, defender)
		var system := AS.new()
		var extra: Dictionary = {}
		var windows: Array = []
		match kind:
			"barrage":
				windows = [
					{"start": 20, "end": 21, "damage": 10},
					{"start": 25, "end": 26, "damage": 10},
					{"start": 30, "end": 31, "damage": 10},
					{"start": 35, "end": 36, "damage": 12},
					{"start": 40, "end": 41, "damage": 12},
				]
			"grab":
				windows = [
					{"start": 20, "end": 22, "damage": 40},
					{"start": 30, "end": 32, "damage": 80},
				]
			"bomb":
				extra = {"speed": 9, "radius": 0.62}
		var move := _make_move("t_%s" % kind, kind, extra, windows)
		var record: Array = []
		_run(system, battle, attacker, move, 80, record)
		var spawned := false
		for frame: Array in record:
			if not frame.is_empty():
				spawned = true
		match kind:
			"beam", "projectile", "bomb":
				_check("%s spawns a projectile" % kind, spawned)
				_check("%s projectile expires by run end" % kind, system.projectiles.is_empty())
			"rush", "barrage", "counter", "buff", "ultimate":
				_check("%s spawns no projectiles" % kind, not spawned)
			"teleport":
				var gap := absf(float(attacker["x"]) - float(defender["x"]))
				_check("teleport snaps near the target", gap >= 0.75 and gap <= 1.2)
				_check("teleport turns to face the target", int(attacker["facing"]) == -1)
			"slam", "meteor":
				_check("%s lands on the first contact frame" % kind, float(attacker["y"]) == 0.0 and float(attacker["vy"]) == 0.0)
			"zone", "clone", "stand":
				_check("%s retires all zones by run end" % kind, system.zones.is_empty())
			"grab":
				var used: Dictionary = attacker["used_hits"]
				_check("grab whiff suppresses the throw window", used.has("t_grab#1") and not used.has("t_grab#0"))
		# Every kind must leave a sane battle dict behind.
		_check("%s keeps fighter health finite" % kind, is_finite(float(defender["health"])) and float(defender["health"]) >= 0.0)

	# Kind-specific values worth pinning individually.
	var bomb_attacker := _make_fighter(0, -4.0)
	var bomb_battle := _make_battle(bomb_attacker, _make_fighter(1, 11.5))
	var bomb_system := AS.new()
	var bomb_record: Array = []
	_run(bomb_system, bomb_battle, bomb_attacker, _make_move("t_bomb2", "bomb", {"speed": 9, "radius": 0.62}), 24, bomb_record)
	var bomb_seen := false
	for frame: Array in bomb_record:
		if not frame.is_empty():
			bomb_seen = true
	_check("bomb travels (spawn within 24 ticks)", bomb_seen)

	var buff_attacker := _make_fighter(0, -4.0)
	var buff_battle := _make_battle(buff_attacker, _make_fighter(1, 4.0))
	var buff_system := AS.new()
	_run(buff_system, buff_battle, buff_attacker, _make_move("t_buff2", "buff"), 20)
	_check("buff grants guard", float(buff_attacker["guard"]) > 40.0)
	_check("buff grants meter", float(buff_attacker["meter"]) > 50.0)
	_check("buff grants brief invuln", int(buff_attacker["invuln_ticks"]) >= 10)

	var stand_attacker := _make_fighter(0, -4.0)
	var stand_battle := _make_battle(stand_attacker, _make_fighter(1, 11.5))
	var stand_system := AS.new()
	var stand_record: Array = []
	_run(stand_system, stand_battle, stand_attacker, _make_move("t_stand2", "stand", {}, [{"start": 20, "end": 21, "damage": 12}]), 14, stand_record)
	_check("stand looms as a zero-damage decoy", stand_system.projectiles.size() == 1 and float(stand_system.projectiles[0]["damage"]) == 0.0)

	var ultimate_calls: Array = []
	var ult_attacker := _make_fighter(0, -4.0)
	var ult_battle := _make_battle(ult_attacker, _make_fighter(1, 4.0))
	ult_battle["start_cinematic"] = func(index: int, move: Dictionary) -> void:
		ultimate_calls.append(index)
	var ult_system := AS.new()
	_run(ult_system, ult_battle, ult_attacker, _make_move("t_ult", "ultimate"), 10)
	_check("ultimate delegates to the battle cinematic seam", ultimate_calls == [0])


# ---------------------------------------------------------------------------
# Projectile travel + expiry
# ---------------------------------------------------------------------------

func _test_projectile_travel_and_expire() -> void:
	var attacker := _make_fighter(0, -4.0)
	var defender := _make_fighter(1, 11.5)
	var battle := _make_battle(attacker, defender)
	var system := AS.new()
	var record: Array = []
	_run(system, battle, attacker, _make_move("travel", "beam", {"speed": 24, "projectileLife": 30}), 60, record)
	var traveled := true
	var last_x := -INF
	var live_frames := 0
	for frame: Array in record:
		if frame.is_empty():
			continue
		live_frames += 1
		var coords := str(frame[0]).split(",")
		var x := float(coords[0])
		if x <= last_x:
			traveled = false
		last_x = x
	_check("projectile travels forward monotonically", traveled and live_frames >= 20)
	_check("projectile expires and is culled", system.projectiles.is_empty() and live_frames <= 32)


# ---------------------------------------------------------------------------
# Zone delay + life
# ---------------------------------------------------------------------------

func _test_zone_delay_and_life() -> void:
	# Single-burst zone: spawns at lead (20), bursts 6 ticks later, afterglow 4.
	var attacker := _make_fighter(0, -4.0)
	var defender := _make_fighter(1, 2.0)
	var battle := _make_battle(attacker, defender)
	var system := AS.new()
	var move := _make_move("z1", "zone", {"damage": 90})
	var rng := Rng.new(77)
	attacker["state"] = "attack"
	var bursted := false
	var premature := false
	for t: int in 32:
		attacker["move_tick"] = t
		system.resolve(attacker, move, battle, rng)
		system.tick(battle)
		if t < 25 and float(defender["health"]) < 1000.0:
			premature = true
		if t == 25:
			bursted = float(defender["health"]) == 1000.0 - 72.0
	_check("zone holds damage until the delayed burst", not premature)
	_check("zone burst deals 80% authored damage", bursted)
	_check("single-burst zone retires after its afterglow", system.zones.is_empty())

	# Periodic zone: burst then tick damage while life lasts.
	var attacker2 := _make_fighter(0, -4.0)
	var defender2 := _make_fighter(1, 2.0)
	var battle2 := _make_battle(attacker2, defender2)
	var system2 := AS.new()
	var move2 := _make_move("z2", "zone", {"damage": 100, "hitInterval": 10, "zoneLife": 30})
	var rng2 := Rng.new(78)
	attacker2["state"] = "attack"
	for t: int in 70:
		attacker2["move_tick"] = t
		system2.resolve(attacker2, move2, battle2, rng2)
		system2.tick(battle2)
	_check("periodic zone re-hits after the burst", float(defender2["health"]) < 1000.0 - 80.0)
	_check("periodic zone respects life and retires", system2.zones.is_empty())


# ---------------------------------------------------------------------------
# Teleport invulnerability window + snap
# ---------------------------------------------------------------------------

func _test_teleport_invuln_and_snap() -> void:
	var attacker := _make_fighter(0, -4.0)
	var defender := _make_fighter(1, 2.0)
	var battle := _make_battle(attacker, defender)
	var system := AS.new()
	var move := _make_move("tp", "teleport")
	var rng := Rng.new(79)
	attacker["state"] = "attack"
	var invuln_seen := false
	var position_held := true
	for t: int in 20:
		attacker["move_tick"] = t
		system.resolve(attacker, move, battle, rng)
		system.tick(battle)
		# Window is [trigger-8, trigger-2] = [8, 14] for lead 20.
		if t >= 8 and t <= 14 and int(attacker["invuln_ticks"]) >= 1:
			invuln_seen = true
		if t < 16 and absf(float(attacker["x"]) - -4.0) > 0.001:
			position_held = false
	_check("teleport grants invuln through the phase window", invuln_seen)
	_check("teleport holds position until the snap tick", position_held)
	_check("teleport snaps position at the arrival tick", absf(float(attacker["x"]) - 3.15) < 0.01)


# ---------------------------------------------------------------------------
# Ultimate timeline
# ---------------------------------------------------------------------------

func _test_ultimate_timeline() -> void:
	var goku := _load_definition("goku")
	if goku.is_empty():
		_check("goku definition fixture loaded (data/fighters/goku.json)", false)
		return
	CU.register_definition(goku)
	var timeline := CU.timeline_for("goku")
	var duration := int(CU.script_for(goku)["duration"])
	_check("timeline is non-empty", not timeline.is_empty())
	var max_tick := 0
	var sorted_ok := true
	var prev_tick := -1
	var has_final_hit := false
	var has_finish := false
	var has_camera := false
	var has_letterbox_or_flash := false
	var final_damage := 0
	for beat: Dictionary in timeline:
		var tick := int(beat["tick"])
		if tick < prev_tick:
			sorted_ok = false
		prev_tick = tick
		max_tick = maxi(max_tick, tick)
		var kind := str(beat["kind"])
		if kind == "camera":
			has_camera = true
		if kind == "letterbox" or kind == "flash":
			has_letterbox_or_flash = true
		if kind == "hit" and bool(beat["payload"].get("final", false)):
			has_final_hit = true
			final_damage = int(beat["payload"]["damage"])
		if kind == "finish":
			has_finish = true
	_check("ultimate timeline duration is 480-660 ticks", duration >= 480 and duration <= 660)
	_check("timeline spans its full duration", max_tick == duration)
	_check("timeline beats are tick-sorted", sorted_ok)
	_check("timeline has a final damage beat", has_final_hit and final_damage > 0)
	_check("timeline has a finish beat at the duration", has_finish)
	_check("timeline carries camera beats", has_camera)
	_check("timeline carries letterbox/flash presentation beats", has_letterbox_or_flash)
	var again := CU.timeline_for("goku")
	_check("timeline is deterministic for the same fighter id", var_to_str(timeline) == var_to_str(again))


# ---------------------------------------------------------------------------
# Ultimate director (full run + KO hold)
# ---------------------------------------------------------------------------

func _test_ultimate_director() -> void:
	var goku := _load_definition("goku")
	if goku.is_empty():
		_check("goku definition fixture loaded", false)
		return
	var total := 0
	var moves_value: Variant = goku.get("moves", [])
	if moves_value is Array:
		for move_value: Variant in moves_value:
			if move_value is Dictionary and str((move_value as Dictionary).get("id", "")) == str(goku.get("ultimate", "")):
				var ability_value: Variant = (move_value as Dictionary).get("ability", null)
				if ability_value is Dictionary:
					total = int((ability_value as Dictionary).get("damage", 0))
	var attacker := _make_fighter(0, -3.0)
	var defender := _make_fighter(1, 2.5)
	var battle := _make_battle(attacker, defender)
	var director := CU.new(0, goku)
	director.begin(battle)
	_check("begin locks both fighters into the cinematic", str(attacker["state"]) == "cinematic" and str(defender["state"]) == "cinematic")
	var duration := int(director.ult_script["duration"])
	for t: int in duration + 2:
		var _unused := t
		director.update(battle)
	_check("director runs the full scripted duration then finishes", not director.active and director.tick >= duration)
	_check("ultimate bills exactly the authored total", absf(float(defender["health"]) - (1000.0 - total)) < 0.001)
	_check("attacker returns to idle", str(attacker["state"]) == "idle")
	_check("surviving defender is launched", str(defender["state"]) == "launched")
	_check("attacker clip selection reached the win pose", director.attacker_clip == "win")

	# KO hold: a low-health defender must not die before the finisher.
	var ko_attacker := _make_fighter(0, -3.0)
	var ko_defender := _make_fighter(1, 2.5)
	ko_defender["health"] = 50.0
	var ko_battle := _make_battle(ko_attacker, ko_defender)
	var ko_director := CU.new(0, goku)
	var ko_final_tick := 0
	ko_director.begin(ko_battle)
	ko_final_tick = int(ko_director.ult_script["finalDamageTick"])
	var held := true
	for t: int in int(ko_director.ult_script["duration"]) + 2:
		var _unused2 := t
		ko_director.update(ko_battle)
		if ko_director.tick < ko_final_tick and float(ko_defender["health"]) <= 0.0:
			held = false
	_check("early flinches hold the KO until the finisher", held)
	_check("final hit resolves the KO", float(ko_defender["health"]) <= 0.0 and str(ko_defender["state"]) == "ko")


# ---------------------------------------------------------------------------
# Full-roster smoke test (real exported fighter JSON against every handler)
# ---------------------------------------------------------------------------

func _test_roster_moves_resolve() -> void:
	var dir := DirAccess.open("res://data/fighters")
	if dir == null:
		_check("roster data present (godot/data/fighters)", false)
		return
	var ids: Array[String] = []
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while not file_name.is_empty():
		if file_name.ends_with(".json"):
			ids.append(file_name.trim_suffix(".json"))
		file_name = dir.get_next()
	dir.list_dir_end()
	ids.sort()
	var moves_checked := 0
	var dirty: Array = []
	for fighter_id: String in ids:
		var definition := _load_definition(fighter_id)
		var moves_value: Variant = definition.get("moves", [])
		if not (moves_value is Array):
			continue
		for move_value: Variant in moves_value:
			if not (move_value is Dictionary):
				continue
			var move: Dictionary = move_value
			var ability_value: Variant = move.get("ability", null)
			if not (ability_value is Dictionary):
				continue
			moves_checked += 1
			var attacker := _make_fighter(0, -4.0)
			var defender := _make_fighter(1, 3.0)
			var battle := _make_battle(attacker, defender)
			var system := AS.new()
			var duration := maxi(10, int(move.get("duration", 60)))
			var rng := Rng.new(4242)
			attacker["state"] = "attack"
			# Move window plus enough grace for the longest payload (72-tick
			# projectile life, 90-tick zone delay, afterglow) to retire.
			for t: int in duration + 260:
				attacker["move_tick"] = t
				system.resolve(attacker, move, battle, rng)
				system.tick(battle)
			var healthy := is_finite(float(defender["health"])) and float(defender["health"]) >= 0.0
			var clean := is_finite(float(attacker["x"])) and system.zones.is_empty() and system.projectiles.is_empty()
			if not (healthy and clean):
				dirty.append("%s/%s" % [fighter_id, str(move.get("id", "?"))])
	_check("roster specials resolve for all fighters (%d ability moves)" % moves_checked, moves_checked >= 100 and dirty.is_empty())
	if not dirty.is_empty():
		print("       dirty moves: ", ", ".join(PackedStringArray(dirty)))


# ---------------------------------------------------------------------------
# Determinism
# ---------------------------------------------------------------------------

func _test_same_seed_same_projectiles() -> void:
	var positions: Array = []
	for run_index: int in 2:
		var attacker := _make_fighter(0, -4.0)
		var battle := _make_battle(attacker, _make_fighter(1, 11.5))
		var system := AS.new()
		var record: Array = []
		_run(system, battle, attacker, _make_move("det", "projectile", {"speed": 18, "projectileLife": 40}), 50, record)
		positions.append(record)
	_check("same seed produces identical projectile positions", var_to_str(positions[0]) == var_to_str(positions[1]))


# ---------------------------------------------------------------------------
# Optional bus assertions (autoload present only in project runs)
# ---------------------------------------------------------------------------

func _hook_bus() -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree and (loop as SceneTree).root != null and (loop as SceneTree).root.has_node("SvcEvents"):
		var bus := (loop as SceneTree).root.get_node("SvcEvents") as Node
		bus.call("subscribe", &"vfx", Callable(self, "_on_vfx"))
		_vfx_hooked = true


func _untest_hook_bus() -> void:
	if not _vfx_hooked:
		print("  ..  SvcEvents autoload absent in -s mode; bus emission counts skipped")
		return
	var kinds := ["beam_fire", "projectile", "zone_open", "burst", "teleport", "buff"]
	var found: Array = []
	for kind: String in kinds:
		if int(_vfx_kinds.get(kind, 0)) > 0:
			found.append(kind)
	_check("ability layer emits the contracted vfx kinds (%s)" % ", ".join(PackedStringArray(found)), not found.is_empty())


func _on_vfx(payload: Dictionary) -> void:
	var kind := str(payload.get("kind", ""))
	_vfx_kinds[kind] = int(_vfx_kinds.get(kind, 0)) + 1
