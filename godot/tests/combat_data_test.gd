extends SceneTree
## W2 combat-data parity suite: godot --headless -s tests/combat_data_test.gd
##
## Numeric expectations are ported from tests/unit/combat-data.test.ts so the
## Godot port stays byte-for-byte behaviorally identical to the frozen browser
## build (sphere/capsule boundaries, facing mirror, guard rules, combo scaling).
## Extension checks cover the CONTRACTS JSON schema parsing and the loader's
## missing-data boot path. Pure logic only — no rendering, no files written.

var _failures: int = 0
var _count: int = 0
var _skipped: int = 0
## Cleared before each section. A GDScript runtime error aborts the section
## before it can flip this back to true, so a section that died on a script
## error (e.g. a production class that failed to compile) is surfaced as a
## FAIL instead of silently reporting a partial run as green.
var _section_done: bool = false


func _initialize() -> void:
	print("=== stickverse combat data tests ===")
	_section("sphere capsule", _test_sphere_capsule)
	_section("facing mirror", _test_facing_mirror)
	_section("hurtbox stacks", _test_hurtbox_stacks)
	_section("guard rules", _test_guard_rules)
	_section("height levels", _test_height_levels)
	_section("scaling", _test_scaling)
	_section("push out", _test_push_out)
	_section("move def parse", _test_move_def_parse)
	_section("hitbox window", _test_hitbox_window)
	_section("multi hit windows", _test_multi_hit_and_windows)
	_section("move validation", _test_move_validation)
	_section("loader missing data", _test_loader_missing_data)
	_section("loader envelope", _test_loader_envelope)
	_section("real roster data", _test_real_roster_data)
	print("RESULT: %d/%d passed (%d skipped)" % [
		_count - _failures - _skipped, _count, _skipped,
	])
	quit(1 if _failures > 0 else 0)


## Runs one test section and verifies it ran to completion. GDScript aborts
## only the current function on a runtime error, so without this guard a
## section that dies mid-way leaves its checks uncounted and the suite can
## report "all passed" while testing nothing.
func _section(name: String, fn: Callable) -> void:
	_section_done = false
	fn.call()
	if not _section_done:
		_check("%s section ran to completion" % name, false)


func _check(label: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		print("FAIL  ", label)


## An assertion whose target behavior does not exist yet (skip_reason); it is
## counted as SKIPPED, never passed, so the totals stay honest.
func _skip(label: String, skip_reason: String) -> void:
	_count += 1
	_skipped += 1
	print("SKIP  ", label, "— ", skip_reason)


func _check_near(label: String, actual: float, expected: float, tolerance: float = 0.0001) -> void:
	_check("%s (%.4f ~ %.4f)" % [label, actual, expected], absf(actual - expected) <= tolerance)


# --- geometry parity -------------------------------------------------------

func _test_sphere_capsule() -> void:
	# Exact TS expectations: overlap, far, outside capsule cap.
	_check("capsule overlap", CombatGeometry.sphere_capsule_hit(0, 1, 0, 0.25, 0, 1, 0, 0.3, 0.2))
	_check("capsule far miss", not CombatGeometry.sphere_capsule_hit(2, 1, 0, 0.25, 0, 1, 0, 0.3, 0.2))
	_check("capsule above cap", not CombatGeometry.sphere_capsule_hit(0, 2, 0, 0.25, 0, 0.5, 0, 0.2, 0.2))
	# Boundary: radius sum exactly equals distance -> inclusive hit (<=).
	_check("capsule touching counts", CombatGeometry.sphere_capsule_hit(0.5, 1, 0, 0.2, 0, 1, 0, 0.3, 0.3))
	_section_done = true


func _defender(x: float = 4.6) -> Dictionary:
	return {"x": x, "y": 0.0, "z": 0.0, "crouching": false, "airborne": false, "knockdown": false}


func _test_facing_mirror() -> void:
	# TS testAttack parity: offset [1, 1.4, 0], r 0.3, defender standing at 4.6.
	var offset := Vector3(1.0, 1.4, 0.0)
	var defender := _defender()
	var front: Variant = CombatGeometry.test_attack(offset, 0.3, 3.6, 0.0, 0.0, 1, defender)
	_check("hit lands facing +1", front != null)
	_check("hit lands facing -1", CombatGeometry.test_attack(offset, 0.3, 5.6, 0.0, 0.0, -1, defender) != null)
	_check("back-facing swing whiffs", CombatGeometry.test_attack(offset, 0.3, 3.6, 0.0, 0.0, -1, defender) == null)
	if front != null:
		var hit: Dictionary = front
		# Closest capsule is the torso-bottom (smallest overlap); point is pulled
		# 0.6r back from the sphere centre: y = 1.4 - 0.3 * 0.6.
		_check_near("impact x at mirror centre", float(hit["x"]), 4.6)
		_check_near("impact y pulled back", float(hit["y"]), 1.22)
	_section_done = true


func _test_hurtbox_stacks() -> void:
	var standing := CombatGeometry.hurtboxes_for(_defender(1.0))
	_check("standing stack has 3 capsules", standing.size() == 3)
	_check_near("standing top capsule y", float(standing[0]["y"]), 1.49)
	_check_near("standing top capsule x offset", float(standing[0]["x"]), 1.0)
	var crouching := CombatGeometry.hurtboxes_for({"x": 0.0, "y": 0.0, "crouching": true})
	_check_near("crouch top capsule y", float(crouching[0]["y"]), 1.12)
	var downed := CombatGeometry.hurtboxes_for({"knockdown": true})
	_check("knockdown stack has 2 capsules", downed.size() == 2)
	_section_done = true


func _test_guard_rules() -> void:
	# TS isBlocked table.
	_check("standing guard loses to low", not CombatGeometry.is_blocked(&"low", false))
	_check("crouch guard stops low", CombatGeometry.is_blocked(&"low", true))
	_check("standing guard stops overhead", CombatGeometry.is_blocked(&"overhead", false))
	_check("crouch guard loses to overhead", not CombatGeometry.is_blocked(&"overhead", true))
	_check("unblockable always lands", not CombatGeometry.is_blocked(&"unblockable", true))
	_check("mid blockable either way", CombatGeometry.is_blocked(&"mid", false) and CombatGeometry.is_blocked(&"mid", true))
	_section_done = true


func _test_height_levels() -> void:
	_check("low whiffs on airborne", not CombatGeometry.level_reaches(&"low", false, true, false))
	_check("low reaches grounded", CombatGeometry.level_reaches(&"low", false, false, false))
	_check("high misses croucher", not CombatGeometry.level_reaches(&"high", true, false, false))
	_check("high is anti-air", CombatGeometry.level_reaches(&"high", false, true, false))
	_check("overhead reaches croucher", CombatGeometry.level_reaches(&"overhead", true, false, false))
	_check("mid reaches everything", CombatGeometry.level_reaches(&"mid", true, true, false))
	_check("unblockable reaches everything", CombatGeometry.level_reaches(&"unblockable", false, true, true))
	_check("low whiffs on knockdown", not CombatGeometry.level_reaches(&"low", false, false, true))
	_section_done = true


func _test_scaling() -> void:
	# TS scaledDamage expectations against FIGHT.comboScaling.
	var table: Array = CombatGeometry.COMBO_SCALING
	_check("scaling first hit unscaled", CombatGeometry.scaled_damage(100, 0, table) == 100)
	_check("scaling fifth hit", CombatGeometry.scaled_damage(100, 5, table) == 72)
	_check("scaling floors at 0.3", CombatGeometry.scaled_damage(100, 999, table) == 30)
	_check("scaling damage floor 1", CombatGeometry.scaled_damage(10, 999, table) == 3)
	_check("empty table uses TS 0.3 fallback", CombatGeometry.scaled_damage(10, 3, []) == 3)
	_section_done = true


func _test_push_out() -> void:
	var pushed := CombatGeometry.push_out(0.0, 0.0, 1.0, 0.0, 1.0)
	_check_near("push moves a back", float(pushed["ax"]), -0.5)
	_check_near("push moves b forward", float(pushed["bx"]), 1.5)
	var separated := CombatGeometry.push_out(0.0, 0.0, 3.0, 0.0, 1.0)
	_check("separated bodies untouched", float(separated["bx"]) == 3.0 and float(separated["ax"]) == 0.0)
	var stacked := CombatGeometry.push_out(0.0, 0.0, 0.0, 0.0, 1.0)
	_check("exact stack stays put", float(stacked["bx"]) == 0.0)
	_section_done = true


# --- frame data ------------------------------------------------------------

func _move_dict(move_id: String, kind: String = "normal") -> Dictionary:
	return {
		"id": move_id,
		"name": move_id,
		"kind": kind,
		"startup": 5,
		"active": 4,
		"recovery": 16,
		"duration": 25,
		"damage": 30,
		"reach": 1.1,
		"hitLevel": "mid",
		"hitOffsetX": 0.8,
		"hitOffsetY": 1.1,
		"hitRadius": 0.42,
		"hitstun": 12,
		"blockstun": 8,
		"hitstop": 4,
		"guardDamage": 6,
		"knockback": {"x": 2.2, "y": 0.0},
		"launch": false,
		"knockdown": false,
		"chains": [],
		"energyCost": 0,
		"cooldownTicks": 0,
		"airOk": false,
		"groundOk": true,
		"ability": null,
		"motion": "jab",
		"impact": "slash",
		"animation": "goku_anim_n0",
		"button": "light",
		"input": "LIGHT",
		"totalHits": 1,
	}


func _test_move_def_parse() -> void:
	var data := _move_dict("goku_n0")
	data["chains"] = [{"target": "goku_n1", "requiresForward": true, "requiresDown": false}]
	var move := MoveDef.from_dict(data)
	_check("move id parsed", move.get_id() == &"goku_n0")
	_check("frame data parsed", move.get_startup() == 5 and move.get_active() == 4 and move.get_recovery() == 16 and move.get_duration() == 25)
	_check("damage/reach parsed", is_equal_approx(move.get_damage(), 30.0) and is_equal_approx(move.get_reach(), 1.1))
	_check("hit level parsed", move.get_hit_level() == &"mid")
	_check("hit offset vector", move.get_hit_offset().is_equal_approx(Vector3(0.8, 1.1, 0.0)))
	_check("hit radius", is_equal_approx(move.get_hit_radius(), 0.42))
	_check("stun values", move.get_hitstun() == 12 and move.get_blockstun() == 8 and move.get_hitstop() == 4)
	_check("guard damage", move.get_guard_damage() == 6)
	_check("knockback vector2", move.get_knockback().is_equal_approx(Vector2(2.2, 0.0)))
	_check("launch/knockdown false", not move.is_launch() and not move.is_knockdown())
	_check("energy/cooldown parsed", move.get_energy_cost() == 0 and move.get_cooldown_ticks() == 0)
	_check("air/ground flags", not move.is_air_ok() and move.is_ground_ok())
	_check("ability null", move.get_ability() == null)
	_check("motion tag", move.get_motion() == &"jab")
	_check("impact profile", move.get_impact() == &"slash")
	_check("animation id", move.get_animation() == &"goku_anim_n0")
	_check("button/input text", move.get_button() == &"light" and move.get_input_text() == "LIGHT")
	_check("total hits", move.get_total_hits() == 1)
	_check("kind normal", move.get_kind() == MoveDef.MoveKind.NORMAL and move.get_kind_name() == &"normal")
	_check("chain parsed", move.get_chains().size() == 1 and move.get_chain_targets().has(&"goku_n1"))
	var chain: Dictionary = move.get_chains()[0]
	_check("chain forward flag", bool(chain["requires_forward"]) and not bool(chain["requires_down"]))
	_check("chain gated on forward", move.can_chain_into(&"goku_n1", true, false))
	_check("chain accepts String target", move.can_chain_into("goku_n1", true, false))
	_check("chain blocked without forward", not move.can_chain_into(&"goku_n1", false, false))
	_check("chain unknown target", not move.can_chain_into(&"goku_n9", true, false))
	_check("phase startup", move.state_at(0) == MoveDef.MoveState.STARTUP and move.state_at(4) == MoveDef.MoveState.STARTUP)
	_check("phase active", move.state_at(5) == MoveDef.MoveState.ACTIVE and move.state_at(8) == MoveDef.MoveState.ACTIVE)
	_check("phase recovery", move.state_at(9) == MoveDef.MoveState.RECOVERY and move.state_at(24) == MoveDef.MoveState.RECOVERY)
	_check("phase inactive after duration", move.state_at(25) == MoveDef.MoveState.INACTIVE)
	_check("hit active window", not move.is_hit_active(4) and move.is_hit_active(5) and move.is_hit_active(8) and not move.is_hit_active(9))
	_check("active_range inclusive", move.active_range() == Vector2i(5, 8))
	_check("valid move has no errors", move.validate().is_empty())

	# Duck-typed bridge used by Arbiter._field via Object.get().
	_check("_get bridge damage", is_equal_approx(float(move.get("damage")), 30.0))
	_check("_get bridge kind", str(move.get("kind")) == "normal")
	_check("_get bridge hit level", str(move.get("hitLevel")) == "mid")
	_check("_get bridge hits array", typeof(move.get("hits")) == TYPE_ARRAY)

	# Single-window moves synthesize one hit window from the flat fields.
	var synthesized := move.get_hits()
	_check("synthetic hit count", synthesized.size() == 1)
	var first_hit: Dictionary = synthesized[0]
	_check("synthetic hit id", String(first_hit["id"]) == "goku_n0_h0")
	_check("synthetic hit ticks", int(first_hit["start"]) == 5 and int(first_hit["end"]) == 8)
	var first_offset: Vector3 = first_hit["offset"]
	_check("synthetic hit offset", first_offset.is_equal_approx(Vector3(0.8, 1.1, 0.0)))
	_check("synthetic total hits", move.get_total_hits() == 1)

	var derived := MoveDef.from_dict({
		"id": "derived", "startup": 3, "active": 2, "recovery": 10,
		"damage": 5, "hitRadius": 0.2, "hitstun": 4,
	})
	_check("duration derived from phases", derived.get_duration() == 15 and derived.get_recovery() == 10)
	_check("missing tier defaults to mid", derived.get_hit_level() == &"mid")
	_section_done = true


func _test_hitbox_window() -> void:
	var move := MoveDef.from_dict(_move_dict("goku_n0"))
	var hitbox := move.get_hitbox()
	_check("hitbox window ticks", hitbox.start_tick == 5 and hitbox.end_tick == 8)
	_check("hitbox active frames", hitbox.active_at(5) and hitbox.active_at(8) and not hitbox.active_at(4) and not hitbox.active_at(9))
	_check("hitbox lasts active ticks", hitbox.duration_ticks() == 4)
	var front := hitbox.world_center(3.6, 0.0, 0.0, 1)
	_check("hitbox centre mirrors forward", front.is_equal_approx(Vector3(4.4, 1.1, 0.0)))
	var back := hitbox.world_center(3.6, 0.0, 0.0, -1)
	_check("hitbox centre mirrors backward", back.is_equal_approx(Vector3(2.8, 1.1, 0.0)))
	var sphere := hitbox.sphere(3.6, 0.0, 0.0, -1)
	_check_near("hitbox sphere x", float(sphere["x"]), 2.8)
	_check_near("hitbox sphere radius", float(sphere["radius"]), 0.42)
	_section_done = true


func _test_multi_hit_and_windows() -> void:
	var data := _move_dict("goku_multi", "special")
	data["hits"] = [
		{
			"start": 5, "end": 6, "offsetX": 0.8, "offsetY": 1.1, "radius": 0.42,
			"damage": 20, "hitLevel": "mid", "hitstun": 12, "blockstun": 8,
			"hitstop": 4, "knockback": {"x": 1.0, "y": 0.0}, "launch": false,
			"knockdown": false, "guardDamage": 6, "impact": "energy",
		},
		{
			"start": 9, "end": 10, "offsetX": 0.9, "offsetY": 1.2, "radius": 0.48,
			"damage": 25, "hitLevel": "overhead", "hitstun": 16, "blockstun": 10,
			"hitstop": 6, "knockback": {"x": 2.0, "y": 0.4}, "launch": true,
			"knockdown": false, "guardDamage": 8, "impact": "energy",
		},
	]
	data["totalHits"] = 2
	data["invuln"] = [3, 8]
	data["counterWindow"] = [4, 12]
	data["chainWindow"] = [4, 25]
	data["lunge"] = {"tick": 4, "speed": 3.0, "ticks": 8}
	var move := MoveDef.from_dict(data)
	var hits := move.get_hits()
	_check("multi-hit count", hits.size() == 2 and move.has_multi_hits())
	var second: Dictionary = hits[1]
	_check("second hit ticks", int(second["start"]) == 9 and int(second["end"]) == 10)
	_check("second hit damage", is_equal_approx(float(second["damage"]), 25.0))
	_check("second hit level", second["hit_level"] == &"overhead")
	_check("second hit id stable", String(second["id"]) == "goku_multi_h1")
	_check("second hit launch flag", bool(second["launch"]))
	var second_offset: Vector3 = second["offset"]
	_check("second hit offset", second_offset.is_equal_approx(Vector3(0.9, 1.2, 0.0)))
	_check("total hits from window count", move.get_total_hits() == 2)
	_check("invuln window parsed", move.get_invuln() == [3, 8])
	_check("invuln tick check", move.is_invulnerable_at(3) and move.is_invulnerable_at(8) and not move.is_invulnerable_at(2))
	_check("counter window parsed", move.in_counter_window(12) and not move.in_counter_window(13))
	_check("chain window parsed", move.in_chain_window(4) and not move.in_chain_window(3))
	_check("lunge parsed", int(move.get_lunge().get("tick", 0)) == 4 and int(move.get_lunge().get("ticks", 0)) == 8)
	_check("_get bridge exposes hits", typeof(move.get("hits")) == TYPE_ARRAY)
	_check("multi-hit validates", move.validate().is_empty())
	_section_done = true


func _test_move_validation() -> void:
	var broken := _move_dict("goku_bad")
	broken["duration"] = 5
	broken["hitRadius"] = 0.0
	broken["damage"] = 0
	broken["hitstun"] = 0
	broken["airOk"] = false
	broken["groundOk"] = false
	var errors := MoveDef.from_dict(broken).validate()
	_check("validate flags overlong window", errors.size() >= 4 and _contains(errors, "exceeds duration"))
	_check("validate flags zero radius", _contains(errors, "hit radius"))
	_check("validate flags zero damage", _contains(errors, "damage must be"))
	_check("validate flags zero hitstun", _contains(errors, "hitstun"))
	_check("validate flags unusable move", _contains(errors, "neither air nor ground"))
	_section_done = true


func _contains(errors: PackedStringArray, fragment: String) -> bool:
	for error in errors:
		if error.contains(fragment):
			return true
	return false


# --- loader ----------------------------------------------------------------

func _test_loader_missing_data() -> void:
	MoveLoader.clear_cache()
	var missing := MoveLoader.load_fighter(&"__w2_missing_fighter__")
	_check("missing fighter returns empty envelope", missing.is_empty())
	_check("missing fighter is not cached", not MoveLoader.is_loaded(&"__w2_missing_fighter__"))
	_check("missing fighter has no file", not MoveLoader.has_fighter(&"__w2_missing_fighter__"))
	_check("missing re-load stays empty", MoveLoader.load_fighter(&"__w2_missing_fighter__").is_empty())
	_check("empty id rejected", MoveLoader.load_fighter(&"").is_empty())
	_check("string fighter id accepted", MoveLoader.load_fighter("__w2_missing_fighter__").is_empty())
	_check("id-less dictionary rejected", MoveLoader.from_dictionary({}).is_empty())
	var listed := MoveLoader.list_fighter_ids()
	_check("roster listing is an array", listed is Array)
	_section_done = true


func _fighter_dict() -> Dictionary:
	var moves: Array = []
	for i in 8:
		moves.append(_move_dict("test_n%d" % i, "normal"))
	for i in 4:
		var special := _move_dict("test_s%d" % i, "special")
		special["energyCost"] = 25
		special["cooldownTicks"] = 90
		moves.append(special)
	var ultimate := _move_dict("test_ult", "ultimate")
	ultimate["energyCost"] = 100
	ultimate["cooldownTicks"] = 1500
	moves.append(ultimate)
	return {
		"id": "test",
		"universe": "testverse",
		"name": "Test",
		"archetype": "rushdown",
		"stats": {"maxHealth": 1000, "walkSpeed": 3.2},
		"style": {"bulk": 1.0, "outfit": "gi"},
		"normalSet": {
			"lightChain": ["test_n0", "test_n1", "test_n2"],
			"heavy": "test_n3",
			"forwardHeavy": "test_n4",
			"downHeavy": "test_n5",
			"airLight": "test_n6",
			"airHeavy": "test_n7",
		},
		"specials": ["test_s0", "test_s1", "test_s2", "test_s3"],
		"ultimate": "test_ult",
		"forms": [{"name": "Form", "shortName": "F", "multipliers": {"damage": 1.1}}],
		"challenge": {"description": "Win", "metric": "wins", "target": 1},
		"unlockCost": 0,
		"moves": moves,
	}


func _test_loader_envelope() -> void:
	var definition := MoveLoader.from_dictionary(_fighter_dict())
	_check("envelope id", definition.get("id", &"") == &"test")
	var def_moves: Dictionary = definition["moves"]
	_check("envelope has 13 moves", def_moves.size() == 13)
	var expected_normals: Array[StringName] = [
		&"test_n0", &"test_n1", &"test_n2", &"test_n3",
		&"test_n4", &"test_n5", &"test_n6", &"test_n7",
	]
	var normals := MoveLoader.normal_ids(definition)
	_check("normal ids canonical order", normals == expected_normals)
	var specials: Array[StringName] = definition["specials"]
	_check("four specials", specials.size() == 4)
	_check("ultimate id", definition["ultimate"] == &"test_ult")
	var normal_move := MoveLoader.get_move(definition, &"test_n0")
	_check("get_move returns MoveDef", normal_move != null and normal_move.get_kind() == MoveDef.MoveKind.NORMAL)
	_check("get_move accepts String id", MoveLoader.get_move(definition, "test_n0") != null)
	_check("get_move unknown is null", MoveLoader.get_move(definition, &"nope") == null)
	var special_move := MoveLoader.get_move(definition, &"test_s0")
	_check("special kind", special_move != null and special_move.get_kind() == MoveDef.MoveKind.SPECIAL)
	_check("special economy", special_move.get_energy_cost() == 25 and special_move.get_cooldown_ticks() == 90)
	var ultimate_move := MoveLoader.get_move(definition, &"test_ult")
	_check("ultimate kind and cost", ultimate_move != null and ultimate_move.get_kind() == MoveDef.MoveKind.ULTIMATE and ultimate_move.get_energy_cost() == 100)
	_check("move ids sorted count", MoveLoader.move_ids(definition).size() == 13)
	var meta: Dictionary = definition["meta"]
	_check("meta name", meta["name"] == "Test")
	_check("meta universe", meta["universe"] == &"testverse")
	_check("meta unlock cost", int(meta["unlock_cost"]) == 0)
	_check("meta source", String(meta["source"]) == "<memory>")
	var forms: Array = definition["forms"]
	var stats: Dictionary = definition["stats"]
	var style: Dictionary = definition["style"]
	_check("forms passed through", forms.size() == 1)
	_check("stats passed through", int(stats["maxHealth"]) == 1000)
	_check("style passed through", is_equal_approx(float(style["bulk"]), 1.0))
	var valid := MoveLoader.validate_fighter(definition)
	_check("synthetic fighter validates clean", valid.is_empty())

	var broken := _fighter_dict()
	var broken_moves: Array = broken["moves"]
	broken["moves"] = broken_moves.slice(0, 5)
	var broken_errors := MoveLoader.validate_fighter(MoveLoader.from_dictionary(broken))
	_check("short roster reports errors", broken_errors.size() > 0)
	_section_done = true


## End-to-end check against W5's exported roster, skipped while data is absent
## so this suite still runs in a bare checkout.
func _test_real_roster_data() -> void:
	var ids := MoveLoader.list_fighter_ids()
	if ids.is_empty():
		# skip_reason: the W5 roster export is absent in this checkout; the
		# loader sections above still cover the envelope pipeline end to end.
		_skip("every roster fighter loads and validates", "roster JSON not exported yet")
		_skip("roster exposes 25 fighters", "roster JSON not exported yet")
		_skip("multi-hit windows survive the loader", "roster JSON not exported yet")
		_skip("loaded fighter is cached", "roster JSON not exported yet")
		_section_done = true
		return
	var failures := PackedStringArray()
	var loaded := 0
	var multi_hits := 0
	for fighter_id in ids:
		var definition := MoveLoader.load_fighter(fighter_id)
		if definition.is_empty():
			failures.append("%s failed to load" % fighter_id)
			continue
		loaded += 1
		var moves: Dictionary = definition["moves"]
		if moves.size() != 13:
			failures.append("%s has %d moves, expected 13" % [fighter_id, moves.size()])
		var errors := MoveLoader.validate_fighter(definition)
		if not errors.is_empty():
			failures.append("%s: %s" % [fighter_id, errors[0]])
		var raw := MoveLoader.load_fighter_json(fighter_id)
		if raw.is_empty() or not (raw.get("moves", null) is Array):
			failures.append("%s raw JSON has no moves[]" % fighter_id)
		for move_id in moves.keys():
			var move: MoveDef = moves[move_id]
			if move.get_hits().size() != move.get_total_hits():
				failures.append("%s/%s windows %d != totalHits %d" % [
					fighter_id, move_id, move.get_hits().size(), move.get_total_hits(),
				])
			if move.has_multi_hits():
				multi_hits += 1
	for failure in failures:
		print("    ", failure)
	_check("every roster fighter loads and validates", failures.is_empty())
	_check("roster exposes 25 fighters", ids.size() == 25 and loaded == 25)
	_check("multi-hit windows survive the loader", multi_hits > 0)
	if loaded > 0:
		_check("loaded fighter is cached", MoveLoader.is_loaded(ids[0]))
	_section_done = true
