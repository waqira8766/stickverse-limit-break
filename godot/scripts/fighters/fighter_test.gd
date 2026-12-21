extends SceneTree
## FighterSim behavior suite — headless:
##   godot --headless --path godot -s res://scripts/fighters/fighter_test.gd
##
## Ports six behaviors from tests/unit (battle.test.ts / forms.test.ts):
##   1. directional chain resolution (forward / down / neutral fallback),
##   2. transform meter spend, upgraded special and expiry,
##   3. transform interruption/refund and KO-during-wind-up,
##   4. knockdown wake-up invulnerability,
##   5. defender-side take_hit pipeline (block chip/guard, parry, launch),
##   6. two-run determinism hash over a 360-tick scripted match.

const FighterSimScript := preload("res://scripts/fighters/fighter_sim.gd")

const REQUIRED_KEYS := [
	"x", "y", "z", "vx", "vy", "vz", "facing", "state", "state_age",
	"move_id", "move_tick", "health", "max_health", "meter", "energy",
	"combo_hits", "airborne", "grounded", "crouching", "blocking",
	"transform_ticks_left", "form_index", "hitstun_ticks", "knockdown_ticks",
	"invuln_ticks", "rounds_won",
]

const N0 := "testman_n0"
const N1 := "testman_n1"
const N2 := "testman_n2"
const N3 := "testman_n3"
const N4 := "testman_n4"
const N5 := "testman_n5"
const N6 := "testman_n6"
const N7 := "testman_n7"

var _failures: int = 0
var _count: int = 0


func _initialize() -> void:
	print("=== stickverse fighter_sim tests ===")
	_test_contract_state_keys()
	_test_chain_resolution()
	_test_transform()
	_test_transform_refund()
	_test_wakeup_invuln()
	_test_take_hit_pipeline()
	_test_determinism()
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _check_close(name: String, actual: float, expected: float, epsilon: float = 0.001) -> void:
	_check("%s (%.3f ≈ %.3f)" % [name, actual, expected], absf(actual - expected) <= epsilon)

# --------------------------------------------------------------------------- #
# Fixture: CONTRACTS.md flat move schema (what tools/export_roster_godot.mjs emits)
# --------------------------------------------------------------------------- #

func _normal(move_id: String, startup: int, active: int, recovery: int, damage: float,
		chains: Array, extra: Dictionary = {}) -> Dictionary:
	var move := {
		"id": move_id,
		"name": move_id,
		"kind": "normal",
		"startup": startup,
		"active": active,
		"recovery": recovery,
		"duration": startup + active + recovery,
		"damage": damage,
		"reach": 1.1,
		"hitLevel": "mid",
		"hitOffsetX": 0.8,
		"hitOffsetY": 1.1,
		"hitRadius": 0.42,
		"hitstun": 14,
		"blockstun": 8,
		"hitstop": 4,
		"guardDamage": 6,
		"knockback": {"x": 2.2, "y": 0.0},
		"launch": false,
		"knockdown": false,
		"chains": chains,
		"energyCost": 0,
		"cooldownTicks": 0,
		"airOk": false,
		"groundOk": true,
		"ability": null,
		"motion": "jab",
	}
	for key in extra.keys():
		move[key] = extra[key]
	return move


func _special(move_id: String, name: String, cost: float, cooldown: int, damage: float) -> Dictionary:
	return {
		"id": move_id,
		"name": name,
		"kind": "special",
		"startup": 12,
		"active": 6,
		"recovery": 14,
		"duration": 32,
		"damage": damage,
		"reach": 1.3,
		"hitLevel": "mid",
		"hitOffsetX": 1.1,
		"hitOffsetY": 1.0,
		"hitRadius": 0.5,
		"hitstun": 22,
		"blockstun": 12,
		"hitstop": 6,
		"guardDamage": 10,
		"knockback": {"x": 3.2, "y": 0.4},
		"launch": false,
		"chains": [],
		"energyCost": cost,
		"cooldownTicks": cooldown,
		"airOk": false,
		"groundOk": true,
		"ability": {"kind": "beam", "element": "energy", "damage": damage, "color": "#ffcf5c"},
		"motion": "cast",
	}


func _fighter_data() -> Dictionary:
	return {
		"id": "testman",
		"name": "Testman",
		"universe": "test",
		"archetype": "rushdown",
		"stats": {
			"maxHealth": 1000.0,
			"walkSpeed": 3.2,
			"runSpeed": 6.4,
			"jumpSpeed": 11.5,
			"airSpeed": 4.2,
			"weight": 1.0,
			"damageMultiplier": 1.0,
			"energyRegen": 0.05,
		},
		"normalSet": {
			"lightChain": [N0, N1, N2],
			"heavy": N3,
			"forwardHeavy": N4,
			"downHeavy": N5,
			"airLight": N6,
			"airHeavy": N7,
		},
		"specials": ["testman_s0", "testman_s1", "testman_s2", "testman_s3"],
		"ultimate": "testman_ult",
		"moves": [
			_normal(N0, 4, 3, 6, 30.0, [{"target": N1}]),
			_normal(N1, 5, 3, 7, 34.0, [{"target": N2}, {"target": N3}]),
			_normal(N2, 6, 3, 8, 38.0, [{"target": N3}, {"target": N4, "requiresForward": true}]),
			_normal(N3, 9, 4, 15, 60.0, [{"target": N4, "requiresForward": true}],
				{"hitstun": 20, "knockback": {"x": 1.2, "y": 0.0}}),
			_normal(N4, 10, 4, 18, 80.0, [], {"launch": true, "knockback": {"x": 4.2, "y": 9.5}}),
			_normal(N5, 8, 3, 13, 50.0, [], {"hitLevel": "low", "knockback": {"x": 5.2, "y": 1.2}}),
			_normal(N6, 5, 3, 8, 28.0, [{"target": N7}], {"airOk": true, "groundOk": false}),
			_normal(N7, 7, 4, 10, 46.0, [], {"airOk": true, "groundOk": false}),
			_special("testman_s0", "Test Beam", 20.0, 90, 70.0),
			_special("testman_s1", "Test Wave", 26.0, 120, 60.0),
			_special("testman_s2", "Test Rush", 18.0, 150, 55.0),
			_special("testman_s3", "Test Zone", 30.0, 200, 65.0),
			{
				"id": "testman_ult",
				"name": "Limit Break",
				"kind": "ultimate",
				"startup": 20,
				"active": 20,
				"recovery": 30,
				"duration": 70,
				"damage": 220.0,
				"hitLevel": "mid",
				"hitOffsetX": 1.6,
				"hitOffsetY": 1.1,
				"hitRadius": 0.9,
				"hitstun": 40,
				"blockstun": 16,
				"hitstop": 10,
				"knockback": {"x": 6.0, "y": 3.0},
				"launch": false,
				"chains": [],
				"energyCost": 100,
				"cooldownTicks": 0,
				"airOk": false,
				"groundOk": true,
				"ability": {"kind": "ultimate", "damage": 220.0},
				"motion": "cast",
			},
		],
		"forms": [{
			"name": "Test Ascension",
			"shortName": "TEST",
			"aura": "#ffd34d",
			"unlockMastery": 1,
			"cost": 50,
			"multipliers": {"damage": 1.3, "defense": 1.1, "speed": 1.1},
			"upgradedSpecial": "testman_s1",
			"meterCost": 50,
			"durationTicks": 240,
			"vfxTags": ["aura"],
		}],
	}


## Two fresh fighters placed 4 units apart, facing each other, idle (post-intro).
func _make_pair() -> Array:
	var a = FighterSimScript.new(_fighter_data(), 0, Rng.new(0x51ee))
	var b = FighterSimScript.new(_fighter_data(), 1, Rng.new(0x51ef))
	a.reset_for_round(-2.0, 1, false)
	b.reset_for_round(2.0, -1, false)
	a.state_name = "idle"
	b.state_name = "idle"
	return [a, b]

# --------------------------------------------------------------------------- #
# 1. Contract keys
# --------------------------------------------------------------------------- #

func _test_contract_state_keys() -> void:
	var pair := _make_pair()
	var fighter = pair[0]
	var missing: Array = []
	for key in REQUIRED_KEYS:
		if not fighter.state.has(key):
			missing.append(key)
	_check("state exposes all CONTRACTS keys", missing.is_empty())
	if not missing.is_empty():
		print("     missing: ", missing)
	_check("state names idle", fighter.state_name == "idle")
	_check("max_health from stats", is_equal_approx(fighter.max_health, 1000.0))
	_check("grounded reflects y", fighter.state["grounded"] == true and fighter.state["airborne"] == false)
	_check("energy mirrors meter", is_equal_approx(fighter.state["energy"], fighter.state["meter"]))

# --------------------------------------------------------------------------- #
# 2. Directional chain resolution (battle.test.ts "directional chain resolution")
# --------------------------------------------------------------------------- #

func _test_chain_resolution() -> void:
	var pair := _make_pair()
	var a = pair[0]
	var b = pair[1]
	var n3: Dictionary = a.get_move(N3)
	var n1: Dictionary = a.get_move(N1)
	var n5: Dictionary = a.get_move(N5)

	a.start_move(n3, "starter")
	a.observe_input(SimInput.EMPTY)
	_check("n3 offers no cancel without a direction", a.chain_options(n3, "heavy").is_empty())

	a.observe_input(SimInput.make(SimConst.BTN.RIGHT, 0, 1.0, 0.0))
	var forward_options: Array = a.chain_options(n3, "heavy")
	_check("n3 → n4 offered while holding forward", forward_options.size() == 1
		and str(forward_options[0]["id"]) == N4)

	a.observe_input(SimInput.make(SimConst.BTN.LEFT, 0, -1.0, 0.0))
	_check("n3 → n4 refused while holding back", a.chain_options(n3, "heavy").is_empty())

	a.observe_input(SimInput.make(SimConst.BTN.RIGHT, 0, 1.0, 0.0))
	var light_options: Array = a.chain_options(n1, "light")
	_check("light chain n1 → n2 survives forward hold", light_options.size() == 1
		and str(light_options[0]["id"]) == N2)

	_check("n5 requires down", not a.move_direction_satisfied(n5))
	a.observe_input(SimInput.make(SimConst.BTN.DOWN, 0, 0.0, 1.0))
	_check("n5 down variant armed by DOWN", a.move_direction_satisfied(n5))
	a.observe_input(SimInput.make(SimConst.BTN.DOWN, 0, 0.0, 0.0))
	_check("n5 down variant stays armed from the DOWN bit", a.facing_down_held)

	# Real input path: press HEAVY inside n3's window while holding forward.
	var window: Array = n3.get("chain_window", [])
	a.start_move(n3, "starter")
	a.move_tick = int(window[0])
	a.observe_input(SimInput.make(SimConst.BTN.RIGHT, SimConst.BTN.HEAVY, 1.0, 0.0))
	a.simulate(b)
	_check("input path routes n3 → n4 with forward held", a.move_id == N4)

	# Same press without forward must be eaten, not leak into recovery.
	a.start_move(n3, "starter")
	a.move_tick = int(window[0])
	a.observe_input(SimInput.make(0, SimConst.BTN.HEAVY, 0.0, 0.0))
	a.simulate(b)
	_check("unresolvable chain press stays on n3", a.move_id == N3)
	_check("unresolvable chain press is consumed", a.buffered_press == 0)

# --------------------------------------------------------------------------- #
# 3. Transform: spend, form multipliers, upgraded special, expiry
# --------------------------------------------------------------------------- #

func _test_transform() -> void:
	var pair := _make_pair()
	var a = pair[0]
	var b = pair[1]
	a.set_available_forms(1)
	a.meter = 100.0
	a.observe_input(SimInput.make(SimConst.BTN.TRANSFORM, SimConst.BTN.TRANSFORM, 0.0, 0.0))
	a.simulate(b)
	_check("transform enters wind-up state", a.state_name == "transform")
	_check_close("transform spends 50 meter", a.meter, 50.0)
	_check("transform wind-up is invulnerable", a.invuln_ticks >= 26)

	var guard := 0
	while a.state_name == "transform" and guard < 90:
		a.observe_input(SimInput.EMPTY)
		a.simulate(b)
		guard += 1
	_check("transform completes after 64 ticks", a.state_name != "transform" and a.transformed)
	_check("form index is 1", a.form_index == 1)
	_check("form duration applied", a.transform_ticks_left == 240)
	_check_close("form speed multiplier", a.speed_multiplier, 1.1)
	_check_close("form damage multiplier", a.damage_multiplier, 1.0 * 1.3)
	_check_close("form defense multiplier", a.defense_multiplier, 1.1)

	var base_special: Dictionary = a.get_move("testman_s1")
	var upgraded: Dictionary = a.form_special(1)
	var base_damage := float((base_special["hits"] as Array)[0]["damage"])
	var upgraded_damage := float((upgraded["hits"] as Array)[0]["damage"])
	_check("upgraded special replaces the form's special", str(upgraded["name"]) == "Test Wave")
	_check("upgraded special hits harder", upgraded_damage > base_damage)
	_check_close("upgraded damage is 1.2x", upgraded_damage, base_damage * 1.2)

	for i in 260:
		a.observe_input(SimInput.EMPTY)
		a.simulate(b)
	_check("form expires", not a.transformed and a.form_index == 0)
	_check("transform ticks reset", a.transform_ticks_left == 0)
	var saw_form_end := false
	for event in a.drain_events():
		if str(event.get("type", "")) == "formEnd":
			saw_form_end = true
	_check("formEnd event emitted", saw_form_end)

# --------------------------------------------------------------------------- #
# 4. Transform interruption refund + KO during wind-up (TS comments)
# --------------------------------------------------------------------------- #

func _test_transform_refund() -> void:
	var pair := _make_pair()
	var a = pair[0]
	var b = pair[1]
	a.set_available_forms(1)
	a.meter = 100.0
	a.observe_input(SimInput.make(SimConst.BTN.TRANSFORM, SimConst.BTN.TRANSFORM, 0.0, 0.0))
	a.simulate(b)
	_check("wind-up started for refund test", a.state_name == "transform")

	a.break_guard()
	_check("guard break interrupts wind-up", a.state_name == "hitstun")
	_check_close("interrupted transform refunds meter", a.meter, 100.0)
	_check("interrupted transform drops queued form", not a.transformed and a.pending_form_index == 0)

	a.state_name = "idle"
	a.state_ticks = 0
	a.hitstun_ticks = 0
	a.meter = 100.0
	a.observe_input(SimInput.make(SimConst.BTN.TRANSFORM, SimConst.BTN.TRANSFORM, 0.0, 0.0))
	a.simulate(b)
	_check("second wind-up started", a.state_name == "transform" and is_equal_approx(a.meter, 50.0))
	a.enter_ko()
	_check("KO during wind-up applies committed form", a.transformed and a.form_index == 1)
	_check("KO state after transform commit", a.state_name == "ko" and is_equal_approx(a.health, 0.0))

# --------------------------------------------------------------------------- #
# 5. Knockdown / wake-up invulnerability (WAKEUP_INVULN_TICKS 8)
# --------------------------------------------------------------------------- #

func _test_wakeup_invuln() -> void:
	var pair := _make_pair()
	var a = pair[0]
	var b = pair[1]
	a.state_name = "knockdown"
	a.state_ticks = 0
	a.invuln_ticks = 0
	for i in 10:
		a.observe_input(SimInput.EMPTY)
		a.simulate(b)
	_check("knockdown countdown", a.knockdown_ticks == SimConst.Fight.WAKEUP_TICKS - 10)
	for i in SimConst.Fight.WAKEUP_TICKS - 10:
		a.observe_input(SimInput.EMPTY)
		a.simulate(b)
	_check("wake-up returns to idle", a.state_name == "idle")
	_check("wake-up grants 8 invulnerability ticks", a.invuln_ticks == SimConst.Fight.WAKEUP_INVULN_TICKS)
	var saw_wakeup := false
	for event in a.drain_events():
		if str(event.get("type", "")) == "wakeup":
			saw_wakeup = true
	_check("wakeup event emitted", saw_wakeup)
	a.observe_input(SimInput.EMPTY)
	a.simulate(b)
	_check("wake-up invuln decays next tick", a.invuln_ticks == SimConst.Fight.WAKEUP_INVULN_TICKS - 1)

	# Launcher: hitstun → airborne → knockdown on landing.
	var pair2 := _make_pair()
	var c = pair2[0]
	var d = pair2[1]
	c.set_hitstun(20, [3.0, 6.0, 0.0], true)
	_check("launch enters launched state", c.state_name == "launched" and c.y > 0.0)
	var landed := false
	for i in 90:
		c.observe_input(SimInput.EMPTY)
		c.simulate(d)
		if c.state_name == "knockdown":
			landed = true
			break
	_check("launch lands into knockdown", landed and is_equal_approx(c.y, 0.0))

# --------------------------------------------------------------------------- #
# 6. Defender-side take_hit pipeline (W3 arbiter result shape)
# --------------------------------------------------------------------------- #

func _test_take_hit_pipeline() -> void:
	var pair := _make_pair()
	var a = pair[0]
	var b = pair[1]

	a.observe_input(SimInput.make(SimConst.BTN.BLOCK, SimConst.BTN.BLOCK, 0.0, 0.0))
	a.simulate(b)
	_check("block state entered from BLOCK hold", a.state_name == "block")
	a.guard = 100.0
	a.take_hit({
		"damage": 100.0, "blocked": true, "chip": 6.0, "guard_damage": 12.0,
		"blockstun": 9, "knockback": {"x": 1.2, "y": 0.0, "z": 0.0},
	})
	_check("blocked hit chips health", is_equal_approx(a.health, 994.0))
	_check("blocked hit drains guard", is_equal_approx(a.guard, 88.0))
	_check("blocked hit applies blockstun", a.blockstun_ticks == 9)
	_check_close("blocked hit pushes back", a.vx, 0.6)
	_check_close("blocked hit builds meter", a.meter, 5.2)

	var pair2 := _make_pair()
	var c = pair2[0]
	var d = pair2[1]
	c.state_name = "block"
	c.take_hit({"parried": true})
	_check("parry grants invulnerability", c.invuln_ticks == 12)
	_check("parry arms cooldown", c.parry_cooldown == SimConst.Fight.PARRY_COOLDOWN_TICKS)
	_check_close("parry builds meter", c.meter, 16.0)

	var pair3 := _make_pair()
	var e = pair3[0]
	var f = pair3[1]
	e.take_hit({"damage": 25.0, "hitstun": 20, "launch": true, "knockback": {"x": 2.0, "y": 4.0}})
	_check("take_hit launch enters launched", e.state_name == "launched")
	_check("take_hit damage applied", is_equal_approx(e.health, 975.0))
	_check("take_hit knockback applied", is_equal_approx(e.vy, 4.0))
	_check_close("take_hit builds defender meter", e.meter, 4.5)

# --------------------------------------------------------------------------- #
# 7. Determinism: two sims, same data/seed/inputs → identical state + events
# --------------------------------------------------------------------------- #

func _script_frames(count: int, seed_value: int) -> Array:
	var directions := [0, SimConst.BTN.LEFT, SimConst.BTN.RIGHT, SimConst.BTN.DOWN,
		SimConst.BTN.RIGHT | SimConst.BTN.DOWN]
	var buttons := [SimConst.BTN.LIGHT, SimConst.BTN.HEAVY, SimConst.BTN.SPECIAL1,
		SimConst.BTN.DASH, SimConst.BTN.UP, SimConst.BTN.BLOCK, SimConst.BTN.CHARGE,
		SimConst.BTN.TRANSFORM]
	var frames: Array = []
	var state_value := seed_value & 0xffffffff
	for i in count:
		state_value = (state_value * 1664525 + 1013904223) & 0xffffffff
		var direction: int = directions[state_value % directions.size()]
		var bit: int = buttons[(state_value >> 3) % buttons.size()]
		var pressed := bit if (state_value >> 7) % 4 == 0 else 0
		var dir_x := 1.0 if (direction & SimConst.BTN.RIGHT) != 0 else (-1.0 if (direction & SimConst.BTN.LEFT) != 0 else 0.0)
		var dir_y := 1.0 if (direction & SimConst.BTN.DOWN) != 0 else 0.0
		frames.append(SimInput.make(direction | pressed, pressed, dir_x, dir_y))
	return frames


func _run_script(pair: Array, frames: Array) -> Array:
	var a = pair[0]
	var b = pair[1]
	var log: Array = []
	for i in frames.size():
		a.observe_input(frames[i])
		b.observe_input(SimInput.EMPTY)
		a.simulate(b)
		b.simulate(a)
		if i % 45 == 0 and i > 0:
			# Deterministic defender damage exercises hitstun/knockdown paths.
			b.take_hit({"damage": 18.0, "hitstun": 12, "knockback": {"x": 1.5, "y": 0.0, "z": 0.0}})
		for event in a.drain_events():
			log.append("a:" + str(event.get("type", "")))
		for event in b.drain_events():
			log.append("b:" + str(event.get("type", "")))
	return log


func _test_determinism() -> void:
	var frames := _script_frames(360, 0x51ee)
	var first := _make_pair()
	var second := _make_pair()
	var log_first := _run_script(first, frames)
	var log_second := _run_script(second, frames)
	_check("deterministic state hash (p1)", first[0].state_text() == second[0].state_text())
	_check("deterministic state hash (p2)", first[1].state_text() == second[1].state_text())
	_check("deterministic snapshot", JSON.stringify(first[0].snapshot(), "", true) == JSON.stringify(second[0].snapshot(), "", true))
	_check("deterministic event stream", log_first == log_second)
	_check("scripted run produced events", not log_first.is_empty())
	_check("scripted run stayed finite", first[0].meter >= 0.0 and first[0].health > 0.0)
