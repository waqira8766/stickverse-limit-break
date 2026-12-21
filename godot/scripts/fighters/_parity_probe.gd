extends SceneTree
## Temporary parity probe (deleted after verification): mirrors
## /tmp/opencode/parity_trace.ts against the Godot FighterSim.

const FighterSimScript := preload("res://scripts/fighters/fighter_sim.gd")


func _initialize() -> void:
	var data := _fighter_data()
	var a = FighterSimScript.new(data, 0, Rng.new(1))
	var b = FighterSimScript.new(data, 1, Rng.new(2))
	a.reset_for_round(-2.0, 1, false)
	b.reset_for_round(2.0, -1, false)
	a.state_name = "idle"
	b.state_name = "idle"
	a.set_available_forms(1)
	var script := _frames(240, 0x51ee)
	var lines: Array = []
	for i in script.size():
		a.observe_input(script[i])
		b.observe_input(SimInput.EMPTY)
		a.simulate(b)
		b.simulate(a)
		if i % 45 == 0 and i > 0:
			b.receive_damage(18.0)
			b.set_hitstun(12, [1.5, 0.0, 0.0], false)
		lines.append(_line(i, "A", a))
		lines.append(_line(i, "B", b))
	print("\n".join(lines))
	quit(0)


func _line(tick: int, side: String, f) -> String:
	return ",".join([
		str(tick), side, f.state_name, f.move_id, str(f.move_tick),
		"%.6f" % f.x, "%.6f" % f.y, "%.6f" % f.vx, "%.6f" % f.vy,
		"%.3f" % f.health, "%.4f" % f.meter, str(f.combo_hits),
		"1" if f.transformed else "0", str(f.invuln_ticks),
	])


func _frames(count: int, seed_value: int) -> Array:
	var directions := [0, SimConst.BTN.LEFT, SimConst.BTN.RIGHT, SimConst.BTN.DOWN,
		SimConst.BTN.RIGHT | SimConst.BTN.DOWN]
	var buttons := [SimConst.BTN.LIGHT, SimConst.BTN.HEAVY, SimConst.BTN.SPECIAL1,
		SimConst.BTN.DASH, SimConst.BTN.UP, SimConst.BTN.BLOCK, SimConst.BTN.CHARGE,
		SimConst.BTN.TRANSFORM]
	var out: Array = []
	var state_value := seed_value & 0xffffffff
	for i in count:
		state_value = (state_value * 1664525 + 1013904223) & 0xffffffff
		var direction: int = directions[state_value % directions.size()]
		var bit: int = buttons[(state_value >> 3) % buttons.size()]
		var pressed := bit if (state_value >> 7) % 4 == 0 else 0
		var dir_x := 1.0 if (direction & SimConst.BTN.RIGHT) != 0 else (-1.0 if (direction & SimConst.BTN.LEFT) != 0 else 0.0)
		var dir_y := 1.0 if (direction & SimConst.BTN.DOWN) != 0 else 0.0
		out.append(SimInput.make(direction | pressed, pressed, dir_x, dir_y))
	return out


func _normal(move_id: String, startup: int, active: int, recovery: int, damage: float,
		chains: Array, extra: Dictionary = {}) -> Dictionary:
	var move := {
		"id": move_id, "name": move_id, "kind": "normal",
		"startup": startup, "active": active, "recovery": recovery,
		"duration": startup + active + recovery,
		"damage": damage, "reach": 1.1, "hitLevel": "mid",
		"hitOffsetX": 0.8, "hitOffsetY": 1.1, "hitRadius": 0.42,
		"hitstun": 14, "blockstun": 8, "hitstop": 4, "guardDamage": 6,
		"knockback": {"x": 2.2, "y": 0.0}, "launch": false, "knockdown": false,
		"chains": chains, "energyCost": 0, "cooldownTicks": 0,
		"airOk": false, "groundOk": true, "ability": null, "motion": "jab",
	}
	for key in extra.keys():
		move[key] = extra[key]
	return move


func _special(move_id: String, name: String, cost: float, cooldown: int, damage: float) -> Dictionary:
	return {
		"id": move_id, "name": name, "kind": "special",
		"startup": 12, "active": 6, "recovery": 14, "duration": 32,
		"damage": damage, "reach": 1.3, "hitLevel": "mid",
		"hitOffsetX": 1.1, "hitOffsetY": 1.0, "hitRadius": 0.5,
		"hitstun": 22, "blockstun": 12, "hitstop": 6, "guardDamage": 10,
		"knockback": {"x": 3.2, "y": 0.4}, "launch": false, "chains": [],
		"energyCost": cost, "cooldownTicks": cooldown,
		"airOk": false, "groundOk": true,
		"ability": {"kind": "beam", "element": "energy", "damage": damage, "color": "#ffcf5c"},
		"motion": "cast",
	}


func _fighter_data() -> Dictionary:
	return {
		"id": "testman", "name": "Testman", "universe": "test", "archetype": "rushdown",
		"stats": {
			"maxHealth": 1000.0, "walkSpeed": 3.2, "runSpeed": 6.4, "jumpSpeed": 11.5,
			"airSpeed": 4.2, "weight": 1.0, "damageMultiplier": 1.0, "energyRegen": 0.05,
		},
		"normalSet": {
			"lightChain": ["testman_n0", "testman_n1", "testman_n2"],
			"heavy": "testman_n3", "forwardHeavy": "testman_n4", "downHeavy": "testman_n5",
			"airLight": "testman_n6", "airHeavy": "testman_n7",
		},
		"specials": ["testman_s0", "testman_s1", "testman_s2", "testman_s3"],
		"ultimate": "testman_ult",
		"moves": [
			_normal("testman_n0", 4, 3, 6, 30.0, [{"target": "testman_n1"}]),
			_normal("testman_n1", 5, 3, 7, 34.0, [{"target": "testman_n2"}, {"target": "testman_n3"}]),
			_normal("testman_n2", 6, 3, 8, 38.0, [{"target": "testman_n3"}, {"target": "testman_n4", "requiresForward": true}]),
			_normal("testman_n3", 9, 4, 15, 60.0, [{"target": "testman_n4", "requiresForward": true}],
				{"hitstun": 20, "knockback": {"x": 1.2, "y": 0.0}}),
			_normal("testman_n4", 10, 4, 18, 80.0, [], {"launch": true, "knockback": {"x": 4.2, "y": 9.5}}),
			_normal("testman_n5", 8, 3, 13, 50.0, [], {"hitLevel": "low", "knockback": {"x": 5.2, "y": 1.2}}),
			_normal("testman_n6", 5, 3, 8, 28.0, [{"target": "testman_n7"}], {"airOk": true, "groundOk": false}),
			_normal("testman_n7", 7, 4, 10, 46.0, [], {"airOk": true, "groundOk": false}),
			_special("testman_s0", "Test Beam", 20.0, 90, 70.0),
			_special("testman_s1", "Test Wave", 26.0, 120, 60.0),
			_special("testman_s2", "Test Rush", 18.0, 150, 55.0),
			_special("testman_s3", "Test Zone", 30.0, 200, 65.0),
			{
				"id": "testman_ult", "name": "Limit Break", "kind": "ultimate",
				"startup": 20, "active": 20, "recovery": 30, "duration": 70,
				"damage": 220.0, "hitLevel": "mid", "hitOffsetX": 1.6, "hitOffsetY": 1.1,
				"hitRadius": 0.9, "hitstun": 40, "blockstun": 16, "hitstop": 10,
				"knockback": {"x": 6.0, "y": 3.0}, "launch": false, "chains": [],
				"energyCost": 100, "cooldownTicks": 0, "airOk": false, "groundOk": true,
				"ability": {"kind": "ultimate", "damage": 220.0}, "motion": "cast",
			},
		],
		"forms": [{
			"name": "Test Ascension", "shortName": "TEST", "aura": "#ffd34d",
			"unlockMastery": 1, "cost": 50,
			"multipliers": {"damage": 1.3, "defense": 1.1, "speed": 1.1},
			"upgradedSpecial": "testman_s1", "meterCost": 50, "durationTicks": 240,
			"vfxTags": ["aura"],
		}],
	}
