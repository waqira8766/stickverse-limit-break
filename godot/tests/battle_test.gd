extends SceneTree
## W3 combat suite — run headless:
##   godot --headless -s tests/battle_test.gd
##
## Covers the deterministic combat heart: light hit landing (health/hitstun/
## events), hit-once-per-window, guard meter + break, parry window, height rules
## (low/crouch, overhead, unblockable), combo scaling table, counters, round and
## match transitions, timeout, pushbox separation and same-input determinism.
## Pure logic only — no rendering, no autoload dependency (bus is injected).

## Battle is loaded lazily at runtime, not preload()d: in headless `-s` runs a
## compile-time preload compiles battle.gd BEFORE the engine registers the
## SvcEvents autoload named global (referenced by Battle._default_bus), so the
## script fails to compile and `.new()` does not exist. Loading inside
## _initialize() — after autoloads exist — compiles cleanly and still
## exercises the real Battle class. (Production wart reported: battle.gd
## references the bare SvcEvents identifier, which only resolves in-game.)
var BattleLib: Variant = null
const ArbiterLib := preload("res://scripts/combat/arbiter.gd")
const RngLib := preload("res://scripts/core/rng.gd")
const InputFrame := preload("res://scripts/core/input_frame.gd")

var _failures: int = 0
var _count: int = 0
var _skipped: int = 0
## Cleared before each section. A GDScript runtime error aborts the section
## before it can flip this back to true, so a section that died on a script
## error (e.g. a production class that failed to compile) is surfaced as a
## FAIL instead of silently reporting a partial run as green.
var _section_done: bool = false


class FakeBus:
	extends RefCounted

	var counts: Dictionary = {}
	var log: Array = []

	func emit_event(event_name: StringName, payload: Dictionary = {}) -> void:
		counts[event_name] = int(counts.get(event_name, 0)) + 1
		log.append({"name": event_name, "payload": payload})

	func subscribe(_event_name: StringName, _handler: Callable) -> Callable:
		return Callable()

	func unsubscribe(_event_name: StringName, _handler: Callable) -> void:
		pass

	func count(event_name: StringName) -> int:
		return int(counts.get(event_name, 0))

	func last(event_name: StringName) -> Dictionary:
		for i in range(log.size() - 1, -1, -1):
			var entry: Dictionary = log[i]
			if StringName(entry["name"]) == event_name:
				return entry["payload"]
		return {}


func _initialize() -> void:
	print("=== stickverse combat tests (W3) ===")
	BattleLib = load("res://scripts/combat/battle.gd")
	_section("scaling table", _test_scaling_table)
	_section("height rules", _test_height_rules)
	_section("light hit lands", _test_light_hit_lands)
	_section("hit once per window", _test_hit_once_per_window)
	_section("block guard and break", _test_block_guard_and_break)
	_section("parry window", _test_parry_window)
	_section("counter hit and repulsion", _test_counter_hit_and_repulsion)
	_section("walk and pushbox", _test_walk_and_pushbox)
	_section("round and match flow", _test_round_and_match_flow)
	_section("timeout", _test_timeout)
	_section("fighter sim binding", _test_fighter_sim_binding)
	_section("determinism", _test_determinism)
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


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


## An assertion whose target behavior does not exist yet (skip_reason); it is
## counted as SKIPPED, never passed, so the totals stay honest.
func _skip(name: String, skip_reason: String) -> void:
	_count += 1
	_skipped += 1
	print("SKIP  ", name, "— ", skip_reason)


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------

func _make_def(id: String, health: float) -> Dictionary:
	return {
		"id": id,
		"name": id.capitalize(),
		"universe": "test",
		"stats": {
			"maxHealth": health,
			"walkSpeed": 3.2,
			"runSpeed": 6.4,
			"jumpSpeed": 11.5,
			"weight": 1.0,
			"damageMultiplier": 1.0,
			"energyRegen": 0.05,
		},
		"style": {"energy": "#7dd87d", "palette": {"energy": "#7dd87d"}},
		"forms": [],
	}


func _make_move(hit_overrides: Dictionary = {}, move_overrides: Dictionary = {}) -> Dictionary:
	var hit := {
		"id": "dummy_n0_h0",
		"start": 0,
		"end": 5,
		"offset": Vector3(0.8, 1.1, 0.0),
		"radius": 0.42,
		"damage": 30.0,
		"hit_level": "mid",
		"hitstun": 12,
		"blockstun": 8,
		"hitstop": 4,
		"knockback": Vector3(2.2, 0.0, 0.0),
		"launch": false,
		"knockdown": false,
		"impact": "fist",
		"guard_damage": 6.0,
	}
	for key in hit_overrides.keys():
		hit[key] = hit_overrides[key]
	var move := {"id": "dummy_n0", "name": "Jab", "kind": "normal", "duration": 25, "hits": [hit]}
	for key in move_overrides.keys():
		move[key] = move_overrides[key]
	return move


func _make_sim_move() -> Dictionary:
	# Shape matches W4 FighterSim's normalized move dicts (offset/knockback as
	# arrays) so both the sim's state machine and the arbiter read it directly.
	return {
		"id": "test_n0",
		"name": "Jab",
		"kind": "normal",
		"button": "light",
		"startup": 0,
		"active": 6,
		"recovery": 19,
		"duration": 25,
		"cost": 0,
		"cooldown": 0,
		"ground_ok": true,
		"air_ok": false,
		"hits": [{
			"id": "test_n0_h0",
			"start": 0,
			"end": 5,
			"offset": [0.8, 1.1, 0.0],
			"radius": 0.42,
			"damage": 30.0,
			"hit_level": "mid",
			"hitstun": 12,
			"blockstun": 8,
			"hitstop": 4,
			"knockback": [2.2, 0.0, 0.0],
			"launch": false,
			"guard_damage": 6.0,
			"impact": "fist",
		}],
	}


func _new_battle(seed_value: Variant = 1234) -> Dictionary:
	var bus := FakeBus.new()
	var battle: Variant = BattleLib.new(bus, {"seed": seed_value})
	battle.start_match(_make_def("alpha", 1000.0), _make_def("beta", 1000.0))
	return {"battle": battle, "bus": bus}


func _skip_intro(battle: Variant) -> void:
	var guard := 0
	while battle.phase == "intro" and guard < 400:
		battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
		guard += 1


func _setup_attack(battle: Variant, hit_overrides: Dictionary = {}) -> Dictionary:
	var attacker: Dictionary = battle.fighters[0]
	var defender: Dictionary = battle.fighters[1]
	attacker["x"] = -0.5
	attacker["y"] = 0.0
	attacker["z"] = 0.0
	attacker["facing"] = 1
	attacker["state"] = "attack"
	attacker["state_age"] = 0
	var move := _make_move(hit_overrides)
	attacker["move"] = move
	attacker["move_id"] = move["id"]
	attacker["move_tick"] = 1
	attacker["used_hits"] = []
	defender["x"] = 0.55
	defender["y"] = 0.0
	defender["z"] = 0.0
	defender["facing"] = -1
	return move


func _attack_state(hit_overrides: Dictionary = {}) -> Dictionary:
	return {
		"x": -0.5, "y": 0.0, "z": 0.0, "facing": 1,
		"move_tick": 1, "combo_hits": 0, "combo_damage": 0.0,
		"damage_multiplier": 1.0, "used_hits": [],
		"move": _make_move(hit_overrides),
	}


func _defender_state(overrides: Dictionary = {}) -> Dictionary:
	var state := {
		"x": 0.55, "y": 0.0, "z": 0.0, "facing": -1,
		"state": "idle", "crouching": false, "grounded": true,
		"health": 1000.0, "max_health": 1000.0, "guard": 100.0,
		"block_ticks": 0, "parry_cooldown": 0, "invuln_ticks": 0,
		"combo_hits": 0, "counter_used": false,
	}
	for key in overrides.keys():
		state[key] = overrides[key]
	return state


# ---------------------------------------------------------------------------
# Pure arbiter rules
# ---------------------------------------------------------------------------

func _test_scaling_table() -> void:
	_check("scaling hit 0 = 100%", ArbiterLib.scaled_damage(100.0, 0) == 100)
	_check("scaling hit 1 = 94%", ArbiterLib.scaled_damage(100.0, 1) == 94)
	_check("scaling hit 5 = 72%", ArbiterLib.scaled_damage(100.0, 5) == 72)
	_check("scaling hit 19 = 30%", ArbiterLib.scaled_damage(100.0, 19) == 30)
	_check("scaling clamps past table", ArbiterLib.scaled_damage(100.0, 40) == 30)
	_check("scaling floors at 1", ArbiterLib.scaled_damage(1.0, 19) == 1)
	_check("scaling multiplier applies", ArbiterLib.scaled_damage(100.0, 0, 1.5) == 150)
	_section_done = true


func _test_height_rules() -> void:
	_check("low blocked crouching", ArbiterLib.is_blocked("low", true))
	_check("low pierces standing guard", not ArbiterLib.is_blocked("low", false))
	_check("overhead blocked standing", ArbiterLib.is_blocked("overhead", false))
	_check("overhead pierces crouch guard", not ArbiterLib.is_blocked("overhead", true))
	_check("mid blocked both stances", ArbiterLib.is_blocked("mid", true) and ArbiterLib.is_blocked("mid", false))
	_check("unblockable pierces guard", not ArbiterLib.is_blocked("unblockable", true))

	var low_hit := ArbiterLib.normalize_melee(_make_move({"hit_level": "low"})["hits"][0], "normal")
	var stand_block := ArbiterLib.resolve_hit(_attack_state(), _defender_state({"state": "block", "block_ticks": 20}), low_hit, Vector3(0.8, 1.1, 0.0))
	_check("low hits standing block", low_hit.hit_level == "low" and stand_block.hit and not stand_block.blocked)
	var crouch_block := ArbiterLib.resolve_hit(_attack_state(), _defender_state({"state": "block", "crouching": true, "block_ticks": 20}), low_hit, Vector3(0.8, 1.1, 0.0))
	_check("crouch guard stops low", crouch_block.blocked)

	var overhead_hit := ArbiterLib.normalize_melee(_make_move({"hit_level": "overhead"})["hits"][0], "normal")
	var overhead_crouch := ArbiterLib.resolve_hit(_attack_state(), _defender_state({"state": "block", "crouching": true, "block_ticks": 20}), overhead_hit, Vector3(0.8, 1.1, 0.0))
	_check("crouch guard loses to overhead", overhead_crouch.hit and not overhead_crouch.blocked)

	var ultimate_hit := ArbiterLib.normalize_melee(_make_move({"hit_level": "unblockable"}, {"kind": "ultimate"})["hits"][0], "ultimate")
	var ultimate_parry := ArbiterLib.resolve_hit(_attack_state(), _defender_state({"state": "block", "block_ticks": 1}), ultimate_hit, Vector3(0.8, 1.1, 0.0))
	_check("unblockable ultimate pierces parry", ultimate_parry.hit and not ultimate_parry.parried and not ultimate_parry.blocked)

	# resolve_attack geometry: contact vs whiff.
	var hit_result: Dictionary = ArbiterLib.resolve_attack(_attack_state(), _defender_state(), _make_move(), RngLib.new(7))
	_check("resolve_attack connects", hit_result.hit and not hit_result.blocked)
	_check("resolve_attack damage 30", is_equal_approx(float(hit_result.damage), 30.0))
	_check("resolve_attack knockback faces forward", hit_result.knockback.x > 0.0)
	_check("resolve_attack hitstop 4", int(hit_result.hitstop_ticks) == 4)
	var whiff: Dictionary = ArbiterLib.resolve_attack(_attack_state(), _defender_state({"x": 6.0}), _make_move(), RngLib.new(7))
	_check("resolve_attack whiffs out of range", not whiff.hit)
	var invuln: Dictionary = ArbiterLib.resolve_attack(_attack_state(), _defender_state({"invuln_ticks": 4}), _make_move(), RngLib.new(7))
	_check("resolve_attack respects invuln", not invuln.hit)
	_section_done = true


# ---------------------------------------------------------------------------
# Battle integration
# ---------------------------------------------------------------------------

func _test_light_hit_lands() -> void:
	var env := _new_battle()
	var battle: Variant = env["battle"]
	var bus: FakeBus = env["bus"]
	_skip_intro(battle)
	_check("intro advances to fight", battle.phase == "fight")
	_check("round timer at 99s", battle.round_time_seconds() == 99)
	_setup_attack(battle)
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("hit event emitted", bus.count(&"hit") == 1)
	_check("combo event emitted", bus.count(&"combo") == 1)
	_check("health drops by 30", is_equal_approx(float(battle.fighters[1]["health"]), 970.0))
	_check("hitstun applied (12)", int(battle.fighters[1]["hitstun_ticks"]) == 12)
	_check("defender enters hitstun", str(battle.fighters[1]["state"]) == "hitstun")
	_check("attacker combo counted", int(battle.fighters[0]["combo_hits"]) == 1)
	_check("hitstop engaged", battle.hitstop_ticks > 0)
	var payload: Dictionary = bus.last(&"hit")
	_check("hit payload has TS keys", payload.has("attackerId") and payload.has("defenderId") and payload.has("rawDamage") and payload.has("point"))
	_check("hit payload has CONTRACTS aliases", payload.has("attacker") and payload.has("defender") and payload.has("blocked") and payload.has("parried") and payload.has("move_id") and payload.has("x") and payload.has("y") and payload.has("z"))
	_check("hit payload identifies move", str(payload.get("move_id", "")) == "dummy_n0")
	_check("hit payload marks unblocked", bool(payload.get("blocked", true)) == false)
	_section_done = true


func _test_hit_once_per_window() -> void:
	var env := _new_battle()
	var battle: Variant = env["battle"]
	_skip_intro(battle)
	_setup_attack(battle)
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	var after_first := float(battle.fighters[1]["health"])
	battle.hitstop_ticks = 0
	battle.fighters[1]["invuln_ticks"] = 0
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("same window cannot hit twice", is_equal_approx(float(battle.fighters[1]["health"]), after_first))
	_section_done = true


func _test_block_guard_and_break() -> void:
	var env := _new_battle()
	var battle: Variant = env["battle"]
	var bus: FakeBus = env["bus"]
	_skip_intro(battle)
	_setup_attack(battle)
	battle.fighters[1]["state"] = "block"
	battle.fighters[1]["block_ticks"] = 20
	var block_frame := InputFrame.make(SimConst.BTN.BLOCK, 0, 0.0, 0.0)
	battle.tick(InputFrame.EMPTY, block_frame)
	_check("block event emitted", bus.count(&"block") == 1)
	_check("no hit event on block", bus.count(&"hit") == 0)
	_check("normal chip is zero", is_equal_approx(float(battle.fighters[1]["health"]), 1000.0))
	_check("guard absorbs 6", is_equal_approx(float(battle.fighters[1]["guard"]), 94.0))
	_check("block push shoves defender", float(battle.fighters[1]["vx"]) > 0.0)
	_check("blockstop applied", int(battle.fighters[1].get("blockstun_ticks", 0)) > 0)

	# Guard break: 5 guard left, 6 guard damage → break.
	var env2 := _new_battle()
	var battle2: Variant = env2["battle"]
	var bus2: FakeBus = env2["bus"]
	_skip_intro(battle2)
	_setup_attack(battle2)
	battle2.fighters[1]["state"] = "block"
	battle2.fighters[1]["block_ticks"] = 20
	battle2.fighters[1]["guard"] = 5.0
	battle2.tick(InputFrame.EMPTY, block_frame)
	_check("guard break stuns defender", str(battle2.fighters[1]["state"]) == "hitstun")
	_check("guard resets to 30 on break", is_equal_approx(float(battle2.fighters[1]["guard"]), 30.0))
	_check("guard break hitstun 58", int(battle2.fighters[1]["hitstun_ticks"]) == 58)
	# The guardBreak fighter event is queued while the hit resolves and only
	# drains to the bus on the next full tick (battle drains events before it
	# resolves melee), so flush past the block hitstop before asserting it.
	for i in 4:
		battle2.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("guard break event fired", bus2.count(&"fighterEvent") >= 1)
	_section_done = true


func _test_parry_window() -> void:
	var env := _new_battle()
	var battle: Variant = env["battle"]
	var bus: FakeBus = env["bus"]
	_skip_intro(battle)
	_setup_attack(battle)
	battle.fighters[1]["state"] = "block"
	battle.fighters[1]["block_ticks"] = 2
	var block_frame := InputFrame.make(SimConst.BTN.BLOCK, 0, 0.0, 0.0)
	battle.tick(InputFrame.EMPTY, block_frame)
	_check("parry event emitted", bus.count(&"parry") == 1)
	_check("parry deals no health damage", is_equal_approx(float(battle.fighters[1]["health"]), 1000.0))
	_check("parry grants invuln", int(battle.fighters[1]["invuln_ticks"]) > 0)
	_check("parry sets cooldown", int(battle.fighters[1]["parry_cooldown"]) > 0)
	_check("parry stuns attacker", str(battle.fighters[0]["state"]) == "hitstun" and int(battle.fighters[0]["hitstun_ticks"]) == 30)
	_check("parry announce fired", bus.count(&"announce") >= 1)

	# Outside the window (block_ticks 20) the same setup blocks instead.
	var late: Dictionary = ArbiterLib.resolve_hit(_attack_state(), _defender_state({"state": "block", "block_ticks": 20}), ArbiterLib.normalize_melee(_make_move()["hits"][0], "normal"), Vector3(0.8, 1.1, 0.0))
	_check("late guard does not parry", late.blocked and not late.parried)
	_check("parry announce names the parry", str(bus.last(&"announce").get("text", "")) == "PERFECT PARRY")
	_section_done = true


func _test_counter_hit_and_repulsion() -> void:
	# Counter hit: defender mid-attack → 1.08 damage, +4 hitstun, +3 hitstop.
	var counter_hit: Dictionary = ArbiterLib.resolve_hit(_attack_state(), _defender_state({"state": "attack"}), ArbiterLib.normalize_melee(_make_move()["hits"][0], "normal"), Vector3(0.8, 1.1, 0.0))
	_check("counter hit flagged", counter_hit.counter)
	_check("counter hit damage 32", is_equal_approx(float(counter_hit.damage), 32.0))
	_check("counter hit hitstun +4", int(counter_hit.hitstun_ticks) == 16)
	_check("counter hit hitstop +3", int(counter_hit.hitstop_ticks) == 7)

	# Repulsion: defender's move holds a live counter window (its own hit
	# window sits outside the active tick so only the reflect can occur).
	var counter_move := _make_move({"start": 20, "end": 22}, {"counter_window": [0, 5]})
	var defender := _defender_state({"state": "attack", "move": counter_move, "move_tick": 2})
	var reflected: Dictionary = ArbiterLib.resolve_hit(_attack_state(), defender, ArbiterLib.normalize_melee(_make_move()["hits"][0], "normal"), Vector3(0.8, 1.1, 0.0))
	_check("counter window reflects", reflected.countered)
	_check("reflect deals 52 to attacker", is_equal_approx(float(reflected.attacker_health_loss), 52.0))

	var env := _new_battle()
	var battle: Variant = env["battle"]
	var bus: FakeBus = env["bus"]
	_skip_intro(battle)
	_setup_attack(battle)
	battle.fighters[1]["state"] = "attack"
	battle.fighters[1]["move"] = counter_move
	battle.fighters[1]["move_tick"] = 2
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("repulsion parry event", bus.count(&"parry") == 1)
	_check("repulsion damages attacker", is_equal_approx(float(battle.fighters[0]["health"]), 948.0))
	_check("repulsion does not damage defender", is_equal_approx(float(battle.fighters[1]["health"]), 1000.0))
	_section_done = true


func _test_walk_and_pushbox() -> void:
	var env := _new_battle()
	var battle: Variant = env["battle"]
	_skip_intro(battle)
	var start_gap := absf(float(battle.fighters[0]["x"]) - float(battle.fighters[1]["x"]))
	for i in 120:
		battle.tick(InputFrame.make(SimConst.BTN.RIGHT, 0, 1.0, 0.0), InputFrame.make(SimConst.BTN.LEFT, 0, -1.0, 0.0))
	var gap := absf(float(battle.fighters[0]["x"]) - float(battle.fighters[1]["x"]))
	_check("idle walk closes distance", gap < start_gap)
	_check("pushbox keeps fighters apart", gap >= 1.0)
	_check("2.5D pushbox leaves z cosmetic", is_equal_approx(float(battle.fighters[0]["z"]), 0.0) and is_equal_approx(float(battle.fighters[1]["z"]), 0.0))
	_section_done = true


func _test_round_and_match_flow() -> void:
	var env := _new_battle()
	var battle: Variant = env["battle"]
	var bus: FakeBus = env["bus"]
	_skip_intro(battle)
	battle.fighters[1]["health"] = 20.0
	_setup_attack(battle)
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("KO ends the round", battle.phase == "roundEnd")
	_check("roundEnd event", bus.count(&"roundEnd") == 1)
	var round_end: Dictionary = bus.last(&"roundEnd")
	_check("roundEnd payload winner", int(round_end.get("winner", -1)) == 0)
	_check("roundEnd payload reason ko", str(round_end.get("reason", "")) == "ko")
	_check("roundEnd payload round", int(round_end.get("round", 0)) == 1)
	_check("rounds_won incremented", int(battle.fighters[0]["rounds_won"]) == 1)
	_check("loser is KO", str(battle.fighters[1]["state"]) == "ko")
	_check("winner enters win", str(battle.fighters[0]["state"]) == "win")

	for i in 300:
		battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("next round starts after round_end_ticks", battle.round_number == 2 and battle.phase == "intro")
	_check("health restored next round", is_equal_approx(float(battle.fighters[1]["health"]), 1000.0))
	_check("roundStart emitted twice", bus.count(&"roundStart") >= 2)
	_skip_intro(battle)
	_check("round 2 fight phase", battle.phase == "fight" and battle.round_number == 2)

	battle.fighters[1]["health"] = 20.0
	_setup_attack(battle)
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	for i in 300:
		battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("second win ends match", battle.phase == "matchEnd")
	_check("match winner is player 1", battle.match_winner == 0)
	_check("matchEnd event", bus.count(&"matchEnd") == 1)
	var match_end: Dictionary = bus.last(&"matchEnd")
	_check("matchEnd payload winner", int(match_end.get("winner", -1)) == 0)
	_section_done = true


func _test_timeout() -> void:
	var env := _new_battle()
	var battle: Variant = env["battle"]
	var bus: FakeBus = env["bus"]
	_skip_intro(battle)
	battle.fighters[0]["health"] = 900.0
	battle.fighters[1]["health"] = 800.0
	battle.round_timer_ticks = 1
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("timer expiry ends round", battle.phase == "roundEnd")
	var payload: Dictionary = bus.last(&"roundEnd")
	_check("timeout reason", str(payload.get("reason", "")) == "timeout")
	_check("higher health wins timeout", battle.winner == 0)
	_section_done = true


## End-to-end check of the W4 FighterSim binding: `fighters[i]` is the sim's
## own state dict and battle applies results through the sim's methods.
func _test_fighter_sim_binding() -> void:
	var sim_script: Script = load("res://scripts/fighters/fighter_sim.gd") as Script
	if sim_script == null:
		_skip("fighter sim integration", "scripts/fighters/fighter_sim.gd not available")
		_section_done = true
		return
	var def_a := _make_def("alpha", 1000.0)
	var def_b := _make_def("beta", 1000.0)
	var sim_a: Variant = sim_script.new(def_a, 0, RngLib.new(11))
	var sim_b: Variant = sim_script.new(def_b, 1, RngLib.new(22))
	var bus := FakeBus.new()
	var battle: Variant = BattleLib.new(bus, {"seed": 99})
	battle.start_match(def_a, def_b, {"sims": [sim_a, sim_b]})
	_check("sim state dict attached", battle.fighters[0].has("sim"))
	battle.fighters[0]["health"] = 500.0
	_check("bound dict is the sim state", is_equal_approx(float(sim_a.get("health")), 500.0))
	battle.fighters[0]["health"] = 1000.0
	_skip_intro(battle)
	_check("sim fight phase reached", battle.phase == "fight")

	var move_data := _make_sim_move()
	sim_a.set("move", move_data)
	sim_a.set("move_tick", 1)
	battle.fighters[0]["state"] = "attack"
	battle.fighters[0]["x"] = -0.5
	battle.fighters[0]["y"] = 0.0
	battle.fighters[0]["z"] = 0.0
	battle.fighters[0]["facing"] = 1
	battle.fighters[1]["state"] = "idle"
	battle.fighters[1]["x"] = 0.55
	battle.fighters[1]["y"] = 0.0
	battle.fighters[1]["z"] = 0.0
	battle.fighters[1]["facing"] = -1
	battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
	_check("sim path lands hit", bus.count(&"hit") == 1)
	_check("sim path applies damage", is_equal_approx(float(sim_b.get("health")), 970.0))
	_check("sim path applies hitstun", int(sim_b.get("hitstun_ticks")) == 12)
	var sim_used_value: Variant = sim_a.get("used_hits")
	var sim_used: Dictionary = sim_used_value if sim_used_value is Dictionary else {}
	_check("sim path shares used-hit set", sim_used.has("test_n0_h0"))
	_section_done = true


func _run_scripted(seed_value: int) -> Array:
	var env := _new_battle(seed_value)
	var battle: Variant = env["battle"]
	var health_log: Array = []
	for i in 900:
		if battle.phase == "fight" and battle.hitstop_ticks == 0:
			if i % 45 == 20:
				_setup_attack(battle)
				battle.fighters[1]["health"] = maxf(float(battle.fighters[1]["health"]), 200.0)
		battle.tick(InputFrame.EMPTY, InputFrame.EMPTY)
		health_log.append([int(battle.fighters[0]["health"]), int(battle.fighters[1]["health"])])
	return health_log


func _test_determinism() -> void:
	var a := _run_scripted(1234)
	var b := _run_scripted(1234)
	var c := _run_scripted(987654)
	_check("same seed/input → identical health sequence", a == b)
	_check("combat ignores presentation rng seed", a == c)
	var changed := false
	for entry in a:
		if int(entry[1]) < 1000:
			changed = true
			break
	_check("scripted sequence lands hits", changed)
	# Two Battles built identically also start bit-identical.
	var env_a := _new_battle(42)
	var env_b := _new_battle(42)
	_check("same seed initial state matches", env_a["battle"].fighters[0]["x"] == env_b["battle"].fighters[0]["x"])
	_check("battle default bus resolves", BattleLib.new(null, {}).event_bus != null)
	_check("rng parity guard", RngLib.new("w3").next_uint() == RngLib.new("w3").next_uint())
	_section_done = true
