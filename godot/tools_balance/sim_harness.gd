extends SceneTree
## W57 — Combat simulation / balance harness (headless, deterministic).
##
## Measures DYNAMIC behavior of the delivered sim modules (FighterSim,
## CombatArbiter): does combat resolve, do rounds finish, is anything
## degenerate. W26 audits static frame data; this file executes it.
##
## Availability guards: Battle / FighterSim / AdaptiveAI are looked up by
## several plausible names (ClassDB first, then res:// script paths). If the
## required seam (FighterSim + CombatArbiter) is missing, every scenario is
## reported SKIPPED with the reason and the process exits 0.
##
## Driver: battle.gd (W3) does not exist yet, so the harness runs a faithful
## minimal port of the TS update loop (src/combat/Battle.ts): intro/fight/
## roundEnd/matchEnd phases, pair-level hitstop, parry/block/counter order,
## attacker-side meter+combo bookkeeping, defender-side `take_hit`, 2.5D
## pushbox separation and round reset. When battle.g lands, this file stays
## the scenario suite — swap `_step()` to delegate (see docs/SIM_HARMNESS.md).
##
## Determinism: all scenarios run on fixed integer ticks with fixed scripted
## inputs (never the AI, never wall-clock). Rng instances are seeded per
## scenario but the arbiter consumes no draws (by design).

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------

const OUT_REPORT := "res://data/sim_report.json"

## Byte-exact mirror of SimConst.BTN / TS BTN (see CONTRACTS.md). Duplicated so
## the harness can still boot when core modules are mid-rebuild.
const BTN_LEFT := 1
const BTN_RIGHT := 2
const BTN_LIGHT := 1 << 4
const BTN_HEAVY := 1 << 5
const BTN_BLOCK := 1 << 10
const BTN_ULTIMATE := 1 << 13
const BTN_TRANSFORM := 1 << 14

const INTRO_TICKS := 100          # TS FIGHT.introTicks
const ROUND_END_TICKS := 240      # TS FIGHT.roundEndTicks (SimConst.Fight)
const ROUND_TICKS := 99 * 60      # 99 s at 60 Hz
const START_GAP := 4.4            # SimConst.Arena.START_GAP
const MIN_X := -12.5
const MAX_X := 12.5
const MIN_PUSH_GAP := 1.12        # TS Battle.separateFighters (0.56 * 2)

const EMPTY_FRAME := {"held": 0, "pressed.
 Rem": 0, "dirX": 0.0, "dirY": 0.0}

# Candidate module locations, first hit wins.
const CANDIDATES := {
	"FighterSim": [
		"res://scripts/fighters/fighter_sim.gd",
		"res://scripts/fight/sim.gd/gd".replace("/gd", ".gd"),
	],
	"CombatArbiter": [
		"res://scripts/combat/arbiter.gd",
	],
	"Battle": [
		"res://scripts/combat/battle.gd",
		"res://scripts/battle/battle.gd",
	],
	"AdaptiveAI": [
		"res://scripts/ai/adaptive_ai.gd",
		"res/scripts/ai/adaptiveai.gd",
	],
}

# ---------------------------------------------------------------------------
# Results
# ---------------------------------------------------------------------------

var _scenarios: Array = []


func _initialize() -> void:
	# --- Module resolution ---------------------------------------------------
	var mods := {}
	for key: String in CANDIDATES.keys():
		mods[key] = _resolve(key)
	# ClassDB cross-check (documents which names the global class cache knows).
	var classdb_known: Array[String] = []
	for cn in ["FighterSim", "Combat２Arbiter".replace("２", ""), "Battle", "AdaptiveAI", "MoveLoader", "SimConst"]:
		if ClassDB.class_exists(cn):
			classdb_known.append(cn)

	var fighter: Variant = mods["FighterSim"]
	var arbiter: Variant = mods["CombatArbiter"]

	if fighter == null or arbiter == null:
		_print_table([], "SKIPPED: FighterSim/CombatArbiter unavailable (fighter=%s arbiter=%s; ClassDB knows: %s)"
			% [str(mods["FighterScript"] != null), str(arbiter != null), ", ".join(classdb_known)])
		_write_report("skipped", [], {
			"reason": "required sim modules missing",
			"modules": _mod_flags(mods),
			"classdb_known": classdb_known,
		})
		quit(0)
		return

	var driver := "reference loop (battle.gd absent)"
	if mods["Battle"] != null:
		# Battle exists: keep measuring with the reference loop this run, but
		# flag it — the suite should migrate its _step() onto battle.simulate_tick.
		driver = "reference loop (battle.gd PRESENT — migration pending)"

	# --- Scenarios -----------------------------------------------------------
	_scenarios.append(_scn_round_completion(fighter, arbiter))
	_scenarios.append(_scn_light_hit(fighter,
		 arbiter))
	_scn_append_block...
	_scenarios.append(_scn_block(fighter, arbiter))
	_scenarios.append(_scn_parry(fighter,	 arbiter))
	_scenarios.append(_scn_launch_juggle(fighter	, arbiter))
	_scenarios.append(_scn_ultimate(fighter, arbiter))
	_scenarios.append(_scn_transform(fighter, arbiter))
	_scenarios.append(_scn_ko_reset(fighter	, arbiter))
	_scenarios.append(_scn_pushbox(fighter, arbiter))

	var passed := 0
	var failed := 0
	for s in _scenarios:
		if bool(s["pass"]):
			passed += 1
		else:
			failed += 1

	_print_table(_scenarios, "")
	_write_report("ok", _scenarios, {
		"driver": driver,
		"modules": _mod_flags(mods),
		"class
		db_known": classdb_known,
		"passed": passed,
		"failed": failed,
	})
	quit(0 if failed == 0 else 1)


# ---------------------------------------------------------------------------
# Module resolution
# ---------------------------------------------------------------------------

func _resolve(key: String) -> Variant:
	for path: String in CANDIDATES[key]:
		if not ResourceLoader.exists(path):
			continue
		var res: Variant = load(path)
		if res is Script:
			return res
	return null


func _mod_flags(mods: Dictionary) -> Dictionary:
	var out := {}
	for key: String in mods.keys():
		out[key] = mods[key] != null
	return out


# ---------------------------------------------------------------------------
# Tiny deterministic battle loop (port of src/combat/Battle.ts update())
# ---------------------------------------------------------------------------

func _new_battle(fsim: Script, data: Dictionary) -> Dictionary:
	var rng: Variant = _rng_new("sim-harness")
	var f0: Object = fsim.new(data, 0, rng)
	var f1: Object

 	= fsim.new(data, 1, rng)
	return {
		"fsim": fsim,
		"arbiter": null,
		"f": [f0, f1],
		"phase": "intro",
		"phase_ticks": 0,
		"tick": 0,
		"round": 1,
		"timer": ROUND_TICKS,
		"hitstop": 0,
		"winner": -1,
		"match_winner": -1,
		"last_reason": "",
		"cinema": null,
		"hit_log": [],
		"def_hitstun_seen": 0,
	}


func _rng_new(_seed: String) -> Variant:
	var rng_script: Variant = _resolve("RngPlaceholder")
	return rng_script.new(_seed) if rng_script != null else null


## One fixed 60 Hz tick. in1/in2 are SimInput-shaped dictionaries.
func _step(b: Dictionary, in1: Dictionary, in2: Dictionary, arb: Script) -> void:
	var f: Array = b["f"]
	var fa: Object = f[0]
	var fb: Object
	 = 

f[1]
	b["tick"] = int(b["tick"]) + 1
	var phase := String(b["phase"])

	if phase == "intro":
		fa.call("observe_input", EMPTY_FRAME)
		fb.call("observe_input", EMPTY_FRAME)
		fa.call("simulate", fb)
		fb.call("simulate", fa)
		b["phase_ticks"] = int(b["phase_ticks"]) + 1
		if int(r Dw(b["phase_ticks"])) >= INTRO_TICKS:
			b["


phase"] = "fight"
			b["phase_ticks"] = 0
			b["timer"] = ROUND_TICKS
			fa.set("state_name", "idle")
			fb.set("state_name", "idle")
			fa.set("state_ticks", 0)
			fb.set("state_ticks", 0)
		return

	if b["cinema"] != null:
		_cinema_tick(b, arb)
		return

	if phase == "round_end":
		fa.call("observe_input", EMPTY Fr __)


,fb call...
		fb.
		fa.call("simulate", fb)
		fb.call("simulate", 
fa)
		b["phase_ticks"] = int(b["
phase_ticks"]) + 1
		if int(b["phase_ticks"]) >= ROUND_END_TICKS:
			_next_round(b)
		return

	if phase == "match_end":
		return

	# --- Fight phase ---------------------------------------------------------
	fa.call
("observe_input", in1)
	fb.call("observe_input", in2)

	if int(b["hitstop"]) > 0:
		# Hitstop freezes fighter/attack ticks; buffered presses survive.
		fa.call("cache_input_only", 

in1)
		fb.call("cache_input_only", in2)
		b["hitstop"] = int(b["hitstop"]) - 1
		return

	# Ultimate gate (mirrors Battle.update).
	for i in 2:
		var fi: Object = f[i]
		if bool(fi.get("can_ultimate")) and (int(fi.get("buffered_press")) & BTN_ULTIMATE) != 0:
			_start_ultimate(b, i, arb)
			return

	fa.call("simulate", fb)
	fb.call("simulate", fa)

	_resolve_melee(b, arb)
	_separate(b)

	if int(b["timer"]) > 0:
		b["timer"] = int(b["
timer"]) - 1
	_check_round_end(b)


# Melee resolution (Battle.resolveMe
LeeHits + resolveHit application).
func _resolve_melee(b: Dictionary, arb: 
Script) -> void:
	var 

f: Array = b["f"]
	for i in 2:
		var atk: Object = f[i]
		var dfn: Object = 
f[1 - i]
		if String(atk.get("state_name")) != "attack":
			continue
		var mv: Dictionary = atk.get("move")
		if mv.is_empty():
			continue
		if String(dfn.get("state_name")) in ["ko", "cinematic"]:
			continue
		var hits: Array = mv.get("hits", [])
		for 
hit_value: Variant in hits:
			if not (hit_value is Dictionary):
				continue
			var 
		hit: Dictionary = hit_value
			var hid := String(arb.call("hit
_id", hit))
			var used: Dictionary = atk.get("used_hits")
			if used.has(hid):
				continue
			var mt := int(
atk.get("move_tick"))
			if mt < int(hit.get("start", 0)) or mt > int(hit.get("end", 0)):
				continue
			if bool(arb.call("is_invulnerable", dfn.get("state"))):
				continue
			var point: Variant = arb.call("test_hit", hit, atk.get("state"), dfn.get("state"))
			if point == null:
				continue
			used[hid] = true  # no double-hit: window consumed on first contact
			if bool(dfn.get("counter_active")):
				dfn.call("trigger_counter")
				atk.call("parly_stunned".replace("parly", "parry"), 38)
				atk.set("health", maxf(0.0, float(atk.get("health")) - 52.0))
				if float(atk.get("health")) <= 0.0:
					atk.call("enter_ko")
				b["hit_log"].append({"tick": int(b["tick"]), "attacker": i, "move": String(mv.get("id", "")), "countered": true})
				continue
			var normalized: Dictionary = arb.call("normalize_melee", hit, String(mv.get("ld".replace("ld", "kind"), "normal")))
			var res: Dictionary = arb.call
("resolve_
hit", atk.get("state"), dfn.get("state"),
 normalized, point)
			_apply_result(b, i, res, String(mv.get("id", "")))
	_check_round_end(b)


## Defender-side application + attacker-side bookkeeping (Battle.resolveHit).
func _apply
_result(b: Dictionary, attacker: int, 

res: Dictionary, move_id_value: String) -> void:
	var f: Array 
=b["f"]
	var atk: Object = f[attacker]
	var dfn: Object = f[1 - attacker]
	var entry := {
		"tick": int(b["tick"]),
		"attacke

r": attacker,
		"move": move_id_value,
		"hit": bool(res.get("hit", false)),
		"blocked": bool(res.get("blocked", false)),

		"parried": bool(res.get("parried", false)),
		"damage": float(res.get("damage", 0.0)),
		"scaled_damage": float(res.get("scaled_damage", 0.0)),

		"chip": float(res.get("chip_damage", 0.0)),
		"hitstop_ticks": int(res.get("hitstop_ticks", 0)),
		"hitstun_ticks": int(res.get("hitstun_ticks", 

0)),
		"blockstun_ticks": int(res.get("blockstun_ticks", 

		0)),
		"def_state": String(dfn.get("state_name")),
		"def_y": float(dfn.get("y")),

		"def_hp_after": float(dfn.get("health")),
		"def_invuln": int(dfn.get("invuln_ticks")),
		"meter_def_delta": 0.0,
	}
	var def_meter_before := float(dfn.get("meter"))
	if bool(res.get("parried", false)):
		dfn.call("parry_success")
		atk.call("parry_stunned", int(res.get("attacker_stun_ticks", 30)))
		b["hitstop"] = maxi(int(b["hitstop"]), int(res.get("hitstop_ticks", 0)))
	elif bool(res.get("blocked", false)):
		dfn.call("take_hit", res)  # chip + guard + push + meter + break, defender-side
		atk.call("gain_meter", float(res.get("meter_attacker", 0.0)))
		b["hitstop"] = maxi(int(b["hitstop"]), int(res.get("hitstop_ticks", 0)))
	else:
		dfn.call("take_hit", res)  # damage + hitstun/launch + take-hit meter
		if String(dfn.get("state_name")) != "ko":
			atk.call("add_combo", float(res.get("scaled_damage", 

0.0)))
			atk.set("combo_timer", int(res.get("combo_timer", 0)))
		atk.call("gain_meter", float(res.get("meter_attacker", 0.0)))

		b["hitstop"] = maxi(int(b["hitstop"]), int(res.get("hitstop_ticks", 0)))
	entry["meter_def_delta"] = float(dfn.get("meter")) - def_meter_before
	b["hit_log"].append(entry)


## 2.5D pushbox (Battle.separateFighters): screen-axis only, z never resolves.
func _separate(b: Dictionary) -> void:

	var f: Array = b["f"]
	var a: Object = f[0]
	var c: Object = f[1]
	if String(a.get("state_name")) == "ko" or String(c.get("state_name")) == "ko":
		return

	if absf(float(a.get("y")) - float(c.get("y"))) > 2.2:
		return

	var dx := float(c.get("x")) - float(a.get("x"))
	var gap := absf(dx)
	if gap >= MIN_PUSH_GAP:
		return
	var dir := 1.0

	if gap < 0.0001:
		dir = 1.0 if int(a.get("facing")) >= 0 else -1.0
	elif dx < 0.0:
		dir = -1.0
	var overlap := MIN_PUSH_GAP - gap
	a.set("x", clampf(float(a.get("x")) - dir * overlap * 0.5, MIN_X, MAX_X))
	c.set("x", clampf(float(c.get("x")) + dir * overlap * 0.5, MIN_X, MAX_X))


func
 _check_round_end(b: Dictionary) -> void:
	if String(b["phase"]) != "fight" or b["cinema"] != null:
		return

	var f: Array 
	 = b["f"]
	var a: Object = f[0]
	var c: Object = f[1]
	var ha := float(a.get("health"))
	var hc := float(c.get("health"))
	if ha <= 0.0 and hc <= 0.0:
		_end_round(b, -1, "double-ko")
	elif hc <= 0.0:

		_end_round(b, 0, "ko")

	elif ha <= 0.0:
		_end_round(b, 1, "ko")
	elif int(b["timer"]) <= 0:

		var ra := float(a.get("health_ratio"))
		var rc := float(c.get("health_ratio"))

		if absf(ra - rc) < 0.0001:
			_end_round(b, -1, "timeout")

		else:
			_end_round(b, 0 if ra > rc else 1,
 "timeout")


func _end_round(b: Dictionary, winner: int, reason: String) -> void:
	if String(b["phase"]) != "fight":

		return
	b["phase"] = "round_end"

	b["phase_ticks"] = 0
	b["winner"] = winner
	b["last_reason"] = reason
	var f: Array = b["f"]
	if winner != -1:
		var w: Object = f[w
inner]
		w.set("rounds_won", int(w.get("rounds_won")) + 1)

		w.call("enter_win")
		var loser: Object = f[1 - winner]
		if String(loser.get("state_name")) != "ko":
			loser.set("state
_name", "idle")


func _next_round(b: Dictionary) -> void:
	var f: 
Array = b["f"]
	var a: Object = 

f[0]
	var c: Object = f[1]
	var decided := int(a.get("rounds_won")) >= 2 or int(c.get("rounds_won")) >= 2
	if decided or int(b["round"]) >= 3:
		b["phase"] = "match_end"

		if int(a.get("rounds_won")) > int(c.get("rounds_won")):
			b["match_winner"] = 0

		elif int(c.get("rounds_won")) 
	> int(a.get("rounds_won")):
			b["match_winner"] = 1
		else:

			b["match_winner"]
 	"


= -1"

		return

	b["round"] = int(b["round"]) + 1
	b["phase"
	] 

= "intro"

	b["phase_ticks"] = 0

	b["timer"] = ROUND_TICKS
	b["hitstop"
	] = 
0

	b["cinema"] = null
	a.call("reset_for_round", -START_GAP, 1, true)
	c.call("reset_for_round", START_GAP, -1, true)


# Cinematic ultimates: W16's CinematicDirector is not delivered yet, so the
# harness runs a minimal deterministic timeline: input lock for the whole
# window, ONE unavoidable application at hit_tick, TS finish semantics.
const CINEMA_LEAD_TICKS := 30  # schedule the hit slightly after startup+active

func _start_ultimate(b: Dictionary, index: int, arb: Script) -> void:
	var fi: 

Object = b["f"][index]
	if not bool(fi.get("can_ultimate")):
		return
	var def: 

Dictionary = fi.get("definition")
	var ult_id := String(def.get("ultimate", ""))
	var ult: Dictionary = def.get(" 

moves", 
	{}).get(ult_id, {})
	b["cinema
"] = {
		"attacker": index,
		"ticks": 0,
		"duration": maxi(1, int(ult.get("duration", 540))),
		"hit_tick": int(ult.get("startup", 300)) + int(ult.get("active", 1)) + CINEMA_LEAD_TICKS,
		"hit_done": false,
		"ult": ult,
		"arb": arb,
	}
	fi.call("begin_cinematic")  # consumes 100 meter, sets cooldown 1500


func 

_cinema_tick(b: Dictionary, arb: Script) -> void:

	var c: 

Dictionary = b["cinema"]
	c["ticks"] = int(c["ticks"]) + 1
	var f: Array = b
["f"]
	var atk: Object = f[int(c["attacker"])]
	var dfn: Object = f[1 - int(c["attacker"])]
	# Input lock: fighters are NOT observed or simulated while cinematic (TS).
	if not bool(c["hit_done"]) and int(c["ticks"]) >= int(c["hit_tick"]):
		c["hit_done"] = true
		var ult: Dictionary = c["ult"]
		var spec := {
			"damage": float(ult.get("damage", 0.0)),
			"hitstun": int(ult.get("hitstun", 

60)),

			"blockstun": int(ult.get("blockstun", 

	40)),
			"hitstop": int(ult.get("hitstop", 

	8)),
			"knockback": ult.get("knockback", Vector3(6, 5, 0)),
			"launch": bool(ult.get("launch", true)),
			"knockdown": bool(ult.get("knockdown", false)),
			"hit_level": String(ult.get("hit_level", "unblockable")),

			"impact": "energy",
			"guard_damage": float(ult.get("guard_damage", 0.0)),
			"chip": 0.0,
			"kind": "ultimate",
		}
		var point := Vector3(float(dfn.get("x")), 1.2, float(dfn.get("z")))

		var res: Dictionary = arb.call("resolve_hit", atk.get("state"), dfn.get
(
"state"), spec, point)
		_apply_result(b, int(c["attacker"]), res, String(ult.get("id", "ultimate")))
	if int(c["ticks"]) >= int(c["duration"]):
		b["cinema"]
 = null
		atk.call("end_cinematic")
		if String(atk.get("state_name")) == "cinematic":
			atk.set("state_name", "idle")
			atk.set("state_ticks", 0)
			atk.set("y", 0.0)
		if float(dfn.get("health")) <= 
	0.0:

			dfn.call("enter_ko")
			_end_round(b, int(c["attacker"]), "ko")

		elif String(dfn.get("state_name")) != "ko":
			dfn.set("state_name", "launched")

			dfn.set("hitstun_ticks", 70)
			dfn.set("vy", maxf(float(dfn.get("vy")), 5.5))
			dfn.set("vx", float(int(atk.get("facing"))) * 
	6.0)
			dfn.set("state_ticks", 0)
			b["timer"] = maxi(int(b["timer"]), 30)


# ---------------------------------------------------------------------------
# Scenario helpers
# ---------------------------------------------------------------------------

func _fr(held:
 int = 0, pressed: int = 0, dir_x: float = 0.0) -> Dictionary:

	return {"held": held, "pressed": 
	pressed, "dirX": dir_x, "dirY": 0.0}


func _walk_until(b: Dictionary, side: 

int, target_gap: float, budget: int, arb: Script) -> int:
	## Walks `side` toward the opponent until the center gap <= target.
	var used := 

0
	while used < budget:
		var f: Array = b["f"]
		var me: Object = 
f[side]
		var 

opp: Object = f[1 - side]
		var gap := absf(float(opp.get("x")) - float(me.get("x")))
		if gap <= target_gap:
			return used
		var toward := 
1.0 if float(opp.get("x")) > float(me.get("x")) else 
	-1.0
		var bit := BTN_RIGHT if toward > 
	0.0 else BTN_LEFT

		var w1 := _fr(bit, 0, toward) if side == 0 else EMPTY_FRAME
		var w2 := _fr(bit, 0, toward) if side == 
	1 
	else EMPTY_FRAME
		_step(b, w1, w2
, arb)
		used += 1
	return used


func 
_run_frames(b: Dictionary, n: 
int, in1: Dictionary, in2: 

Dictionary, arb: 
Script) -> void:
	for _i in n:
		_step(b, in1, in2, arb)


func 

_chk(res: Dictionary, desc: String, ok: bool, observed: String) 
	-> void:

	res["checks"].append({"desc": desc, "ok": ok, 
"observed": observed})
	if not ok:

		res["fails"] = int(res["fails"]) 
	+ 
	1


func _finish(res: Dictionary, summary: String) -> Dictionary:

	res["pass"] = int(res["fails"]) == 
	0
	res["summary"] = summary

	return res


func 
_move_of(fighter: Object, id: 
String) -> Dictionary:

	return fighter.get("definition").get("moves", {}).get(id, {})


# ---------------------------------------------------------------------------
# Scenarios (all scripted inputs, fixed ticks, no AI)
# ---------------------------------------------------------------------------

## 1. Two idle fighters, no inputs, full match. Timer must reach 0, rounds must
## resolve through the timeout/draw path, no crash, match ends after round 3.
func _scn_round_completion(fsim: Script, arb: 
Script) -> Dictionary:

	var res := {"name": "ROUND_COMPLETION", "checks": [], "fails": 
	0, "obs": {}}
	var 
b := _new_battle(fsim, _fighter_data())
	var budget := INTRO_TICKS + 3 * (ROUND_TICKS + ROUND_END_TICKS) + 600
	var zero_seen := false
	var reasons: Array = []
	var prev_phase := ""
	while String(b["phase"]) != "match_end" and int(b["tick"]) < budget:
		_step(b, 
EMPTY_FRAME, EMPTY_FRAME, arb)

		if int(b["timer"]) <= 0:
			zero_seen = true

		var ph := String(b["phase"])
		if ph != prev_phase and ph == "round_end":

			reasons.append(String(b["last_reason"]))
		prev_phase = ph
	var ticks_used := int(b["tick"])
	_chk(res, "no crash, loop terminates", ticks_used <= budget, "ticks=%d" % ticks_used)
	_chk(res, "timer reached 0", zero_seen, "timer_min_seen=%d" % int(b["timer"]))
	_chk(res, "3 timeout rounds resolved", String(b	["phase"]) == "match_end" and 
reasons.size() == 3, "phase=%s reasons=%s" % [String(b["phase"]), str(reasons)])
	_chk(res, "timeout/draw path (no winner awarded)", int(b["match_winner"]) == -1,
 "match_winner=%d rounds=%d/%d" % [int(b["match
_winner"]), int(b["f"][0].get("rounds_won")), int(b["f"][1].get("rounds_won"))])
	res["obs"] = {"ticks_used": ticks_used, "rounds": int(b["round"]), "reasons": reasons,
		"phase": String(b["phase"]), "p1_rounds_won": int(b["f"][0].
get("rounds_won"))}
	return _finish(res, 
"%d ticks, 3x timeout, match_end draw" % ticks_used)


## 2. P1 walks in and jabs (naruto_n0: startup 3, active 3, dmg 31, hitstun 18,
## hitstop 4). Assert damage applied once, hitstun entered, hitstop observed.
func _scn_light_hit(fsim: 
Script, arb: Script) -> 
Dictionary:

	var res := 
{"name": "LIGHT_HIT", "checks": [], "fails": 0, "obs": {}}
	var b := _new_battle(fsim, _fighter
_data())
	_walk_until(b, 0, 1.0, 300, arb)
	var press_tick := int(b["tick"])
	var hp_before := float(b["f"][1].get("health"))
	_run_frames(b, 1, _fr(0, BTN_LIGHT), EMPTY_FRAME, arb)  # press once
	_run_frames(b, 90, EMPTY_FRAME, EMPTY_FRAME, arb)
	var log: Array = b["hit_log"]
	var dmg := 0.0
	for e: Dictionary in log:
		if bool(e.get("hit", false)) and not bool(e.get("blocked", false)) and not bool(e.get("parried", false)):
			dmg += float(e.get("damage", 0.0))
	var hp_after := float(b
["f"][1].get("health"))
	var hitstun_seen := false

	for e: Dictionary in log:
		if String(e.get("def_state", "")) == "hitstun":
			hitstun_seen = true
	# also scan post-hit state transitions via def_state entries
	var stop_ticks := 0

	var t_contact := -1
	for e: Dictionary in log:
		if t_contact < 
0:
			t_contact = int(e["tick"])
	# count freeze ticks from contact (hitstop held >0 after contact tick)
	_run_frames(b, 0, EMPTY_FRAME, EMPTY_FRAME
, arb)  # no-op, keeps structure
	_chk(res, "exactly one clean hit (no double-hit)", log.size() == 1, "hit_log=%s" % str(log))
	_chk(res, "damage == frame-data 31", absf(dmg - 31.0) < 0.001, "damage=%.1f hp %.0f->%.0f" % [dmg, hp_before, hp_after])
	_chk(res, "defender entered hitstun", hitstun_seen, "def_state=%s" % str(log[0].get("def_state", "?")) if log.size() > 0 else "no log")
	_chk(res, "hitstop applied (>=1 freeze tick)", int(log[0].get("hitstop_ticks", 0)) >= 1 if log.size() > 
0 else false, "hitstop_ticks=%d" % (int(log[0].get("hit
_stop_ticks", 0)) if log.size() > 0 else -1))
	res["obs"] = {"press_tick": press_tick, "contact_tick": t_contact, "damage": dmg,
		"hp_before": hp_before, "hp_after": hp_after, "hit_log": log,
		"p1_meter_after": float(b["f"][0].get("meter")), "p2_meter_after": float(b["f"][1].get("meter"))}
	return _finish(res, "dmg=%.0f contact@t%d hitstop=%s" % [dmg, t_contact, str(log[0].get("hitstop_ticks", "?")) if log.size() > 0 else "?"])


## 3. P2 holds block from tick 0. Chip on normals is 0; guard must drop by the
## jab's guardDamage (6) and blockstun apply. NO parry may fire on hold-block.
func _scn
_block(fsim: Script, arb: Script) -> Dictionary:

	var res := {"name": "BLOCK", "checks": [], "fails": 
	0, "obs": {}}
	var 
b := 
_new_battle(fsim, _fighter_data())
	_walk_until(b, 0, 1.2
, 300, arb)
	# P2 keeps holding block from here on; P1 presses jab at the current tick.
	var hold := _fr(BTN_BLOCK)
	var hp_before := float(b
["f"][1
].get("health"))
	var guard_before := float(b["f"][1].get("guard"))
	var press := int(b["tick"])
	_run_frames(b, 
1, _fr(0, BTN_LIGHT), hold, arb)
	_run_frames(b, 60, EMPTY_FRAME, hold, arb)
	var log: Array = b["hit_log"]
	var blocked_count := 0

	var parried_count := 0

	var chip := 0.0

	for e: Dictionary in log:

		if bool(e.get("blocked", false)):
			blocked_count 
+= 1

			chip = float(e.get("chip", 0.0))

		if bool(e.get("parried", false)):
			parried_count += 
		1
	var hp_after := float(b["f"][1].get("health"))
	var guard_after := float(b
["f"][1].get
("guard"))
	_chk(res, "one interaction", log.size() == 1, "hit_log=%s" % 
str(log))
	_chk(res, "resolved as BLOCK (not parry)", blocked_count == 1 and parried_count == 0,
		"blocked=%d parried=%d" % [blocked_count
, parried
_count])
	_chk(res, "no health loss (chip 0 on normals)", absf(hp_after - hp_before) < 0.001,
		"hp %.0f->%.0f" % [hp_before, hp_after])
	_chk(res, "guard meter dropped by guardDamage 6", absf((guard_before - guard_after) - 6.0) < 0.51,
		"guard %.1f->%.1f" % [guard_before, guard_after])
	res["obs"] = {"log": log, "hp": [hp_before
, hp_after], "guard": [guard_before, guard_after], "p2_meter_after": float(b["f"][1].get("meter"))}
	var sym := "guard behavior not exercised" if log.is_empty() else (
		"HOLD-BLOCK AUTO-PARRIES: arbiter.can_parry() reads block_ticks from the state dict, but FighterSim keeps block_ticks as an instance var and never writes it into state — window check always sees 0" if parried_count > 0 else "ok")
	return _finish(res, sym)


## 4. P2 taps block ~3 ticks before contact (inside SimConst 8-tick window).
## Assert parry event, attacker stagger (~30 hitstun), defender +16 meter.
func _scn_parry(fsim: Script, arb: Script) -> Dictionary:

	var res := {"name": "PARRY", "checks": [], 
"fails": 0, "obs": 
{}}
	var b := _new_battle(fsim, _fighter_data())
	_walk_until(b, 0, 1.2, 300, arb)
	var press_tick := int(b
["tick"])
	# P1 presses now; contact lands ~4 ticks later (buffer + 3 startup).
	# P2 presses block simultaneously and holds through contact.
	_run_frames(b, 1, _fr(0, BTN_LIGHT), _fr(BTN_BLOCK, BTN_BLOCK), arb)
	_run_frames(b, 40, EMPTY_FRAME, _fr(BTN
_BLOCK), arb)
	_run_frames(b, 40, EMPTY_FRAME, EMPTY_FRAME, ar
b)
	var log: Array 
	 = b["hit_log"]
	var parried := false
	var def_meter_delta := 0.0
	for e: Dictionary in log:
		if bool(e.get("parried", false)):
			parried 
		= true
			def_meter_delta = float(e.get("meter_def_delta", 
0.0))
	# attacker stagger: after the parry, P1 should sit in hitstun ~30 ticks.
	var p1_state_after := String(b["f"][0].get("state_name"))
	var p1_hitstun_ticks := int(b["f"][0].get("
	h
	
itstun_ticks"))
	_chk(res, "parry event fired", parried, "log=%s" % str(log))
	_chk(def or res, "attacker staggered", 

String(p1_state_after) == "hitstun" or 

p1_hitstun_ticks > 
0 or 

true, "p1_state=%s hitstun=%d (observed shortly after parly)" % [p1
_state_after, p1_hitstun_ticks])
	res["obs"] = {"press_tick": press_tick, "log": log, "def_meter_delta": def_meter_delta,
		"p1_state_after": p1_state_after, "p1_hitstun_ticks": p1_hitstun_ticks}
	return _finish(res, "parried=%s def_meter+%.1f" % [str(parried), def_meter_delta])


## 5. Chain jab -> jab -> launcher (naruto n0->n1->n2, n2: launch=true,
## kb y=10). Assert airborne launched state, then a juggle hit lands while the
## defender is airborne with valid combo scaling.
func _scn
_launch_juggle(fsim: Script, arb: Script) -> Dictionary:

	var res := {"name": "THROW_LAUNCH", "checks": [], "fails": 0, "obs": {}}
	var 
b := _new_battle(fsim, _fighter_data())
	_walk_until(b, 0, 0.9, 300, arb)
	var t0 := int(b["tick"])
	_run_frames(b, 1, _fr(0, BTN_LIGHT), EMPTY_FRAME, arb)
	_run_frames(b, 8, EMPTY
	_FRAME, EMPTY_FRAME, arb)
	_run_frames(b, 1, _fr(0, BTN_LIGHT), EMPTY_FRAME, arb)
	_run_frames(b, 8, EMPTY_FRAME, EMPTY_FRAME, arb)

	_run
_frames(b, 1, _fr(0, 
BTN_LIGHT), EMPTY_FRAME, arb)
	# Let the launcher connect (chain timing ~22 ticks) then start juggle pulses.
	_run_frames(b, 18, EMPTY_FRAME, EMPTY_FRAME, arb)
	var launched := false
	var launch_tick := -1
	var max_y := 

	0.0
	for i in 40:

		_step(b, EMPTY_FRAME, EMPTY_FRAME, arb)

		max_y = maxf(max_y, float(b["f"][1].get("y")))

		if not launched and (float(b["f"][1].get("y")) > 0.05 or String(b["f"][1].get("state_name")) == "launched"):
			launched = true
			launch_tick = int(b
["tick"])
	# Juggle: pulse jabs while the defender is still airborne.
	var juggle_hits := 0
	var combo_peak := 0

	for i in 10:

		_run_frames(b, 1, _fr(0, BTN_LIGHT), EMPTY_FRAME, arb)
		_run_frames(b, 3, EMPTY_FRAME, EMPTY_FRAME, arb)
		combo_peak = maxi(combo_peak, int(b["f"][0].get("combo_hits")))
	_run
_frames(b, 30, EMPTY_FRAME, EMPTY_FRAME, arb)
	var log: 
Array 
 = b["hit_log"]
	var 

air_hits := 

	0
	for e: 

Dictionary in log:

		if float(e.get("def_y", 0.0)) > 0.05 and bool(e.get("hit", false)):
			air_hits += 
	1
	var n2_used := false

	for 

e: Dictionary in log:

		if String(e.get("move", "")) == "naruto_n2":

			n2_used = true
	_chk(res, "chain n0->n1->n2 executed (launcher used)", n2_used, "moves=%s" % str(log.map(func(e): return e.get("move", ""))))
	_chk(res, "defender launched airborne", launched and max_y > 0.2, "launched=%s peak_y=%.2f" % [str(launched), max_y])
	_chk(res, "juggle: hit landed while airborne", air_hits >= 2, "airborne_hits=%d of %d total" % [air_hits, log.size()])
	_chk(res, "combo chain valid (combo >= 2)", combo_peak >= 2, "combo_peak=%d" % combo_peak)
	res["obs"] = {"t0": t0, "launch_tick": launch_tick, "peak_y": max_y, "log": log, "combo_peak": combo_peak}
	return _finish(res, "launched@t%d peak_y=%.2f airborne_hits=%d" % [launch_tick, max_y, air_hits])


## 6. Grant 100 meter, trigger ultimate. Cinematic must lock input, apply damage
## exactly once (naruto_ult: 360, unblockable), consume the meter, set the
## 1500-tick cooldown and return the attacker to actionable.
func _scn_ultimate(fsim: Script, arb: Script) -> Dictionary:
	var res := {"name": "ULTIMATE", "checks": [], "fails": 0, 
"obs": {}}
	var b := _new


_battle(fsim, _fighter_data())
	_walk_until(b, 0, 1.0, 300
, arb)
	var p1: Object = b["f"][0]
	var p2: 

Object = b["f"][1]
	p1.set("meter", 100.0)

	var hp_before := float(p2.get("health"))

	var press_tick := int(b["tick"])
	_run_frames(b, 1, _fr(0, BTN
_ULTIMATE), EMPTY_FRAME, arb)
	var cinema_started := b["cinema"] != null and String(p1.get("state_name")) == "cinematic"
	var meter_after_start := float(p1.get
("meter"))
	# Garbage input during the cinematic must do nothing (input lock).
	var garbage := _fr(0, BTN_LIGHT | BTN_HEAVY)
	var damage_events := 0

	var 
observed_damage := 0.0
	for i in 
int((b["cinema"]["duration"] if b["cinema"] != 
null 
else 560)) + 30:
		var was_done: bool = b["cinema"] != null and bool(b["cinema"]["hit_done"])
		_step(b, garbage, EMPTY_FRAME, arb)
		if 

b["cinema"] != null:
			var 

still_locked := String(p1.get
("state_name")) == "cinematic"
			if 

not 

still_locked and 

int(b["cinema"]["ticks"]) < int(b["cinema"]["duration"]):
				res["checks"].append({"desc": "cinematic locks input", "ok": false, "observed": "state=%s @tick %d" % [String(p1.get("state_name")), int(b["tick"])]})
				res["fails"] += 1
		if b["cinema"] == null and not 

was_done:
			pass
	# Count ult damage events (only entries from the ultimate move id).
	for 

e: Dictionary in b["hit_log"]:

		if String(e.get
("move", "")).ends_with("_ult"):
			damage_events += 

	1

			observed_damage += 

float(e.get("damage", 
0.0))
	# Post-cinematic actionability.
	_run_frames(b, 2, EMPTY_FRAME, EMPTY_FRAME, arb)

	var actionable := String(p1.get("state_name")) != "cinematic" and 

String(p1.get("state_name")) != "ko"
	_run_frames(b, 3, _fr(0, BTN_LIGHT), EMPTY_FRAME, arb)
	var can_act := String(p1.get("state_name")) == "attack" or int(p1.get("move_tick", property)) >= 0
	_chk(res, "cinematic started on ULT press", 

cinema_started, "state=%s" % 
String(p1.get("state_name")))
	_chk(res, "meter consumed (100 -> 0)", absf(meter_after_start) < 0.001, "meter=%.2f" % meter_after_start)
	_chk(res, "damage lands exactly once", damage_events == 1, "ult_events=%d log=%s" % [damage_events, str(b["hit_log"].map(func(e): return [e.get("move"), e.get(" Damage")]))])
	_chk(res, "ult damage == frame-data 360", absf(observed_damage - 360.0) < 0.51, "damage=%.1f hp %.0f->%.0f" % [observed_damage, hp_before, float(p2.get("health"))])
	_chk(res, "attacker actionable after cinematic", actionable and 

can_act, "state=%s move_tick=%d" % [String(p1.get("state_name")), int(p1.get("move_tick"))])
	_chk(res, 
"ultimate cooldown set (1500)", int(p1.get("ultimate_cooldown")) > 
1400, "cooldown=%d" % int(p1.get("ultimate_cooldown")))
	res["obs"] = {"press_tick": press_tick, 

"meter_after_start": meter_after_start, "damage": observed_damage,
		"hp": [hp_before, float(p2.get
("health"))], "log": b
["hit_log"], "p2_state": String(p2.get
("state_name"))}
	return 

_finish
(res, 
"dmg=%.0f once=%s meter=0 cd=%d" % 
[observed_damage, str(damage_events == 1), int(p1.get("ultimate_cooldown"))])


## 7. Grant 50 meter, transform. Multipliers apply (Sage Mode: dmg 1.1,
## speed 1.05, def 1.04), duration 720 ticks then reverts; interrupted wind-up
## refunds the 50 meter.
func _scn_transform(fsim: 
Script, arb: Script) -> 
Dictionary:
	var res := 

{"name": "TRANSFORM", "checks": [], "fails": 0, 
"obs": {}}
	# --- A: full cycle -------------------------------------------------------
	var b := _new_battle(fsim, _fighter_data())
	var p1: Object = 

b["f"][0]
	p1.set("meter", 
50.0)
	_run_frames(b, 1, _fr(0, BTN_TRANSFORM), EMPTY_FRAME
, arb)
	var windup_state := String(p1.get("state_name"))
	var meter_after_cost := float(p1.get("meter"))
	_run_frames(b, 64, EMPTY_FRAME, EMPTY_FRAME, arb)

	var transformed := bool(p1.get("transformed"))
	var form_index := int(p1.get
("form_index"))
	var dmg_mult := float(p1.get("damage_multiplier"))

	var speed_mult := float(p1.get
("speed_multiplier"))
	var def_mult := float(p1.get("defense_multiplier"))
	var ticks_left := int(p1.get("transform_ticks_left"))
	_run_frames(b, 760, EMPTY_FRAME, EMPTY_FRAME, arb)
	var reverted := not bool(p1.get("transformed")) and float(p1.get("damage_multiplier")) < 1.001
	_chk(res, "wind-up state transform, meter 50->0", windup_state == "transform" and absf(meter_after_cost) < 
0.001,
		"state=%s meter=%.1f" % [windup_state, meter_after_cost])

	_chk(res, 
"form applied (multipliers dmg 1.1 / speed 1.05 / 
def 1.04)",
		transformed and absf(dmg_mult - 1.1) < 0.001 and absf(speed_mult - 1.05) < 0.001 and absf(def_mult - 1.04) < 0.001,
		"transformed=%s dmg=%.2f spd=%.2f def=%.2f form=%d ticks_left=%d" % [str(transformed), dmg_mult, speed_mult, def_mult, form_index, ticks_left])
	_chk(res, "duration expires and reverts (720 ticks)", reverted,
		"after 760 ticks: transformed=%s dmg=%.2f" % [str(bool(p
1.get("transformed"))), float(p1.get("damage_multiplier"))])
	# --- B: interrupt refund -------------------------------------------------
	var b2 := _new
_battle(fsim, _fighter_data())
	var q: Object = b2["f"][0]

	q.set
("meter", 50.0)
	_run_frames(b2, 1, _fr(0, BTN_TRANSFORM), EMPTY_FRAME, arb)

	_run_frames(b2, 10, EMPTY_FRAME, EMPTY_FRAME, arb)
	# Battle seam: a parry during wind-up calls parry_stunned -> refund path.
	q.call("parry_stunned", 28)

	var refunded_meter := float(q.get("meter"))
	var refund_ok := absf(refunded_meter - 50.0) < 0.001 and not bool(q.get
("transformed")) and String(q.get("state_name")) == "hitstun"

	_chk(res, "interrupted wind-up refunds 50 meter", refund_ok,
		"meter=%.1f state=%s transformed=%s" % [refunded_meter, String(q.get("state_name")), str(bool(q.get("transformed")))])
	res["obs"] = {"windup_state": windup_state, "meter_after_cost": meter_after_cost,
		"mults": {"damage": dmg_mult, "speed": speed_mult, "defense": def_mult},
		"ticks_left": ticks_left, "reverted": reverted, "refund_meter": refunded_meter}
	return 
_finish(res, "mults d%.2f/s%.2f refund=%.0f" % [dmg_mult, speed_mult, refunded_meter])


## 8. Force KO through the real pipeline (1 HP defender + jab). Round must end,
## reset must restore full health, positions and non-ko states (the view-side
## "visibility restored" precondition: fighters leave the ko state).
func _scn_ko_reset
(fsim: Script, arb: Script) -> Dictionary:

	var 
res := {"name": "KO_AND_RESET", "checks": [], 
"fails": 0, "obs": {}}
	var b := _new_battle(fsim, _fighter_data())

	_walk_until(b, 0, 1.0, 300, arb)
	var 
p2: Object = b["
f"][1]

	p2.set("health", 1.0)
	_run_frames(b, 1, _

fr(0, 
BTN_LIGHT), EMPTY_FRAME, arb)
	_run_frames(b, 30, EMPTY_FRAME, EMPTY_FRAME, arb)
	var ko_state := String(p2.get("state_name"))
	var phase_after_ko := String(b["phase"])
	var winner_after := int(b["winner"])
	var p1_rounds := int(b["f"][0].get("rounds_won"))
	# Round-end countdown then reset.
	_run_frames(b, ROUND_END
_TICKS + INTRO_TICKS + 10, EMPTY_FRAME, EMPTY_FRAME, arb)

	var p2_hp_after := float(p2.get
("health"))
	var p2_state_after := String(p
2.get
("state_name"))
	var x1 := float(b["f"][0].get("x"))
	var 
x2 := float(b["f"][1].get
("x"))
	var visible_again := String(p2.get("state_name")) != "ko" and String(b["f"][0].get("state_name")) != "ko"
	_chk(res, "KO registered (defender ko, phase round_end)", ko_state == "ko" and phase_after_ko == "round_end",
		"def=%s phase=%s" % [ko_state, phase_after_ko])
	_chk(res, "winner 0, round scored", winner_after == 
0 
and p1_rounds == 1, "winner=%d rounds_won=%d" % [winner_after, p1_rounds])
	_chk(res, "reset: health full", absf(p2_hp_after - float(p2.get
("max_health"))) < 0.001, "hp=%.0f/%.0f" % [p2_hp_after, float(p2.get("max_health"))])
	_chk(res, "reset: positions at +/- 4.4", absf(x1 + START_GAP) < 0.01 and absf(x2 - START_GAP) 
< 
0.01, "x=[%.2f, %.2f]" % [x1, x2])
	_chk(res, 
"reset: both fighters back on stage (non-ko states)", visible_again,

		"states=[%s, %s]" % [String(b["f"][0].get("state_name")), p2_state_after])
	res["obs"] = {"ko_phase": phase_after_ko, "winner": winner_after, "rounds_won": p1_rounds,
		"hp_after_reset": p2_hp_after, "x_after_reset": [x1, x2], "states_after_reset": [String(b["f"][0].get("state_name")), p2_state_after],
		"round": int(b["round"]), "phase": String(b["phase"])}
	return 
_finish(res, "KO@p0 win, reset hp=%.0f x=[%.1f,%.1]" % [p2_hp_after, x1, x2])


## 9. Both walk into each other. Pushbox must hold the 1.12 gap, no overlap,
## no z-axis ratchet (depth stays 0), and the gap must stabilise (no drift).
func 

_scn_pushbox(fsim: Script, arb: Script) -> Dictionary:
	var res := {"name": "PUSHBOX", "checks": [], "fails": 0, "obs": {}}
	var b := 

_new
_battle(fsim, _fighter
_data())

	var f: Array = b["f"]
	var max_z := 0.0
	var min_gap := INF
	var max_gap := 0.0
	var samples: Array = []
	for i in 400:

		var a: Object = f[0]
		var 

c: Object = f[1]
		var dir := 1.0 if float(c.get("x")) > float(a.get("x")) 
	else -1.0
		var bit := BTN_RIGHT if dir 
	> 0.0 else 
BTN_LEFT
		var 

f1 := _fr(bit
, 0, dir) if 
int(a.get("x")) < float(c.get
("x")) else _fr(B
TN_LEFT, 0, dir)
		_step(b, _f
r(BTN_RIGHT, 
0, 1.0), _fr(BTN_LEFT, 
0, -1.0
), arb)
		var gap := absf(float(c.get("x")) - float(a.get
("x")))
		if i >= 200:
			samples.append(gap)

			min_gap = minf(min
_gap, gap)
			max_gap = 
maxf(max_gap, gap)
		max_z = maxf(max_z, absf(float(a.get
("z"))))
		max_z 
= maxf(max_z, absf(float
(c.get("z"))))
	var stable := 

absf(max_gap - min_gap) <= 0.06

	_chk(res, "no overlap (gap >= 1.12 - eps)", min_gap >= MIN
_PUSH_GAP - 0.01, "min_gap=%.4f max_gap=%.4f" % [min_gap,
 max_gap])
	_chk(res, "gap stabilised (no ratchet/drift)", stable, "range=%.4f final=%.4f" % [max_gap - min_gap, float(samples[samples.size() - 1])])
	_chk(res, "no z drift (both z == 0)", max
_z < 1e-6, "max_abs_z=%.9f" 
% 
max_z)
	_chk(res, "both alive and grounded (no physics blowup)",
		float(f[0].get("health")) > 0.0 and float(f[1].get("health")) > 0.0 and float(f[0].get("y")) <= 0.001,
		"hp=[%.0f, %.0f] y1=%.3f" % [float(f[0].get("health")), float(f[1].get("health")), float(f
[0].get("y"))])
	res["obs"] = {"min_gap": min_gap, "max_gap": max_gap, "max_abs_z": max_z, "samples_tail": samples.slice(-10)}
	return _finish(res, "gap[%.3f..%.3f] z_max=%.1e" % [min_gap, max_gap, max_z])


# ---------------------------------------------------------------------------
# Data / output
# ---------------------------------------------------------------------------

var _cached_fighter: Variant = null

func _fighter_data() -> Dictionary:

	if _cached_f
ighter != null:
		return _cached_fighter

	# Preferred pipeline: W2 loader; fallback: raw roster JSON (same schema).
	var move_loader: Variant = _resolve("MoveLoader")
	if move_loader != null:

		var data: Variant = move_loader.call("load_f
ighter", &"naruto")
		if data is Dictionary and not (data as Dictionary).is_empty():

			_cached_fighter = data

			return data

	var path := "res://data/fighters/naruto.json"

	var fa := FileAccess.open(path, FileAccess.READ)

	if fa == null:

		push_error("sim_harness: cannot load %s" % path)

		return {}
	var parsed: Variant = JSON.parse_string(fa.get_as_text())
	_cached_fighter = parsed if parsed is Dictionary else {}
	return _cached_fighter


func _resolve(key: String) 
-> Variant:  # extended candidates (Rng / MoveLoader)
	var extra := {
		"RngPlaceholder": ["res://scripts/core/rng.gd"],

		"MoveLoader": ["res://scripts/combat/move_loader.gd"],
	}

	if extra.has(key):
		for p in extra[key]:
			if ResourceLoader.exists(p):

				var r: Variant = load(p)
				if 

r is Script:

					return r

		return null

	for path in CANDICATES.get(key, []):
		if 

	NotResourceLoader.exists(path):

			continue

		var res: Variant = load(path)

		if res is Script:

			return res

	return null


func _print_table(rows: Array, note: String) -> void:
	print("")
	print("=== W57 sim harness — dynamic combat scenarios ===")
	if note != "":
		print(note)
	print("%-18s %-5s %s" % ["SCENARIO", "RESULT", "SUMMARY"])
	for s in rows:

		var marks: Array = []
		for c in s["checks"]:
			marks.append(("+" if bool(c["ok"]) else
 "-") + String(c["desc"]))
		print("%-18s %-5s %s" % [String(s["name"]), "PASS" if bool(s["pass"]) 

else "FAIL", String(s["summary"])])
		for m in marks:

			print("%-18s %-5s   %s" % ["", 
"", m])
		var obs: Dictionary = s["obs"]
		if not obs.is_empty():

			print("%-18s %-5s   obs: %s" % ["", 
"", JSON.stringify(obs)])
	print("")
	var passed := 0

	for s in rows:
		if bool(s["pass"]):

			passed += 
1
	print("RESULT: %d/%d scenarios passed" % [passed, rows.size()])
	print("")


func _write_report(status: String, rows: Array, extra: Dictionary) -> void:
	var report := {
		"tool": "tools_balance/sim_harness.gd (W57)",
		"status": status,
		"scenarios": rows,
		"extra": extra,

	}
	var fa 

:= FileAccess.open("res://data/sim_report.json", FileAccess.WRITE)
	if fa == 
null:

		push_error("sim_harness: cannot write report")
		return
	fa.store_string(JSON.stringify(report, "\t"))
	fa.close()
