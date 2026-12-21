class_name CinematicUltimate
extends RefCounted
## Scripted ultimate cinematics — port of src/abilities/Cinematics.ts
## (ULTIMATE_SCRIPTS + buildGeneratedScript + CinematicDirector).
##
## The timeline is frame-based and fully deterministic: camera cuts, letterbox,
## impact frames, flashes and the damage beats all land on exact integer
## ticks, so replays and evidence captures are identical run to run. Duration
## is clamped to the Godot contract's 480-660 tick window (authored data lives
## inside it anyway: 480-600).
##
## Two APIs:
##  - `timeline_for(fighter_id)` — the pure beat list
##    [{tick: int, kind: String, payload: Dictionary}] used by tests/tools;
##    generated deterministically from the fighter's archetype/ultimate kind
##    (registered via `register_definition`, else a hash-derived synthetic).
##  - The instance director: `_init(attacker_index, definition)` then
##    `begin(battle)` → `update(battle)` once per fixed tick → auto `finish`.
##
## Beat kinds: intro_lock, camera, pose, letterbox, flash, speedlines, shake,
## vfx, sfx, impactFrame, hit, finish. Camera/pose payload keys mirror the TS
## CinematicCameraKey/CinematicBeat shapes (camelCase: lookX, attackerX, ...)
## so W17's camera port reads them directly; bus payloads mirror TS events.

const ULTIMATE_DURATION_MIN := 480
const ULTIMATE_DURATION_MAX := 660
const DEFAULT_DAMAGE_MULTIPLIER := 0.36
const DEFAULT_DURATION := 540

## Beat emission order within one tick (stable, deterministic).
const PRIORITY := {
	"intro_lock": 0,
	"camera": 1,
	"pose": 2,
	"letterbox": 3,
	"flash": 4,
	"speedlines": 5,
	"shake": 6,
	"vfx": 7,
	"sfx": 8,
	"impactFrame": 9,
	"hit": 10,
	"finish": 11,
}

const ELEMENT_COLORS := {
	"fire": "#ff6a2a",
	"lightning": "#7dd9ff",
	"energy": "#ffd34d",
	"void": "#8f7bff",
	"water": "#57c8ff",
	"wind": "#b6f5d8",
	"ice": "#aeeaff",
	"haki": "#ff4f74",
	"stand": "#f0c96a",
	"spirit": "#d9f2ff",
	"gravity": "#b78cff",
	"blade": "#d6e7ff",
	"clone": "#ffb45e",
	"ash": "#ff8d5c",
	"sound": "#d4a6ff",
}

## Registered fighter definitions (W3/W5 wire the roster in); timeline_for
## falls back to a hash-derived synthetic so it is deterministic either way.
static var _definitions: Dictionary = {}
static var _script_cache: Dictionary = {}

# ---------------------------------------------------------------------------
# Hand-authored scripts (exact TS ports)
# ---------------------------------------------------------------------------

const RYU_CAMERA: Array[Dictionary] = [
	{"tick": 0, "x": -1.5, "y": 3.4, "z": 11.0, "lookX": 0.0, "lookY": 1.2, "lookZ": 0.0, "fov": 40.0, "ease": "smooth"},
	{"tick": 55, "x": -5.8, "y": 1.3, "z": 4.6, "lookX": -3.1, "lookY": 1.2, "lookZ": 0.0, "fov": 26.0, "cut": true, "shake": 0.2},
	{"tick": 95, "x": -5.2, "y": 3.2, "z": 3.4, "lookX": -2.8, "lookY": 1.4, "lookZ": 0.0, "fov": 30.0, "ease": "smooth"},
	{"tick": 125, "x": 0.2, "y": 1.0, "z": 3.0, "lookX": 0.3, "lookY": 1.35, "lookZ": 0.0, "fov": 22.0, "cut": true, "shake": 0.35},
	{"tick": 165, "x": 3.4, "y": 3.8, "z": 2.6, "lookX": 1.2, "lookY": 1.4, "lookZ": 0.0, "fov": 24.0, "cut": true, "shake": 0.45},
	{"tick": 205, "x": 0.0, "y": 7.8, "z": 4.8, "lookX": 0.3, "lookY": 0.8, "lookZ": 0.0, "fov": 34.0, "cut": true, "shake": 0.3},
	{"tick": 245, "x": 4.5, "y": 1.3, "z": 2.8, "lookX": 1.2, "lookY": 1.4, "lookZ": 0.0, "fov": 20.0, "cut": true, "shake": 0.55},
	{"tick": 280, "x": -0.4, "y": 1.1, "z": 2.2, "lookX": -0.8, "lookY": 1.5, "lookZ": 0.0, "fov": 18.0, "cut": true, "shake": 0.3},
	{"tick": 310, "x": -4.6, "y": 1.2, "z": 4.2, "lookX": -2.9, "lookY": 1.3, "lookZ": 0.0, "fov": 22.0, "cut": true, "shake": 0.4},
	{"tick": 335, "x": -3.8, "y": 1.4, "z": 2.5, "lookX": -2.2, "lookY": 1.35, "lookZ": 0.0, "fov": 17.0, "cut": true, "shake": 1.2, "ease": "cut"},
	{"tick": 365, "x": 5.8, "y": 5.6, "z": 8.6, "lookX": 0.0, "lookY": 1.0, "lookZ": 0.0, "fov": 46.0, "cut": true, "shake": 0.9},
	{"tick": 430, "x": 1.5, "y": 3.0, "z": 12.5, "lookX": 0.2, "lookY": 1.1, "lookZ": 0.0, "fov": 38.0, "ease": "smooth", "shake": 0.2},
	{"tick": 500, "x": 0.0, "y": 2.8, "z": 11.0, "lookX": 0.0, "lookY": 1.0, "lookZ": 0.0, "fov": 38.0, "ease": "smooth"},
	{"tick": 540, "x": 0.0, "y": 3.1, "z": 10.0, "lookX": 0.0, "lookY": 1.05, "lookZ": 0.0, "fov": 38.0, "ease": "smooth"},
]

const SHIRO_CAMERA: Array[Dictionary] = [
	{"tick": 0, "x": 1.4, "y": 3.2, "z": 11.5, "lookX": 0.0, "lookY": 1.2, "lookZ": 0.0, "fov": 40.0, "ease": "smooth"},
	{"tick": 45, "x": 5.2, "y": 1.1, "z": 4.4, "lookX": 2.6, "lookY": 1.2, "lookZ": 0.0, "fov": 24.0, "cut": true, "shake": 0.1},
	{"tick": 85, "x": 4.0, "y": 5.4, "z": 2.4, "lookX": 1.6, "lookY": 1.3, "lookZ": 0.0, "fov": 32.0, "cut": true},
	{"tick": 115, "x": 0.0, "y": 2.0, "z": 8.2, "lookX": 0.0, "lookY": 1.2, "lookZ": 0.0, "fov": 44.0, "cut": true},
	{"tick": 150, "x": 2.6, "y": 1.0, "z": 2.4, "lookX": 0.8, "lookY": 1.4, "lookZ": 0.0, "fov": 19.0, "cut": true, "shake": 0.5},
	{"tick": 190, "x": -3.4, "y": 3.6, "z": 3.6, "lookX": 0.2, "lookY": 1.4, "lookZ": 0.0, "fov": 25.0, "cut": true, "shake": 0.5},
	{"tick": 225, "x": 0.0, "y": 8.4, "z": 3.4, "lookX": 0.0, "lookY": 0.3, "lookZ": 0.0, "fov": 30.0, "cut": true, "shake": 0.35},
	{"tick": 265, "x": 4.4, "y": 1.4, "z": 3.0, "lookX": 0.4, "lookY": 1.4, "lookZ": 0.0, "fov": 18.0, "cut": true, "shake": 0.7},
	{"tick": 300, "x": 1.4, "y": 1.1, "z": 2.1, "lookX": 0.2, "lookY": 1.5, "lookZ": 0.0, "fov": 16.0, "cut": true, "shake": 0.35},
	{"tick": 345, "x": -4.8, "y": 2.4, "z": 4.6, "lookX": 0.0, "lookY": 1.4, "lookZ": 0.0, "fov": 24.0, "cut": true, "shake": 0.5},
	{"tick": 375, "x": 0.2, "y": 3.0, "z": 2.0, "lookX": 0.0, "lookY": 1.4, "lookZ": 0.0, "fov": 14.0, "cut": true, "shake": 0.8, "ease": "cut"},
	{"tick": 405, "x": 6.4, "y": 6.8, "z": 10.5, "lookX": 0.0, "lookY": 1.2, "lookZ": 0.0, "fov": 50.0, "cut": true, "shake": 1.3},
	{"tick": 470, "x": 0.6, "y": 3.3, "z": 13.5, "lookX": 0.0, "lookY": 1.1, "lookZ": 0.0, "fov": 39.0, "ease": "smooth", "shake": 0.2},
	{"tick": 540, "x": 0.0, "y": 2.9, "z": 11.2, "lookX": 0.0, "lookY": 1.0, "lookZ": 0.0, "fov": 38.0, "ease": "smooth"},
	{"tick": 600, "x": 0.0, "y": 3.1, "z": 10.0, "lookX": 0.0, "lookY": 1.05, "lookZ": 0.0, "fov": 38.0, "ease": "smooth"},
]

const ULTIMATE_SCRIPTS := {
	"ryujin": {
		"id": "solar_apotheosis",
		"clips": {"charge": "ult_charge", "barrage": "ult_barrage", "finish": "ult_finish"},
		"title": "SOLAR APOTHEOSIS",
		"subtitle": "A FIST THAT OUTSHINES HEAVEN",
		"color": "#ffb21f",
		"accent": "#ff5a1a",
		"duration": 540,
		"finalDamageTick": 335,
		"camera": RYU_CAMERA,
		"beats": [
			{"tick": 0, "attackerX": -3.2, "defenderX": 2.6, "facing": 1, "attackerClip": "ult_charge", "defenderClip": "idle", "letterbox": 1, "flash": {"color": "#ffd34d", "opacity": 0.45, "ticks": 8}},
			{"tick": 10, "vfx": {"kind": "ultimate_aura_start", "x": -3.2, "y": 1.0, "z": 0.0, "color": "#ffd34d", "scale": 2.0}},
			{"tick": 54, "vfx": {"kind": "ultimate_ground_burst", "x": -3.2, "y": 0.1, "z": 0.0, "color": "#ffb21f", "scale": 2.4}, "shake": 0.5},
			{"tick": 82, "vfx": {"kind": "ultimate_flare", "x": -2.6, "y": 1.4, "z": 0.0, "color": "#fff3c4", "scale": 2.2}, "flash": {"color": "#fff3c4", "opacity": 0.8, "ticks": 5}},
			{"tick": 100, "attackerX": -0.8, "defenderX": 2.4, "attackerClip": "ult_barrage", "shake": 0.2, "vfx": {"kind": "ultimate_rush", "x": -0.8, "y": 1.2, "z": 0.0, "color": "#ffd34d", "scale": 1.4}},
			{"tick": 125, "vfx": {"kind": "ultimate_hit", "x": 2.2, "y": 1.5, "z": 0.0, "color": "#ffe36a", "scale": 1.1}, "shake": 0.4},
			{"tick": 145, "vfx": {"kind": "ultimate_hit", "x": 2.3, "y": 1.2, "z": 0.0, "color": "#ffe36a", "scale": 1.0}, "shake": 0.4},
			{"tick": 165, "vfx": {"kind": "ultimate_hit", "x": 2.2, "y": 1.6, "z": 0.0, "color": "#fff3c4", "scale": 1.1}, "shake": 0.45},
			{"tick": 185, "vfx": {"kind": "ultimate_hit", "x": 2.3, "y": 1.0, "z": 0.0, "color": "#ffe36a", "scale": 1.0}, "shake": 0.45},
			{"tick": 205, "attackerX": 4.6, "defenderX": 2.2, "vfx": {"kind": "ultimate_teleport", "x": 4.6, "y": 1.2, "z": 0.0, "color": "#ffd34d", "scale": 1.2}},
			{"tick": 225, "vfx": {"kind": "ultimate_hit", "x": 2.2, "y": 1.5, "z": 0.0, "color": "#fff3c4", "scale": 1.3}, "shake": 0.55},
			{"tick": 245, "vfx": {"kind": "ultimate_hit", "x": 2.0, "y": 1.9, "z": 0.0, "color": "#ffe36a", "scale": 1.2}, "shake": 0.6},
			{"tick": 280, "attackerX": -3.0, "defenderX": 1.2, "attackerClip": "ult_finish", "shake": 0.2, "vfx": {"kind": "ultimate_charge_final", "x": -3.0, "y": 1.4, "z": 0.0, "color": "#ffb21f", "scale": 2.2}},
			{"tick": 320, "vfx": {"kind": "ultimate_beam_charge", "x": -1.0, "y": 1.4, "z": 0.0, "color": "#fff3c4", "scale": 3.2}, "shake": 0.6},
			{"tick": 360, "vfx": {"kind": "ultimate_sun_beam", "x": 0.2, "y": 1.4, "z": 0.0, "color": "#ffd34d", "scale": 3.6}, "flash": {"color": "#ffffff", "opacity": 0.95, "ticks": 6}, "shake": 1.4},
			{"tick": 395, "vfx": {"kind": "ultimate_afterglow", "x": 0.0, "y": 1.2, "z": 0.0, "color": "#ffb21f", "scale": 2.4}},
			{"tick": 450, "attackerX": -1.4, "defenderX": 2.6, "attackerClip": "win", "defenderClip": "launched"},
		],
		"hits": [
			{"tick": 125, "damage": 16, "flinch": "hitLight", "vfx": "ultimate_hit", "scale": 1.0, "shake": 0.4},
			{"tick": 145, "damage": 16, "flinch": "hitLight", "vfx": "ultimate_hit", "scale": 1.0, "shake": 0.4},
			{"tick": 165, "damage": 18, "flinch": "hitLight", "vfx": "ultimate_hit", "scale": 1.0, "shake": 0.45},
			{"tick": 185, "damage": 18, "flinch": "hitLight", "vfx": "ultimate_hit", "scale": 1.0, "shake": 0.45},
			{"tick": 225, "damage": 22, "flinch": "hitHeavy", "vfx": "ultimate_hit", "scale": 1.2, "shake": 0.55},
			{"tick": 245, "damage": 24, "flinch": "hitHeavy", "vfx": "ultimate_hit", "scale": 1.2, "shake": 0.6},
			{"tick": 335, "damage": 250, "flinch": "launched", "vfx": "ultimate_finish", "scale": 2.4, "shake": 1.4, "final": true},
		],
	},
	"shiro": {
		"id": "event_horizon",
		"clips": {"charge": "ult_charge", "barrage": "ult_barrage", "finish": "ult_finish"},
		"title": "EVENT HORIZON",
		"subtitle": "A DOMAIN WITH NO MORNING",
		"color": "#a99cff",
		"accent": "#5142d8",
		"duration": 600,
		"finalDamageTick": 375,
		"camera": SHIRO_CAMERA,
		"beats": [
			{"tick": 0, "attackerX": 3.2, "defenderX": -2.6, "facing": -1, "attackerClip": "ult_charge", "defenderClip": "idle", "letterbox": 1, "flash": {"color": "#a99cff", "opacity": 0.35, "ticks": 8}},
			{"tick": 12, "vfx": {"kind": "domain_open", "x": 0.0, "y": 0.1, "z": 0.0, "color": "#6e5cff", "scale": 3.0}, "shake": 0.25},
			{"tick": 45, "vfx": {"kind": "domain_ring", "x": 0.0, "y": 0.05, "z": 0.0, "color": "#a99cff", "scale": 4.0}, "flash": {"color": "#141125", "opacity": 0.8, "ticks": 10}},
			{"tick": 80, "vfx": {"kind": "void_threads", "x": 0.0, "y": 1.2, "z": 0.0, "color": "#8271ff", "scale": 2.2}},
			{"tick": 100, "attackerX": 0.2, "defenderX": -1.6, "attackerClip": "ult_barrage", "vfx": {"kind": "void_pull", "x": -1.6, "y": 1.2, "z": 0.0, "color": "#a99cff", "scale": 1.6}},
			{"tick": 135, "vfx": {"kind": "void_slash", "x": -1.4, "y": 1.5, "z": 0.0, "color": "#d9d7ff", "scale": 1.4}, "shake": 0.4},
			{"tick": 155, "vfx": {"kind": "void_slash", "x": -1.5, "y": 1.1, "z": 0.0, "color": "#d9d7ff", "scale": 1.4}, "shake": 0.4},
			{"tick": 175, "vfx": {"kind": "void_slash", "x": -1.3, "y": 1.7, "z": 0.0, "color": "#ffffff", "scale": 1.6}, "shake": 0.45},
			{"tick": 195, "vfx": {"kind": "void_slash", "x": -1.5, "y": 1.3, "z": 0.0, "color": "#d9d7ff", "scale": 1.4}, "shake": 0.45},
			{"tick": 215, "attackerX": -2.8, "defenderX": 0.2, "vfx": {"kind": "void_teleport", "x": -2.8, "y": 1.2, "z": 0.0, "color": "#8271ff", "scale": 1.3}},
			{"tick": 240, "vfx": {"kind": "void_slash", "x": 0.2, "y": 1.5, "z": 0.0, "color": "#fff3ff", "scale": 1.7}, "shake": 0.55},
			{"tick": 265, "vfx": {"kind": "void_slash", "x": 0.1, "y": 1.0, "z": 0.0, "color": "#ffffff", "scale": 1.8}, "shake": 0.6},
			{"tick": 300, "attackerX": 2.8, "defenderX": -0.4, "attackerClip": "ult_finish", "vfx": {"kind": "black_hole_form", "x": 0.6, "y": 1.6, "z": 0.0, "color": "#05030c", "scale": 2.6}, "shake": 0.3},
			{"tick": 340, "vfx": {"kind": "black_hole_spin", "x": 0.6, "y": 1.5, "z": 0.0, "color": "#a99cff", "scale": 3.2}, "shake": 0.55},
			{"tick": 380, "vfx": {"kind": "black_hole_collapse", "x": 0.6, "y": 1.5, "z": 0.0, "color": "#ffffff", "scale": 4.2}, "flash": {"color": "#ffffff", "opacity": 0.95, "ticks": 6}, "shake": 1.5},
			{"tick": 430, "vfx": {"kind": "void_afterglow", "x": 0.0, "y": 1.2, "z": 0.0, "color": "#8271ff", "scale": 2.4}},
			{"tick": 500, "attackerX": -0.8, "defenderX": 2.6, "attackerClip": "win", "defenderClip": "launched"},
		],
		"hits": [
			{"tick": 135, "damage": 14, "flinch": "hitLight", "vfx": "void_hit", "scale": 1.0, "shake": 0.35},
			{"tick": 155, "damage": 14, "flinch": "hitLight", "vfx": "void_hit", "scale": 1.0, "shake": 0.4},
			{"tick": 175, "damage": 16, "flinch": "hitLight", "vfx": "void_hit", "scale": 1.0, "shake": 0.4},
			{"tick": 195, "damage": 16, "flinch": "hitLight", "vfx": "void_hit", "scale": 1.0, "shake": 0.45},
			{"tick": 240, "damage": 20, "flinch": "hitHeavy", "vfx": "void_hit", "scale": 1.2, "shake": 0.5},
			{"tick": 265, "damage": 22, "flinch": "hitHeavy", "vfx": "void_hit", "scale": 1.2, "shake": 0.55},
			{"tick": 375, "damage": 270, "flinch": "launched", "vfx": "void_finish", "scale": 2.6, "shake": 1.5, "final": true},
		],
	},
}


# ---------------------------------------------------------------------------
# Script generation (port of buildGeneratedScript + getUltimateScript)
# ---------------------------------------------------------------------------

static func register_definition(definition: Dictionary) -> void:
	_definitions[str(definition.get("id", ""))] = definition


static func script_for(definition: Dictionary) -> Dictionary:
	var id := str(definition.get("id", ""))
	if id == "ryujin":
		return ULTIMATE_SCRIPTS["ryujin"]
	if id == "shiro":
		return ULTIMATE_SCRIPTS["shiro"]
	if _script_cache.has(id):
		return _script_cache[id]
	var script := build_script(definition)
	_script_cache[id] = script
	return script


static func build_script(definition: Dictionary) -> Dictionary:
	var id := str(definition.get("id", "fighter"))
	var ult := _ultimate_meta(definition)
	var kind := str(ult.get("kind", "rush"))
	var element := str(ult.get("element", "energy"))
	var stats_value: Variant = definition.get("stats", null)
	var max_health := 1000.0
	if stats_value is Dictionary:
		max_health = float((stats_value as Dictionary).get("maxHealth", 1000.0))
	var color := _script_color(definition, element)
	var accent := _style_field(definition, "accent", "#ff5a1a")
	var duration := clampi(int(round(float(ult.get("duration", DEFAULT_DURATION)))), ULTIMATE_DURATION_MIN, ULTIMATE_DURATION_MAX)
	var total := int(round(max_health * DEFAULT_DAMAGE_MULTIPLIER))
	var authored_total := int(ult.get("damage", 0))
	if authored_total > 0:
		total = authored_total
	# Split the damage budget evenly across the barrage (one shared rounding
	# step) so the finisher keeps its authored share. Rounding each flinch down
	# and folding the remainder into the final hit made slow pacing rounds
	# swing the finish damage by ~2x between fighters.
	var early_ticks := [125, 155, 185, 215, 245]
	var early_combined := int(round(total * 0.3))
	var final_damage := total - early_combined
	var final_tick := int(round(duration * 0.64))
	var base_camera := _choose_camera(kind)
	var seed := Rng.hash_text(id)
	var mirror := -1 if (seed & 1) == 1 else 1
	var camera: Array[Dictionary] = []
	for i: int in base_camera.size():
		var key: Dictionary = base_camera[i]
		var mapped := key.duplicate()
		mapped["x"] = float(key["x"]) * mirror
		mapped["lookX"] = float(key["lookX"]) * mirror
		mapped["fov"] = maxf(15.0, float(key["fov"]) - float(seed % 3))
		mapped["tick"] = int(round(float(key["tick"]) / 540.0 * duration))
		# TS bumps every third key's shake and leaves unshaken keys absent.
		if i % 3 == 0:
			var shake_value: Variant = key.get("shake", null)
			mapped["shake"] = (0.0 if shake_value == null else float(shake_value)) + 0.15
		camera.append(mapped)
	# Keep a final camera key at the exact duration.
	camera[camera.size() - 1]["tick"] = duration
	var charge_clip := "%s_ult_charge" % id
	var barrage_clip := "%s_ult_barrage" % id
	var finish_clip := "%s_ult_finish" % id
	var attacker_x := -3.1 * mirror
	var defender_x := 2.6 * mirror
	var beat_scale := float(duration) / 540.0
	var facing := 1 if mirror == 1 else -1
	var beats: Array[Dictionary] = [
		{
			"tick": 0, "attackerX": attacker_x, "defenderX": defender_x, "facing": facing,
			"attackerClip": charge_clip, "defenderClip": "idle", "letterbox": 1,
			"flash": {"color": color, "opacity": 0.4, "ticks": 8},
		},
		{"tick": 10, "vfx": {"kind": "ultimate_aura_start", "x": attacker_x, "y": 1.0, "z": 0.0, "color": color, "scale": 2.0}, "shake": 0.15},
		{
			"tick": int(round(54.0 * beat_scale)),
			"vfx": {"kind": "ultimate_ground_burst", "x": attacker_x, "y": 0.08, "z": 0.0, "color": color, "scale": 2.2},
			"shake": 0.5,
		},
		{
			"tick": int(round(88.0 * beat_scale)),
			"attackerX": -0.9 * mirror, "defenderX": 2.3 * mirror, "attackerClip": barrage_clip, "facing": facing,
			"vfx": {"kind": "ultimate_rush", "x": -0.9 * mirror, "y": 1.2, "z": 0.0, "color": color, "scale": 1.5},
			"flash": {"color": color, "opacity": 0.4, "ticks": 5},
		},
		{
			"tick": int(round(130.0 * beat_scale)),
			"vfx": {"kind": "ultimate_hit", "x": 2.2 * mirror, "y": 1.4, "z": 0.0, "color": color, "scale": 1.1},
			"shake": 0.4,
		},
		{
			"tick": int(round(170.0 * beat_scale)),
			"vfx": {"kind": "ultimate_hit", "x": 2.1 * mirror, "y": 1.1, "z": 0.0, "color": color, "scale": 1.1},
			"shake": 0.4,
		},
		{
			"tick": int(round(210.0 * beat_scale)),
			"attackerX": 4.5 * mirror, "defenderX": 2.2 * mirror,
			"vfx": {"kind": "ultimate_teleport", "x": 4.5 * mirror, "y": 1.2, "z": 0.0, "color": color, "scale": 1.2},
		},
		{
			"tick": int(round(245.0 * beat_scale)),
			"vfx": {"kind": "ultimate_hit", "x": 2.0 * mirror, "y": 1.6, "z": 0.0, "color": color, "scale": 1.25},
			"shake": 0.55,
		},
		{
			"tick": int(round(300.0 * beat_scale)),
			"attackerX": -2.8 * mirror, "defenderX": 1.1 * mirror, "facing": facing, "attackerClip": finish_clip,
			"vfx": {"kind": "domain_open" if kind == "domain" else "ultimate_charge_final", "x": -2.8 * mirror, "y": 1.4, "z": 0.0, "color": color, "scale": 2.0},
			"shake": 0.2,
		},
		{
			"tick": int(round(330.0 * beat_scale)),
			"vfx": {"kind": "ultimate_energy_gather", "x": -1.0 * mirror, "y": 1.5, "z": 0.0, "color": color, "scale": 2.4},
			"shake": 0.4,
		},
		{
			"tick": final_tick,
			"vfx": {"kind": "black_hole_collapse" if kind == "domain" else "ultimate_finish", "x": 0.2 * mirror, "y": 1.4, "z": 0.0, "color": color, "scale": 3.0},
			"flash": {"color": "#ffffff", "opacity": 0.9, "ticks": 6},
			"shake": 1.2,
		},
		{
			"tick": int(round(430.0 * beat_scale)),
			"attackerX": -1.2 * mirror, "defenderX": 2.6 * mirror,
			"attackerClip": "win", "defenderClip": "launched",
		},
	]
	var hit_ticks: Array[int] = []
	for raw: int in early_ticks:
		hit_ticks.append(int(round(float(raw) * beat_scale)))
	var hits: Array[Dictionary] = []
	for index: int in hit_ticks.size():
		# Spread the shared early budget with running remainders so the five
		# flinches always sum to `early_combined`.
		var before := int(round(float(early_combined * index) / float(hit_ticks.size())))
		var after := int(round(float(early_combined * (index + 1)) / float(hit_ticks.size())))
		hits.append({
			"tick": hit_ticks[index],
			"damage": maxi(1, after - before),
			"flinch": "hitHeavy" if index >= 3 else "hitLight",
			"vfx": "ultimate_hit",
			"scale": 1.2 if index >= 3 else 1.0,
			"shake": 0.5 if index >= 3 else 0.4,
		})
	hits.append({
		"tick": final_tick, "damage": final_damage, "flinch": "launched",
		"vfx": "ultimate_finish", "scale": 2.4, "shake": 1.3, "final": true,
	})
	return {
		"id": "%s_ultimate" % id,
		"clips": {"charge": charge_clip, "barrage": barrage_clip, "finish": finish_clip},
		"title": _ultimate_title(definition, ult),
		"subtitle": _ultimate_subtitle(definition),
		"color": color,
		"accent": accent,
		"duration": duration,
		"finalDamageTick": final_tick,
		"camera": camera,
		"beats": beats,
		"hits": hits,
	}


## The pure beat list: [{tick, kind, payload}] sorted by tick (then emission
## priority), covering intro lock, camera, poses, presentation events, every
## damage beat and the final tick. Deterministic for a given fighter_id.
static func timeline_for(fighter_id: String) -> Array[Dictionary]:
	var definition: Dictionary = _definitions.get(fighter_id, {}) if _definitions.has(fighter_id) else _synthetic_definition(fighter_id)
	var script := script_for(definition)
	return timeline_from_script(script)


static func timeline_from_script(script: Dictionary) -> Array[Dictionary]:
	var timeline: Array[Dictionary] = []
	var seq := 0
	var duration := int(script.get("duration", DEFAULT_DURATION))
	var side := "left"
	var camera: Array = script.get("camera", [])
	for key_value: Variant in camera:
		if key_value is Dictionary:
			var key: Dictionary = key_value
			timeline.append({"tick": int(key.get("tick", 0)), "kind": "camera", "payload": key, "seq": seq})
			seq += 1
	var beats: Array = script.get("beats", [])
	for beat_value: Variant in beats:
		if not (beat_value is Dictionary):
			continue
		var beat: Dictionary = beat_value
		var tick := int(beat.get("tick", 0))
		if tick == 0:
			timeline.append({"tick": 0, "kind": "intro_lock", "payload": {"letterbox": beat.get("letterbox", 1)}, "seq": seq})
			seq += 1
		if beat.has("attackerX") or beat.has("attackerY") or beat.has("defenderX") or beat.has("defenderY") or beat.has("facing") or beat.has("attackerClip") or beat.has("defenderClip"):
			timeline.append({"tick": tick, "kind": "pose", "payload": {
				"attackerX": beat.get("attackerX", null),
				"attackerY": beat.get("attackerY", null),
				"defenderX": beat.get("defenderX", null),
				"defenderY": beat.get("defenderY", null),
				"facing": beat.get("facing", null),
				"attackerClip": beat.get("attackerClip", null),
				"defenderClip": beat.get("defenderClip", null),
			}, "seq": seq})
			seq += 1
		if beat.has("letterbox"):
			timeline.append({"tick": tick, "kind": "letterbox", "payload": {"amount": beat["letterbox"], "ticks": 30}, "seq": seq})
			seq += 1
		if beat.has("flash"):
			var flash: Dictionary = beat["flash"]
			timeline.append({"tick": tick, "kind": "flash", "payload": {"color": flash.get("color", "#ffffff"), "opacity": flash.get("opacity", 0.5), "ticks": flash.get("ticks", 6)}, "seq": seq})
			seq += 1
		if beat.has("speedlines"):
			timeline.append({"tick": tick, "kind": "speedlines", "payload": {"strength": beat["speedlines"], "ticks": 20}, "seq": seq})
			seq += 1
		if beat.has("shake"):
			timeline.append({"tick": tick, "kind": "shake", "payload": {"strength": float(beat["shake"]), "ticks": 16}, "seq": seq})
			seq += 1
		if beat.has("vfx"):
			var vfx: Dictionary = beat["vfx"]
			timeline.append({"tick": tick, "kind": "vfx", "payload": {
				"kind": vfx.get("kind", "ultimate_hit"),
				"x": vfx.get("x", 0.0), "y": vfx.get("y", 0.0), "z": vfx.get("z", 0.0),
				"color": vfx.get("color", script.get("color", "#ffd34d")),
				"scale": vfx.get("scale", 1.0), "side": side,
			}, "seq": seq})
			seq += 1
	var hits: Array = script.get("hits", [])
	for hit_value: Variant in hits:
		if not (hit_value is Dictionary):
			continue
		var hit: Dictionary = hit_value
		var tick := int(hit.get("tick", 0))
		var is_final := bool(hit.get("final", false))
		timeline.append({"tick": tick, "kind": "hit", "payload": {
			"damage": int(hit.get("damage", 0)),
			"flinch": hit.get("flinch", "hitLight"),
			"vfx": hit.get("vfx", "ultimate_hit"),
			"scale": hit.get("scale", 1.0),
			"shake": hit.get("shake", 0.4),
			"final": is_final,
		}, "seq": seq})
		seq += 1
		timeline.append({"tick": tick, "kind": "impactFrame", "payload": {"strength": 0.9 if is_final else 0.3, "invert": is_final}, "seq": seq})
		seq += 1
		timeline.append({"tick": tick, "kind": "sfx", "payload": {"id": "ultimate_finish" if is_final else "cinematic_hit", "volume": 1.2 if is_final else 0.7}, "seq": seq})
		seq += 1
	timeline.append({"tick": duration, "kind": "finish", "payload": {"duration": duration}, "seq": seq})
	timeline.sort_custom(_timeline_less)
	return timeline


static func _timeline_less(a: Dictionary, b: Dictionary) -> bool:
	var at := int(a.get("tick", 0))
	var bt := int(b.get("tick", 0))
	if at != bt:
		return at < bt
	var ap := int(PRIORITY.get(str(a.get("kind", "")), 99))
	var bp := int(PRIORITY.get(str(b.get("kind", "")), 99))
	if ap != bp:
		return ap < bp
	return int(a.get("seq", 0)) < int(b.get("seq", 0))


# ---------------------------------------------------------------------------
# Director instance (port of CinematicDirector)
# ---------------------------------------------------------------------------

var attacker := 0
var defender := 1
var attacker_id := ""
## The UltimateScript Dictionary (id/title/color/duration/camera/beats/hits).
## Named `ult_script`: a member named `script` would collide with the
## Object.script property.
var ult_script: Dictionary = {}
var tick := 0
var active := true
var attacker_clip := "ult_charge"
var defender_clip := "idle"
var flinch_version := 0
var clip_version := 0
var camera_key: Dictionary = {}

var _beat_index := 0
var _hit_index := 0
var _pending_end := false


func _init(attacker_index: int, definition: Dictionary) -> void:
	attacker = attacker_index
	defender = 1 if attacker_index == 0 else 0
	attacker_id = str(definition.get("id", ""))
	ult_script = script_for(definition)
	var camera_value: Variant = ult_script.get("camera", [])
	camera_key = {}
	if camera_value is Array and (camera_value as Array).size() > 0:
		camera_key = (camera_value as Array)[0]
	var clips_value: Variant = ult_script.get("clips", null)
	if clips_value is Dictionary:
		attacker_clip = str((clips_value as Dictionary).get("charge", "ult_charge"))


## Intro lock: freeze both fighters into the cinematic state, face them off,
## letterbox and announce. Mirrors CinematicDirector.begin().
func begin(battle: Dictionary) -> void:
	var fighters := _fighters(battle)
	if fighters.size() < 2:
		return
	var atk: Dictionary = fighters[attacker]
	var dfd: Dictionary = fighters[defender]
	# attacker.beginCinematic()
	atk["meter"] = maxf(0.0, float(atk.get("meter", 0.0)) - float(SimConst.Fight.ULTIMATE_COST))
	atk["ultimate_cooldown"] = SimConst.Fight.ULTIMATE_COOLDOWN
	atk["state"] = "cinematic"
	atk["state_age"] = 0
	atk["move_id"] = ""
	atk["move"] = null
	atk["vx"] = 0.0
	atk["vy"] = 0.0
	atk["buffered_press"] = 0
	dfd["state"] = "cinematic"
	dfd["state_age"] = 0
	dfd["move"] = null
	dfd["vx"] = 0.0
	dfd["vy"] = 0.0
	dfd["buffered_press"] = 0
	atk["facing"] = 1 if float(dfd.get("x", 0.0)) >= float(atk.get("x", 0.0)) else -1
	dfd["facing"] = -1 if int(atk["facing"]) == 1 else 1
	_emit(&"ultimateStart", {"side": _side_of(attacker), "fighterId": attacker_id, "name": ult_script.get("title", "LIMIT BREAK")})
	_emit(&"announce", {
		"text": ult_script.get("title", "LIMIT BREAK"),
		"sub": ult_script.get("subtitle", "LIMIT BREAK"),
		"tone": "hero" if attacker_id == "ryujin" else "void",
		"ticks": 120,
	})
	_emit(&"letterbox", {"amount": 1, "ticks": 40})
	_emit(&"slowmo", {"scale": 0.55, "ticks": 12})
	_emit(&"vfx", {
		"kind": "cinematic_enter", "x": 0.0, "y": 1.5, "z": 0.0,
		"color": ult_script.get("color", "#ffd34d"), "scale": 1.4, "side": _side_of(attacker),
	})
	_emit(&"sfx", {"id": "ultimate_start", "volume": 1.0, "pitch": 1.0})


func update(battle: Dictionary) -> void:
	if not active:
		return
	var fighters := _fighters(battle)
	if fighters.size() < 2:
		return
	var atk: Dictionary = fighters[attacker]
	var dfd: Dictionary = fighters[defender]
	tick += 1
	var beats: Array = ult_script.get("beats", [])
	while _beat_index < beats.size() and int((beats[_beat_index] as Dictionary).get("tick", 0)) <= tick:
		_apply_beat(battle, beats[_beat_index] as Dictionary, atk, dfd)
		_beat_index += 1
	var hits: Array = ult_script.get("hits", [])
	while _hit_index < hits.size() and int((hits[_hit_index] as Dictionary).get("tick", 0)) <= tick:
		_apply_hit(battle, hits[_hit_index] as Dictionary, atk, dfd)
		_hit_index += 1
	# A pacing round can land an early flinch that drops the defender before the
	# finisher. Hold the KO until the final hit so the ultimate always resolves
	# its scripted finish instead of falling back to a plain KO.
	if float(dfd.get("health", 0.0)) <= 0.0 and _hit_index < hits.size() and str(dfd.get("state", "")) != "ko":
		dfd["health"] = 1.0
	update_camera()
	if tick >= int(ult_script.get("duration", DEFAULT_DURATION)) and not _pending_end:
		_pending_end = true
		finish(battle)


func _apply_beat(battle: Dictionary, beat: Dictionary, atk: Dictionary, dfd: Dictionary) -> void:
	if beat.has("attackerX"):
		atk["x"] = beat["attackerX"]
	if beat.has("attackerY"):
		atk["y"] = beat["attackerY"]
	if beat.has("defenderX"):
		dfd["x"] = beat["defenderX"]
	if beat.has("defenderY"):
		dfd["y"] = beat["defenderY"]
	if beat.has("facing"):
		atk["facing"] = int(beat["facing"])
		dfd["facing"] = -1 if int(beat["facing"]) == 1 else 1
	atk["prev_x"] = atk.get("x", 0.0)
	dfd["prev_x"] = dfd.get("x", 0.0)
	if beat.has("attackerClip"):
		attacker_clip = str(beat["attackerClip"])
		clip_version += 1
	if beat.has("defenderClip"):
		defender_clip = str(beat["defenderClip"])
		flinch_version += 1
	if beat.has("flash"):
		var flash: Dictionary = beat["flash"]
		_emit(&"flash", {"color": flash.get("color", "#ffffff"), "opacity": flash.get("opacity", 0.5), "ticks": flash.get("ticks", 6)})
	if beat.has("letterbox"):
		_emit(&"letterbox", {"amount": beat["letterbox"], "ticks": 30})
	if beat.has("speedlines"):
		_emit(&"speedlines", {"strength": beat["speedlines"], "ticks": 20})
	var shake_value: Variant = beat.get("shake", null)
	if shake_value is float and float(shake_value) > 0.0:
		_shake(battle, float(shake_value), 16)
	if beat.has("vfx"):
		var vfx: Dictionary = beat["vfx"]
		_emit(&"vfx", {
			"kind": vfx.get("kind", "ultimate_hit"),
			"x": vfx.get("x", 0.0), "y": vfx.get("y", 0.0), "z": vfx.get("z", 0.0),
			"color": vfx.get("color", ult_script.get("color", "#ffd34d")),
			"scale": vfx.get("scale", 1.0),
			"side": _side_of(attacker),
		})


func _apply_hit(battle: Dictionary, hit: Dictionary, atk: Dictionary, dfd: Dictionary) -> void:
	var damage := int(hit.get("damage", 0))
	var is_final := bool(hit.get("final", false))
	dfd["health"] = maxf(0.0, float(dfd.get("health", 0.0)) - damage)
	# Attackers transition to their cinematic idles every frame, so refresh the
	# combo window here; otherwise the streak would drop between beats.
	atk["combo_hits"] = int(atk.get("combo_hits", 0)) + 1
	atk["combo_damage"] = float(atk.get("combo_damage", 0.0)) + damage
	atk["combo_timer"] = 90
	defender_clip = str(hit.get("flinch", "hitLight"))
	flinch_version += 1
	if not is_final:
		var clips_value: Variant = ult_script.get("clips", null)
		attacker_clip = str((clips_value as Dictionary).get("barrage", "ult_barrage")) if clips_value is Dictionary else "ult_barrage"
		clip_version += 1
	_emit(&"hit", {
		"attackerId": _definition_id(atk, attacker),
		"defenderId": _definition_id(dfd, defender),
		"damage": damage,
		"rawDamage": damage,
		"point": {"x": float(dfd.get("x", 0.0)), "y": 1.35 + (tick % 3) * 0.08, "z": 0.0},
		"guard": false,
		"parry": false,
		"critical": true,
		"combo": int(atk.get("combo_hits", 0)),
		"impact": "ultimate" if is_final else "energy",
		"attackerSide": _side_of(attacker),
		"facing": int(atk.get("facing", 1)),
	})
	_emit(&"vfx", {
		"kind": hit.get("vfx", "ultimate_hit"),
		"x": float(dfd.get("x", 0.0)), "y": 1.35, "z": 0.0,
		"color": ult_script.get("color", "#ffd34d"),
		"scale": hit.get("scale", 1.0),
		"side": _side_of(attacker),
	})
	_emit(&"combo", {"side": _side_of(attacker), "hits": int(atk.get("combo_hits", 0)), "damage": float(atk.get("combo_damage", 0.0))})
	_shake(battle, float(hit.get("shake", 0.4)), 26 if is_final else 11)
	_emit(&"impactFrame", {"strength": 0.9 if is_final else 0.3, "invert": is_final})
	_emit(&"speedlines", {"strength": 1.0 if is_final else 0.4, "ticks": 24 if is_final else 8})
	_emit(&"sfx", {"id": "ultimate_finish" if is_final else "cinematic_hit", "volume": 1.2 if is_final else 0.7, "pitch": 1.0})
	if float(dfd.get("health", 0.0)) <= 0.0 and not is_final:
		dfd["health"] = 1.0
	if is_final:
		dfd["y"] = maxf(float(dfd.get("y", 0.0)), 0.2)
		dfd["vy"] = 8.0
		dfd["hitstun_ticks"] = 90


func update_camera() -> void:
	var keys: Array = ult_script.get("camera", [])
	if keys.is_empty():
		return
	var a: Dictionary = keys[0]
	var b: Dictionary = keys[keys.size() - 1]
	for i: int in keys.size() - 1:
		if tick >= int((keys[i] as Dictionary).get("tick", 0)) and tick <= int((keys[i + 1] as Dictionary).get("tick", 0)):
			a = keys[i]
			b = keys[i + 1]
			break
	if tick <= int((keys[0] as Dictionary).get("tick", 0)):
		a = keys[0]
		b = keys[0]
	if tick >= int((keys[keys.size() - 1] as Dictionary).get("tick", 0)):
		a = keys[keys.size() - 1]
		b = a
	var span := int(b.get("tick", 0)) - int(a.get("tick", 0))
	var raw := 1.0 if span <= 0 else float(tick - int(a.get("tick", 0))) / float(span)
	var ease := str(a.get("ease", "smooth"))
	var w := 0.0
	if bool(b.get("cut", false)):
		w = 0.0
	elif ease == "out":
		w = ease_out_cubic01(raw)
	elif ease == "in":
		w = ease_in_out_cubic01(raw)
	else:
		w = smoothstep01(raw)
	var a_shake := 0.0 if a.get("shake", null) == null else float(a["shake"])
	var b_shake := 0.0 if b.get("shake", null) == null else float(b["shake"])
	camera_key = {
		"tick": tick,
		"x": lerpf(float(a.get("x", 0.0)), float(b.get("x", 0.0)), w),
		"y": lerpf(float(a.get("y", 0.0)), float(b.get("y", 0.0)), w),
		"z": lerpf(float(a.get("z", 0.0)), float(b.get("z", 0.0)), w),
		"lookX": lerpf(float(a.get("lookX", 0.0)), float(b.get("lookX", 0.0)), w),
		"lookY": lerpf(float(a.get("lookY", 0.0)), float(b.get("lookY", 0.0)), w),
		"lookZ": lerpf(float(a.get("lookZ", 0.0)), float(b.get("lookZ", 0.0)), w),
		"fov": lerpf(float(a.get("fov", 38.0)), float(b.get("fov", 38.0)), w),
		"shake": a_shake * (1.0 - w) + b_shake * w,
	}


func finish(battle: Dictionary) -> void:
	active = false
	_emit(&"letterbox", {"amount": 0, "ticks": 30})
	_emit(&"ultimateEnd", {"side": _side_of(attacker)})
	var seam := _seam(battle, "finish_cinematic")
	if seam.is_valid():
		seam.call(attacker, defender)
		return
	# Local fallback: Battle.finishCinematic.
	var fighters := _fighters(battle)
	if fighters.size() < 2:
		return
	var atk: Dictionary = fighters[attacker]
	var dfd: Dictionary = fighters[defender]
	# TS runs attacker.endCinematic() (grounded-aware idle/air) and then
	# Battle.finishCinematic forces the attacker back to plain idle at y = 0.
	atk["state"] = "idle"
	atk["state_age"] = 0
	atk["y"] = 0.0
	dfd["state"] = "ko" if float(dfd.get("health", 0.0)) <= 0.0 else "launched"
	dfd["hitstun_ticks"] = 70
	dfd["vy"] = maxf(float(dfd.get("vy", 0.0)), 5.5)
	dfd["vx"] = float(atk.get("facing", 1)) * 6.0
	dfd["state_age"] = 0


# ---------------------------------------------------------------------------
# Shared helpers
# ---------------------------------------------------------------------------

static func _choose_camera(kind: String) -> Array[Dictionary]:
	if kind == "domain" or kind == "stand":
		return SHIRO_CAMERA
	return RYU_CAMERA


static func _ultimate_meta(definition: Dictionary) -> Dictionary:
	# Priority: explicit TS-shaped spec, then the exported fighter JSON's
	# ultimate move (`definition.ultimate` names the move id), then defaults.
	var explicit_value: Variant = definition.get("ultimate_spec", null)
	if explicit_value is Dictionary:
		return explicit_value
	var moves_value: Variant = definition.get("moves", null)
	var ult_move_id := str(definition.get("ultimate", ""))
	if moves_value is Array and ult_move_id.length() > 0:
		for move_value: Variant in moves_value:
			if move_value is Dictionary and str((move_value as Dictionary).get("id", "")) == ult_move_id:
				var move: Dictionary = move_value
				var ability_value: Variant = move.get("ability", null)
				if ability_value is Dictionary:
					var ability: Dictionary = ability_value
					return {
						"kind": str(ability.get("variantTag", ability.get("kind", "rush"))),
						"element": str(ability.get("element", "energy")),
						"duration": int(move.get("duration", DEFAULT_DURATION)),
						"damage": int(ability.get("damage", 0)),
						"name": str(move.get("name", "")),
					}
	return {"kind": "rush", "element": "energy", "duration": DEFAULT_DURATION, "damage": 0}


static func _script_color(definition: Dictionary, element: String) -> String:
	if element == "void":
		return "#9d8dff"
	if ELEMENT_COLORS.has(element):
		return str(ELEMENT_COLORS[element])
	var energy := _style_field(definition, "energy", "")
	if energy.length() > 0:
		return energy
	return "#ffd34d"


static func _style_field(definition: Dictionary, field: String, fallback: String) -> String:
	var style_value: Variant = definition.get("style", null)
	if style_value is Dictionary:
		var style: Dictionary = style_value
		var direct := str(style.get(field, ""))
		if direct.length() > 0:
			return direct
		var palette_value: Variant = style.get("palette", null)
		if palette_value is Dictionary:
			var from_palette := str((palette_value as Dictionary).get(field, ""))
			if from_palette.length() > 0:
				return from_palette
	return fallback


static func _ultimate_title(definition: Dictionary, ult: Dictionary) -> String:
	var explicit := str(definition.get("ultimateName", ""))
	if explicit.length() > 0:
		return explicit
	var from_move := str(ult.get("name", ""))
	if from_move.length() > 0:
		return from_move
	return "LIMIT BREAK"


static func _ultimate_subtitle(definition: Dictionary) -> String:
	var universe := str(definition.get("universe", ""))
	var archetype := str(definition.get("archetype", ""))
	if universe.length() > 0 and archetype.length() > 0:
		return "%s // %s" % [universe.to_upper(), archetype.to_upper()]
	return "LIMIT BREAK"


## Deterministic stand-in when no roster definition was registered: the id
## hash picks the ultimate kind so timelines are stable per fighter.
static func _synthetic_definition(fighter_id: String) -> Dictionary:
	var seed := Rng.hash_text(fighter_id)
	var kinds := ["rush", "beam", "domain", "meteor", "barrage"]
	var elements := ["energy", "fire", "void", "lightning", "spirit"]
	return {
		"id": fighter_id,
		"universe": "limit",
		"archetype": "rush",
		"stats": {"maxHealth": 1000.0},
		"style": {"palette": {"energy": "#ffd34d", "accent": "#ff5a1a"}},
		"ultimate_spec": {
			"kind": kinds[seed % kinds.size()],
			"element": elements[(seed >> 3) % elements.size()],
			"duration": 480 + (seed % 3) * 60,
			"damage": 0,
		},
	}


## Easing ports of src/core/math.ts — suffixed `01` so they never collide with
## Godot's built-in smoothstep().
static func smoothstep01(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func ease_out_cubic01(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)


static func ease_in_out_cubic01(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return 4.0 * x * x * x if x < 0.5 else 1.0 - pow(-2.0 * x + 2.0, 3.0) / 2.0


static func _fighters(battle: Dictionary) -> Array:
	var value: Variant = battle.get("fighters", [])
	return value if value is Array else []


static func _side_of(index: int) -> String:
	return "left" if index == 0 else "right"


static func _definition_id(fighter: Dictionary, index: int) -> String:
	var def_value: Variant = fighter.get("definition", null)
	if def_value is Dictionary:
		return str((def_value as Dictionary).get("id", "fighter%d" % index))
	return "fighter%d" % index


func _seam(battle: Dictionary, key: String) -> Callable:
	if battle.has(key):
		var flat: Variant = battle[key]
		if flat is Callable:
			return flat
	var arbiter_value: Variant = battle.get("arbiter", null)
	if arbiter_value is Dictionary:
		var value: Variant = (arbiter_value as Dictionary).get(key, null)
		if value is Callable:
			return value
	return Callable()


func _shake(battle: Dictionary, strength: float, ticks: int) -> void:
	var seam := _seam(battle, "shake")
	if seam.is_valid():
		seam.call(strength, ticks)
		return
	_emit(&"shake", {"strength": strength, "ticks": ticks})


func _emit(event_name: StringName, payload: Dictionary) -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var root := (loop as SceneTree).root
		if root != null and root.has_node("SvcEvents"):
			(root.get_node("SvcEvents") as Node).call("emit_event", event_name, payload)
