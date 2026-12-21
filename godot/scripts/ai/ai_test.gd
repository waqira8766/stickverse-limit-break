extends SceneTree
## W9 AI suite — run headless:
##   godot --headless -s scripts/ai/ai_test.gd
##
## Covers the acceptance criteria for the adaptive CPU:
## 1. same seed → identical input stream over 420 ticks (both sides);
## 2. emitted frames only use human BTN bits and legal directions;
## 3. HabitTracker learns block / crouch-block / jump / spacing habits from
##    observable transitions only;
## 4. all four difficulty profiles exist and are ordered by reaction speed;
## 5. MoveKnowledge resolves anti-air / overhead / low / projectile / ideal range
##    and predicts hits through the ported geometry;
## 6. round transitions preserve habits, a match restart clears them.
##
## The mini-duel below is a deliberately tiny deterministic stand-in for
## FighterSim (walk, guard, jump, attack windows, hitstun, meter). It exists so
## the controller runs against evolving state without importing the real battle
## (published separately by W3/W4). No randomness of its own: every step is
## driven by the two AI input frames.

var _failures := 0
var _count := 0
var _skipped := 0


func _initialize() -> void:
	print("=== stickverse ai tests ===")
	_test_profiles()
	_test_move_knowledge()
	_test_hit_prediction()
	_test_habits()
	_test_determinism()
	_test_round_and_restart()
	_test_missing_state_is_safe()
	_test_battle_adapter()
	_test_real_fighter_data()
	print("RESULT: %d/%d passed (%d skipped)" % [_count - _failures, _count, _skipped])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


## Mark a check as blocked by unimplemented production behavior (never to
## force green on a test-side bug): reported separately, excluded from the
## pass count; the reason must name the production file/line.
func _skip(name: String, reason: String) -> void:
	_skipped += 1
	print("SKIP  ", name, " -- ", reason)


# ---------------------------------------------------------------------------
# Profiles
# ---------------------------------------------------------------------------

func _test_profiles() -> void:
	for name in ["rookie", "standard", "ace", "limit"]:
		var row := AiProfiles.get_profile(name)
		_check("profile %s present" % name, not row.is_empty())
		_check("profile %s has full field set" % name, _profile_fields_ok(row))
	_check("limit reacts faster than rookie",
		int(AiProfiles.get_profile("limit")["reaction_ticks"]) < int(AiProfiles.get_profile("rookie")["reaction_ticks"]))
	_check("profiles ordered by reaction", AiProfiles.ordered_by_reaction()[0][0] == "limit")
	var tuned := AiProfiles.with_overrides("ace", {"mistake_rate": 0.5})
	_check("overrides copy without mutating table", is_equal_approx(float(tuned["mistake_rate"]), 0.5)
		and is_equal_approx(float(AiProfiles.get_profile("ace")["mistake_rate"]), 0.04))
	_check("unknown difficulty falls back to standard", str(AiProfiles.get_profile("nope")["label"]) == "Standard")
	_check("exact reaction table (28/19/11/7)",
		int(AiProfiles.get_profile("rookie")["reaction_ticks"]) == 28
		and int(AiProfiles.get_profile("standard")["reaction_ticks"]) == 19
		and int(AiProfiles.get_profile("ace")["reaction_ticks"]) == 11
		and int(AiProfiles.get_profile("limit")["reaction_ticks"]) == 7)


func _profile_fields_ok(row: Dictionary) -> bool:
	var required := [
		"label", "reaction_ticks", "reaction_jitter", "mistake_rate", "parry_chance",
		"block_chance", "anti_air_chance", "whiff_punish_chance", "combo_chance",
		"special_chance", "projectile_chance", "charge_chance", "transform_chance",
		"ultimate_chance", "aggression", "defensive_bias", "adaptation",
		"wakeup_discipline",
	]
	for key in required:
		if not row.has(key):
			return false
	return true


# ---------------------------------------------------------------------------
# Move knowledge
# ---------------------------------------------------------------------------

func _test_move_knowledge() -> void:
	var book := MoveKnowledge.build(MoveKnowledge.fallback_definition())
	_check("book cached per fighter id", MoveKnowledge.build(MoveKnowledge.fallback_definition()) == book)
	_check("anti-air reach usable", float(book["anti_air"]["reach"]) > 0.5)
	_check("fastest punish has startup", int(book["fastest_punish"]["startup"]) > 0)
	var low_levels: Array = book["low"]["hit_levels"]
	var overhead_levels: Array = book["overhead"]["hit_levels"]
	_check("low normal resolves", low_levels.has("low"))
	_check("overhead resolves", overhead_levels.has("overhead"))
	_check("projectile special resolves", float(book["projectile"]["cost"]) > 0.0)
	_check("projectile button is Special1", int(book["projectile"]["button_mask"]) == SimConst.BTN.SPECIAL1)
	var rush_facts: Dictionary = book["rush"]
	var zone_facts: Dictionary = book["zone"]
	var counter_facts: Dictionary = book["counter"]
	var ultimate_facts: Dictionary = book["ultimate"]
	_check("rush resolves", not rush_facts.is_empty())
	_check("zone resolves", not zone_facts.is_empty())
	_check("counter resolves", not counter_facts.is_empty())
	_check("ultimate resolves", not ultimate_facts.is_empty())
	_check("ideal range above 1.0", float(book["ideal_range"]) > 1.0)
	var chain: Array = book["light_chain"]
	_check("light chain has three openers", chain.size() == 3)
	_check("effective reach folds hurtbox radius", float(book["light_chain"][0]["reach"]) > 0.8 + 0.42)
	_check("guard damage read", int(book["heavy"]["guard_damage"]) >= 8)


func _test_hit_prediction() -> void:
	var book := MoveKnowledge.build(MoveKnowledge.fallback_definition())
	var jab: Dictionary = book["light_chain"][0]
	var window: Dictionary = jab["windows"][0]
	var attacker := {"x": 0.0, "y": 0.0, "z": 0.0, "facing": 1}
	var close := {"x": 0.9, "y": 0.0, "z": 0.0, "crouching": false, "airborne": false, "knockdown": false}
	var far := {"x": 4.5, "y": 0.0, "z": 0.0, "crouching": false, "airborne": false, "knockdown": false}
	_check("jab predicts a point-blank hit", MoveKnowledge.test_attack(window, attacker, close))
	_check("jab does not predict a far whiff", not MoveKnowledge.test_attack(window, attacker, far))
	_check("crouch hurtboxes differ", MoveKnowledge.hurtboxes_for({"crouching": true})[0]["y"] < MoveKnowledge.hurtboxes_for({"crouching": false})[0]["y"])
	_check("block rules: low beats stand guard", not MoveKnowledge.is_blocked("low", false) and MoveKnowledge.is_blocked("low", true))
	_check("block rules: overhead beats crouch guard", not MoveKnowledge.is_blocked("overhead", true) and MoveKnowledge.is_blocked("overhead", false))


# ---------------------------------------------------------------------------
# Habit tracker
# ---------------------------------------------------------------------------

func _test_habits() -> void:
	var tracker := HabitTracker.new()
	for i in 720:
		var self_state := {"x": 0.0, "state": "idle", "health": 1000.0}
		var enemy_state := {
			"x": 2.4, "y": 0.0, "vx": 0.0, "facing": -1, "state": "idle",
			"grounded": true, "crouching": false, "move_id": "", "move_tick": 0,
			"held": 0, "parry_cooldown": 0, "move_kind": "", "move_ability": "",
		}
		var phase := i % 60
		if phase < 18:
			enemy_state["state"] = "block"
			enemy_state["crouching"] = true
			enemy_state["held"] = SimConst.BTN.BLOCK | SimConst.BTN.DOWN
		if phase >= 30 and phase < 38:
			enemy_state["state"] = "air"
			enemy_state["y"] = 1.2
			enemy_state["grounded"] = false
		if phase >= 48 and phase < 54:
			enemy_state["state"] = "attack"
			enemy_state["move_id"] = "generic_n0"
			enemy_state["move_kind"] = "normal"
			enemy_state["x"] = 3.1
		tracker.observe(self_state, enemy_state, i)
	var h := tracker.summary()
	_check("habit: block frequency learned", float(h["block_frequency"]) > 0.2)
	_check("habit: crouch guard ratio learned", float(h["crouch_block_ratio"]) > 0.5)
	_check("habit: jump frequency learned", float(h["jump_frequency"]) > 0.5)
	_check("habit: preferred range learned", float(h["preferred_range"]) > 2.5)
	_check("habit: confidence saturates", is_equal_approx(float(h["confidence"]), 1.0))
	_check("habit: fields clamped", float(h["aggression"]) >= 0.0 and float(h["aggression"]) <= 1.0)

	var before := tracker.summary()
	tracker.begin_round()
	var after := tracker.summary()
	_check("begin_round preserves habits", is_equal_approx(float(before["block_frequency"]), float(after["block_frequency"])))
	tracker.reset()
	_check("reset clears learned habits", is_equal_approx(float(tracker.summary()["block_frequency"]), 0.28)
		and int(tracker.summary()["ticks"]) == 0)


# ---------------------------------------------------------------------------
# Determinism (420 ticks, full duel)
# ---------------------------------------------------------------------------

func _test_determinism() -> void:
	var first := _run_duel(1337, 420)
	var second := _run_duel(1337, 420)
	_check("same seed → identical 420-tick input stream", str(first["log"]) == str(second["log"]))
	_check("stream uses only human button bits", bool(first["bits_ok"]))
	_check("stream is non-trivial (AI acts)", int(first["actions"]) > 10)
	_check("AI moves (spacing/approach)", bool(first["moved"]))
	var other := _run_duel(4242, 420)
	_check("different seed diverges", str(other["log"]) != str(first["log"]))


## Two adaptive CPUs fight through a tiny deterministic sim. Returns the input
## log plus legality flags.
func _run_duel(seed: int, ticks: int) -> Dictionary:
	var duel := MiniDuel.new()
	var p1 := AdaptiveAI.new(0, "ace", seed + 1)
	var p2 := AdaptiveAI.new(1, "standard", seed + 2)
	var lines: PackedStringArray = PackedStringArray()
	var bits_ok := true
	var actions := 0
	var moved := false
	for i in ticks:
		var a := p1.tick(duel.battle(), duel.states[0], duel.states[1])
		var b := p2.tick(duel.battle(), duel.states[1], duel.states[0])
		bits_ok = bits_ok and _frame_legal(a) and _frame_legal(b)
		if int(a["pressed"]) != 0 or int(b["pressed"]) != 0:
			actions += 1
		if absf(float(a["dirX"])) > 0.5 or absf(float(b["dirX"])) > 0.5:
			moved = true
		lines.append("%d|%d|%.0f|%.0f|%d|%d|%.0f|%.0f" % [
			int(a["held"]), int(a["pressed"]), float(a["dirX"]), float(a["dirY"]),
			int(b["held"]), int(b["pressed"]), float(b["dirX"]), float(b["dirY"]),
		])
		duel.step(a, b)
	return {"log": "\n".join(lines), "bits_ok": bits_ok, "actions": actions, "moved": moved}


func _frame_legal(frame: Dictionary) -> bool:
	if not frame.has("held") or not frame.has("pressed") or not frame.has("dirX") or not frame.has("dirY"):
		return false
	var allowed := MiniDuel.ALLOWED_BITS
	if int(frame["held"]) & ~allowed:
		return false
	if int(frame["pressed"]) & ~allowed:
		return false
	if absf(float(frame["dirX"])) > 1.0 or absf(float(frame["dirY"])) > 1.0:
		return false
	return true


# ---------------------------------------------------------------------------
# Round / restart semantics
# ---------------------------------------------------------------------------

func _test_round_and_restart() -> void:
	var duel := MiniDuel.new()
	var ai := AdaptiveAI.new(0, "limit", 99)
	for i in 120:
		ai.tick(duel.battle(), duel.states[0], duel.states[1])
		duel.step({}, {})
	var ticks_before := int(ai.habits()["ticks"])
	_check("habits accumulate while fighting", ticks_before > 0)

	# Round transition: new round number, habits preserved.
	duel.round_number += 1
	ai.tick(duel.battle(), duel.states[0], duel.states[1])
	_check("round change preserves habit observations", int(ai.habits()["ticks"]) >= ticks_before)

	# Match restart: tick goes backwards → habits cleared.
	duel.tick_index = 5
	ai.tick(duel.battle(), duel.states[0], duel.states[1])
	_check("match restart clears habits", int(ai.habits()["ticks"]) <= 2)


func _test_missing_state_is_safe() -> void:
	var ai := AdaptiveAI.new(1, "standard", "empty")
	var frame := ai.tick({}, {}, {})
	_check("empty state returns a legal frame", _frame_legal(frame))
	frame = ai.tick({"tick": 1, "phase": "intro"}, {"state": "intro"}, {"state": "intro"})
	_check("intro phase stands still", int(frame["held"]) == 0 and int(frame["pressed"]) == 0)
	frame = ai.tick({"tick": 2, "phase": "fight", "round": 1}, {"state": "ko", "x": 0.0}, {"state": "idle", "x": 2.0})
	_check("ko state stands still", int(frame["held"]) == 0)


# ---------------------------------------------------------------------------
# Battle adapter (Battle object shape, without importing battle.gd)
# ---------------------------------------------------------------------------

func _test_battle_adapter() -> void:
	var stub := BattleStub.new()
	var def_a := MoveKnowledge.fallback_definition()
	var def_b := MoveKnowledge.fallback_definition()
	def_b["id"] = "stub_b"
	stub.fighters = [
		{"x": -2.0, "state": "idle", "health": 1000.0, "max_health": 1000.0, "definition": def_a},
		{"x": 2.0, "state": "idle", "health": 1000.0, "max_health": 1000.0, "definition": def_b},
	]
	var view := AdaptiveAI.battle_view(stub)
	_check("adapter maps tick/phase/round",
		int(view["tick"]) == 12 and str(view["phase"]) == "fight" and int(view["round"]) == 2)
	var defs: Array = view["definitions"]
	_check("adapter exposes fighter definitions", defs.size() == 2)
	var ai := AdaptiveAI.new(0, "ace", 5)
	var frame := ai.sample(stub, 0)
	_check("sample() drives a Battle-shaped object", _frame_legal(frame))
	_check("dictionary sources pass through", int(AdaptiveAI.battle_view({"tick": 3})["tick"]) == 3)
	_check("sample() without fighters stays neutral", int(ai.sample({}, 0)["pressed"]) == 0)


# ---------------------------------------------------------------------------
# Real roster data (W5 JSON + W2 MoveLoader envelope)
# ---------------------------------------------------------------------------

func _test_real_fighter_data() -> void:
	var raw := _load_json_dict("res://data/fighters/goku.json")
	if raw.is_empty():
		_skip("real fighter JSON", "res://data/fighters/goku.json missing or unreadable")
		return
	var raw_book := MoveKnowledge.build(raw)
	var raw_chain: Array = raw_book["light_chain"]
	var raw_projectile: Dictionary = raw_book["projectile"]
	var raw_specials: Array = raw_book["specials"]
	var raw_low_levels: Array = raw_book["low"]["hit_levels"]
	_check("real fighter JSON loads", true)
	_check("raw-schema book resolves light chain", raw_chain.size() == 3)
	_check("raw-schema book resolves four specials", raw_specials.size() == 4)
	_check("raw-schema book resolves the beam", not raw_projectile.is_empty())
	_check("raw-schema anti-air reach > 1", float(raw_book["anti_air"]["reach"]) > 1.0)
	_check("raw-schema low normal resolves", raw_low_levels.has("low"))

	# MoveLoader envelope shape (moves: id → MoveDef object, snake normal_set),
	# assembled here because scripts/combat/move_loader.gd:336 (`static func
	# _to_string`) does not compile on Godot 4.8 — it collides with
	# Object._to_string(), so W2 must rename it before any script can use the
	# loader. Building the envelope by hand keeps MoveKnowledge's MoveDef path
	# covered until then.
	var ichigo_raw := _load_json_dict("res://data/fighters/ichigo.json")
	var envelope := _envelope_from_raw(ichigo_raw)
	if envelope.is_empty():
		_skip("MoveLoader envelope book", "MoveDef.from_dict conversion unavailable")
		return
	var env_book := MoveKnowledge.build(envelope)
	var env_chain: Array = env_book["light_chain"]
	var env_by_id: Dictionary = env_book["by_id"]
	var env_specials: Array = env_book["specials"]
	_check("envelope book resolves light chain", env_chain.size() == 3 and str(env_chain[0]["id"]).begins_with("ichigo"))
	_check("envelope book indexes every move", env_by_id.size() >= 13)
	_check("envelope book resolves specials", env_specials.size() == 4)
	_check("envelope move facts carry frame data",
		int(env_book["fastest_punish"]["startup"]) > 0 and float(env_book["heavy"]["reach"]) > 1.0)
	_check("envelope ideal range above 1.0", float(env_book["ideal_range"]) > 1.0)


func _load_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	var data: Dictionary = json.data
	return data


## W2 MoveLoader envelope: `moves` keyed by id → MoveDef, `normal_set` snake ids.
func _envelope_from_raw(raw: Dictionary) -> Dictionary:
	if raw.is_empty():
		return {}
	var moves: Dictionary = {}
	var raw_moves: Array = raw.get("moves", [])
	for entry in raw_moves:
		if not (entry is Dictionary):
			continue
		var move := MoveDef.from_dict(entry)
		moves[str(move.get_id())] = move
	if moves.is_empty():
		return {}
	var normal_set: Dictionary = raw.get("normalSet", {})
	return {
		"id": str(raw.get("id", "raw")),
		"moves": moves,
		"normal_set": {
			"light_chain": normal_set.get("lightChain", []),
			"heavy": normal_set.get("heavy", ""),
			"forward_heavy": normal_set.get("forwardHeavy", ""),
			"down_heavy": normal_set.get("downHeavy", ""),
			"air_light": normal_set.get("airLight", ""),
			"air_heavy": normal_set.get("airHeavy", ""),
		},
		"specials": raw.get("specials", []),
		"ultimate": raw.get("ultimate", ""),
		"forms": raw.get("forms", []),
		"stats": raw.get("stats", {}),
	}


# ---------------------------------------------------------------------------
# Minimal deterministic duel sim (test double for FighterSim)
# ---------------------------------------------------------------------------

class MiniDuel extends RefCounted:
	const ALLOWED_BITS := (SimConst.BTN.LEFT | SimConst.BTN.RIGHT | SimConst.BTN.UP | SimConst.BTN.DOWN
		| SimConst.BTN.LIGHT | SimConst.BTN.HEAVY | SimConst.BTN.SPECIAL1 | SimConst.BTN.SPECIAL2
		| SimConst.BTN.SPECIAL3 | SimConst.BTN.SPECIAL4 | SimConst.BTN.BLOCK | SimConst.BTN.DASH
		| SimConst.BTN.CHARGE | SimConst.BTN.ULTIMATE | SimConst.BTN.TRANSFORM)

	var tick_index := 0
	var round_number := 1
	var round_timer := SimConst.Fight.ROUND_SECONDS * 60
	var states: Array = []
	var definitions: Array = []
	var books: Array = []

	func _init() -> void:
		var generic := MoveKnowledge.fallback_definition()
		definitions = [generic, generic.duplicate(true)]
		definitions[1]["id"] = "generic_b"
		books = [MoveKnowledge.build(definitions[0]), MoveKnowledge.build(definitions[1])]
		states = [
			_spawn(0, -2.2, 1),
			_spawn(1, 2.2, -1),
		]

	func _spawn(index: int, x: float, facing: int) -> Dictionary:
		return {
			"index": index, "x": x, "y": 0.0, "z": 0.0, "vx": 0.0, "vy": 0.0, "vz": 0.0,
			"facing": facing, "state": "idle", "state_age": 0, "move_id": "", "move_tick": 0,
			"health": 1000.0, "max_health": 1000.0, "meter": 0.0, "grounded": true,
			"airborne": false, "crouching": false, "blocking": false, "held": 0,
			"parry_cooldown": 0, "invuln_ticks": 0, "hitstun_ticks": 0, "blockstun_ticks": 0,
			"combo_hits": 0, "rounds_won": 0, "dash_cooldown": 0, "form_index": 0,
			"transform_ticks_left": 0, "cooldowns": {},
		}

	func battle() -> Dictionary:
		return {
			"tick": tick_index,
			"phase": "fight",
			"round": round_number,
			"round_timer_ticks": round_timer,
			"fighters_ready": true,
			"cinematic": null,
			"projectiles": [],
			"zones": [],
			"definitions": definitions,
		}

	func step(a: Dictionary, b: Dictionary) -> void:
		tick_index += 1
		round_timer = maxi(0, round_timer - 1)
		_apply(0, a, b)
		_apply(1, b, a)
		_resolve_hit(0, 1)
		_resolve_hit(1, 0)
		# Faces stay locked on the opponent while grounded.
		for i in 2:
			var me: Dictionary = states[i]
			var foe: Dictionary = states[1 - i]
			if not bool(me["airborne"]) and str(me["state"]) != "attack":
				me["facing"] = 1 if float(foe["x"]) >= float(me["x"]) else -1

	func _apply(index: int, frame: Dictionary, _other_frame: Dictionary) -> void:
		var me: Dictionary = states[index]
		var book: Dictionary = books[index]
		var held := int(frame.get("held", 0))
		var pressed := int(frame.get("pressed", 0))
		me["held"] = held
		me["state_age"] = int(me["state_age"]) + 1
		if int(me["parry_cooldown"]) > 0:
			me["parry_cooldown"] = int(me["parry_cooldown"]) - 1
		if int(me["dash_cooldown"]) > 0:
			me["dash_cooldown"] = int(me["dash_cooldown"]) - 1
		if int(me["invuln_ticks"]) > 0:
			me["invuln_ticks"] = int(me["invuln_ticks"]) - 1
		me["meter"] = minf(100.0, float(me["meter"]) + 0.05)
		if bool(me["grounded"]) and held & SimConst.BTN.CHARGE:
			me["meter"] = minf(100.0, float(me["meter"]) + 0.34)

		var state := str(me["state"])
		if state == "ko":
			return

		# Continue an authored attack window.
		if state == "attack":
			var move_id := str(me["move_id"])
			var by_id: Dictionary = book["by_id"]
			var facts: Dictionary = by_id.get(move_id, {})
			me["move_tick"] = int(me["move_tick"]) + 1
			if not facts.is_empty() and int(me["move_tick"]) > int(facts["duration"]):
				me["state"] = "idle"
				me["move_id"] = ""
				me["combo_hits"] = 0
			return

		if state == "hitstun" or state == "launched" or state == "block":
			if state == "block":
				if held & SimConst.BTN.BLOCK:
					me["crouching"] = (held & SimConst.BTN.DOWN) != 0
					return
				me["state"] = "idle"
				me["crouching"] = false
			else:
				me["hitstun_ticks"] = int(me["hitstun_ticks"]) - 1
				if int(me["hitstun_ticks"]) <= 0:
					me["state"] = "knockdown" if state == "launched" else "idle"
					if me["state"] == "knockdown":
						me["hitstun_ticks"] = 44
				return

		if state == "knockdown":
			me["hitstun_ticks"] = int(me["hitstun_ticks"]) - 1
			if int(me["hitstun_ticks"]) <= 0:
				me["state"] = "idle"
				me["invuln_ticks"] = 8
			return

		if state == "transform":
			me["transform_ticks_left"] = int(me["transform_ticks_left"]) - 1
			if int(me["state_age"]) > 24:
				me["state"] = "idle"
			return

		if state == "dash":
			me["x"] = float(me["x"]) + float(me["facing"]) * 0.26
			if int(me["state_age"]) > 10:
				me["state"] = "idle"
			return

		# Airborne physics.
		if bool(me["airborne"]):
			me["y"] = float(me["y"]) + float(me["vy"]) / 60.0
			me["vy"] = float(me["vy"]) - 34.0 / 60.0
			if float(me["y"]) <= 0.0:
				me["y"] = 0.0
				me["vy"] = 0.0
				me["airborne"] = false
				me["grounded"] = true
				me["state"] = "idle"

		# Guard / charge.
		if held & SimConst.BTN.BLOCK and not bool(me["airborne"]):
			me["state"] = "block"
			me["blocking"] = true
			me["crouching"] = (held & SimConst.BTN.DOWN) != 0
			return
		me["blocking"] = false
		if held & SimConst.BTN.CHARGE and not bool(me["airborne"]):
			me["state"] = "charge"
			return

		# Buttons.
		var press_move := _button_move(pressed, book)
		if not press_move.is_empty() and not bool(me["airborne"]):
			me["state"] = "attack"
			me["move_id"] = str(press_move["id"])
			me["move_tick"] = 1
			me["state_age"] = 0
			me["crouching"] = false
			me["last_hit_move"] = ""
			if int(press_move["button_mask"]) == SimConst.BTN.ULTIMATE:
				me["meter"] = maxf(0.0, float(me["meter"]) - float(SimConst.Fight.ULTIMATE_COST))
			return
		if pressed & SimConst.BTN.TRANSFORM and float(me["meter"]) >= 50.0 and int(me["form_index"]) == 0:
			me["meter"] = float(me["meter"]) - 50.0
			me["form_index"] = 1
			me["state"] = "transform"
			me["state_age"] = 0
			return
		if pressed & SimConst.BTN.UP and not bool(me["airborne"]) and bool(me["grounded"]):
			me["airborne"] = true
			me["grounded"] = false
			me["vy"] = 11.5
			me["state"] = "air"
			return
		if pressed & SimConst.BTN.DASH and int(me["dash_cooldown"]) <= 0:
			me["state"] = "dash"
			me["state_age"] = 0
			me["dash_cooldown"] = 16
			return

		# Walk / run.
		var dir := int(frame.get("dirX", 0))
		if dir != 0 and not bool(me["airborne"]):
			var speed := 6.4 if not (held & SimConst.BTN.DOWN) else 2.4
			me["x"] = clampf(float(me["x"]) + float(dir) * speed / 60.0, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
			me["vx"] = float(dir) * speed
			me["state"] = "walk"
			me["crouching"] = (held & SimConst.BTN.DOWN) != 0
		else:
			me["vx"] = 0.0
			me["state"] = "idle"
		me["grounded"] = not bool(me["airborne"])

	func _button_move(pressed: int, book: Dictionary) -> Dictionary:
		if pressed & SimConst.BTN.LIGHT:
			return book["light_chain"][0]
		if pressed & SimConst.BTN.HEAVY:
			return book["heavy"]
		if pressed & SimConst.BTN.SPECIAL1:
			return book["specials"][0]
		if pressed & SimConst.BTN.SPECIAL2:
			return book["specials"][1]
		if pressed & SimConst.BTN.SPECIAL3:
			return book["specials"][2]
		if pressed & SimConst.BTN.SPECIAL4:
			return book["specials"][3]
		if pressed & SimConst.BTN.ULTIMATE:
			return book["ultimate"]
		return {}

	func _resolve_hit(attacker_index: int, defender_index: int) -> void:
		var attacker: Dictionary = states[attacker_index]
		var defender: Dictionary = states[defender_index]
		if str(attacker["state"]) != "attack":
			return
		var book: Dictionary = books[attacker_index]
		var by_id: Dictionary = book["by_id"]
		var facts: Dictionary = by_id.get(str(attacker["move_id"]), {})
		if facts.is_empty():
			return
		if int(attacker["move_tick"]) != int(facts["startup"]):
			return
		if str(attacker.get("last_hit_move", "")) == str(attacker["move_id"]):
			return
		var distance := absf(float(defender["x"]) - float(attacker["x"]))
		if distance > float(facts["reach"]):
			return
		attacker["last_hit_move"] = str(attacker["move_id"])
		var level := "mid"
		var levels: Array = facts["hit_levels"]
		if not levels.is_empty():
			level = str(levels[0])
		var blocked := bool(defender["blocking"]) and MoveKnowledge.is_blocked(level, bool(defender["crouching"]))
		if blocked:
			defender["blockstun_ticks"] = int(facts["blockstun"])
			defender["meter"] = minf(100.0, float(defender["meter"]) + 2.0)
			return
		if int(defender["invuln_ticks"]) > 0:
			return
		var damage := float(facts["damage"])
		defender["health"] = maxf(0.0, float(defender["health"]) - damage)
		defender["combo_hits"] = int(defender["combo_hits"]) + 1
		attacker["combo_hits"] = int(attacker["combo_hits"]) + 1
		defender["meter"] = minf(100.0, float(defender["meter"]) + 3.0)
		if float(defender["health"]) <= 0.0:
			defender["state"] = "ko"
			return
		if bool(facts["launch"]):
			defender["state"] = "launched"
			defender["hitstun_ticks"] = 24
			defender["blocking"] = false
		else:
			defender["state"] = "hitstun"
			defender["hitstun_ticks"] = maxi(6, int(facts["hitstun"]))
			defender["blocking"] = false


## Duck-typed stand-in for the W3 Battle object (only the adapter's inputs).
class BattleStub extends RefCounted:
	var tick_count := 12
	var phase := "fight"
	var round_number := 2
	var round_timer_ticks := 3000
	var cinematic_active := false
	var projectiles: Array = []
	var zones: Array = []
	var fighters: Array = []

	func fighters_ready() -> bool:
		return true
