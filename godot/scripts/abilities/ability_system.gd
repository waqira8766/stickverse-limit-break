class_name AbilitySystem
extends RefCounted
## Scripted special-move side effects — port of src/abilities/AbilitySystem.ts.
##
## Everything keys off integer move ticks, so replays and the AI produce
## identical projectiles, zones and teleports. No wall-clock time, no
## Math.random: the only RNG source is the caller-supplied `Rng`, and this
## layer deliberately draws nothing from it (fully authored timing, TS parity).
##
## BATTLE SEAM (W3 wires this; the shape is frozen here):
##   battle["fighters"]: Array[Dictionary] — FighterSim-style state dicts with
##       the CONTRACTS.md keys (x, y, z, vx, vy, facing, state, move_tick,
##       health, guard, meter, invuln_ticks, combo_hits, crouching, grounded,
##       index, definition{ id, style{ energy, accent } or style.palette{...},
##       stats{ maxHealth } }) plus "used_hits" (Dictionary of retired melee
##       window ids shared with the arbiter).
##   battle["arbiter"]: optional Dictionary of Callables — "apply_external_hit",
##       "teleport_fighter", "shake", "afterimage", "add_hitstop", "gain_meter",
##       "start_cinematic". Flat battle["<name>"] Callables take precedence.
##       When a seam is missing, a local deterministic fallback applies the
##       effect directly to the fighter dicts (tests rely on these).
##   battle["projectiles"] / battle["zones"]: mirrors of this system's owned
##       arrays (same Array reference) for render/VFX/AI consumers.
##
## OWNED STATE — fixed keys per contract:
##   projectiles: {kind, x, y, z, vx, vy, facing, radius, damage, life_ticks,
##       element, color, owner} (+ internal id, vz, hitstun, blockstun, hitstop,
##       knockback, launch, hit_level, max_life_ticks, accent, pierce,
##       consumed, trail).
##   zones: {x, z, radius, life_ticks, delay_ticks, damage, element, owner,
##       hit_interval, last_hit_tick} (+ internal id, kind, y, age, color,
##       hitstun, launch, burst_ticks, exploded).
##
## DEVINATION vs TS: `move` is a Dictionary mirroring the fighter-JSON move
## object (id, startup, hits[{start, end, damage, ...}], ability{kind, ...}),
## not a typed MoveDef class — W2's frame_data.gd has not landed. Hit windows
## fall back to `startup` when `hits` is absent.

const Geometry := preload("res://scripts/abilities/ability_geometry.gd")

const SOLAR_HIT: Dictionary = {
	"damage": 92.0, "hitstun": 32, "blockstun": 20, "hitstop": 10,
	"knockback": Vector3(8.5, 3.5, 0.0), "launch": false, "hit_level": "mid",
	"impact": "energy", "chip": 0.22, "guard_damage": 24,
}

const VOID_HIT: Dictionary = {
	"damage": 58.0, "hitstun": 24, "blockstun": 14, "hitstop": 7,
	"knockback": Vector3(5.0, 3.0, 0.0), "launch": false, "hit_level": "mid",
	"impact": "void", "chip": 0.18, "guard_damage": 15,
}

## How far ahead of the opponent's centre a teleport lands. Chosen so the
## arrival point sits just inside the special's own contact reach (~0.9) and
## outside the push-out radius, so the follow-up swing connects without the
## separation pass dragging the attacker back through the target.
const TELEPORT_LANDING_GAP := 1.15

## Minimum distance a teleport leaves between the two bodies (push-out is 0.56).
const TELEPORT_MIN_GAP := 0.75

## Generic projectiles must live long enough to leave the attacker's body.
const MIN_PROJECTILE_LIFE := 24

## TS ARENA.minZ/maxZ; SimConst.Arena does not carry z bounds yet (W1).
const ARENA_MIN_Z := -2.6
const ARENA_MAX_Z := 2.6

const DEFAULT_ENERGY_COLOR := "#ffd34d"
const DEFAULT_ACCENT_COLOR := "#ff5a1a"

## Teleport phasing is invulnerable for the 8 ticks before arrival minus the
## last 2 (the snap itself trades again) — the window requested by contract.
const TELEPORT_INVULN_BEFORE := 8
const TELEPORT_INVULN_AFTER_GAP := 2

var projectiles: Array[Dictionary] = []
var zones: Array[Dictionary] = []

var _next_projectile_id := 1
var _next_zone_id := 1


# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------

## Called by the battle once per fixed tick for a fighter in `attack` state.
## `move` carries an `ability` Dictionary whose `kind` selects the handler.
func resolve(attacker: Dictionary, move: Dictionary, battle: Dictionary, rng: Rng) -> void:
	# The Rng is part of the fixed seam; this layer stays authored-timing only
	# (TS parity) so identical seeds can never diverge here.
	var _unused_rng: Rng = rng
	if str(attacker.get("state", "")) != "attack":
		return
	var ability_value: Variant = move.get("ability", null)
	if not (ability_value is Dictionary):
		return
	var ability: Dictionary = ability_value
	var kind := str(ability.get("kind", ""))
	var t := int(attacker.get("move_tick", 0))
	var owner_index := int(attacker.get("index", 0))
	var opponent := _target_of(battle, owner_index)

	match kind:
		"beam", "projectile", "bomb":
			_resolve_shot(attacker, move, battle, ability, kind, t, owner_index)
		"teleport":
			_resolve_teleport(attacker, move, battle, ability, t, owner_index, opponent)
		"zone":
			_resolve_zone(attacker, move, battle, ability, t, owner_index, opponent)
		"clone":
			_resolve_clone(attacker, move, battle, ability, t, owner_index, opponent)
		"buff":
			_resolve_buff(attacker, move, battle, ability, t, owner_index)
		"rush", "barrage", "stand":
			_resolve_flurry(attacker, move, battle, ability, kind, t, owner_index)
		"slam", "meteor":
			_resolve_slam(attacker, move, battle, ability, kind, t, owner_index, opponent)
		"counter":
			_resolve_counter(attacker, move, battle, ability, t, owner_index)
		"grab":
			_resolve_grab(attacker, move, battle, ability, t, owner_index)
		"ultimate":
			_resolve_ultimate(attacker, move, battle, t, owner_index)
		_:
			pass


# ---------------------------------------------------------------------------
# Handlers (port of the TS default branch + tuning helpers)
# ---------------------------------------------------------------------------

## Beam (instant travelling hitbox, pierces), projectile (travelling sphere)
## and bomb (slow, large, launches) share one spawn path in TS; keep that.
func _resolve_shot(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, kind: String, t: int, owner_index: int,
) -> void:
	var first_hit := _first_hit(move)
	var lead := _lead(move)
	var trigger := maxi(1, lead)
	var element := _element(ability)
	var color := _ability_color(attacker, ability, "color")
	var accent := _ability_color(attacker, ability, "accent")
	# Retire the muzzle window once this special's shot is in flight. The shot
	# spawns already overlapping the target at touch range, so keeping both
	# would bill one exchange twice (16% muzzle + full shot on the same tick).
	# The check also looks ahead on the spawn tick itself: the battle resolves
	# melee before AbilitySystem spawns, so the payload is not live yet when
	# this frame's muzzle test would run.
	var shot_live := _live_payload(owner_index) or t == trigger
	if _hit_present(first_hit) and t >= int(first_hit.get("start", 0)) and t <= int(first_hit.get("end", 0)) and shot_live:
		_consume_hit(attacker, _hit_id(move, 0))
	if t != trigger:
		return
	var life := _projectile_life(ability, kind)
	var x := float(attacker.get("x", 0.0))
	var y := 1.38
	var z := float(attacker.get("z", 0.0))
	var facing := int(attacker.get("facing", 1))
	_spawn_projectile(battle, {
		"kind": kind,
		"owner": owner_index,
		"x": x + facing * 0.95,
		"y": y,
		"z": z,
		"vx": facing * _projectile_speed(ability, kind),
		"vy": 0.0,
		"vz": 0.0,
		"facing": facing,
		"radius": _projectile_radius(ability, kind),
		"damage": _projectile_damage(move, ability, kind),
		"hitstun": 34 if kind == "bomb" else 26,
		"blockstun": 20 if kind == "bomb" else 14,
		"hitstop": 11 if kind == "bomb" else 8,
		"knockback": Vector3(10.0, 7.0, 0.0) if kind == "bomb" else Vector3(6.0, 2.0, 0.0),
		"launch": kind == "bomb",
		"hit_level": "mid",
		"life_ticks": life,
		"max_life_ticks": life,
		"element": element,
		"color": color,
		"accent": accent,
		"pierce": kind == "beam",
	})
	_emit_vfx({
		"kind": "beam_fire" if kind == "beam" else ("bomb" if kind == "bomb" else "projectile"),
		"x": x + facing * 1.05, "y": y, "z": z,
		"color": color, "scale": 1.7 if kind == "bomb" else 1.2,
		"side": _side_of(owner_index), "element": element,
	})
	_emit_sfx("beam_fire" if kind == "beam" else "void_release", 0.8)
	_shake(battle, 0.5 if kind == "bomb" else 0.25, 10)


## Teleport: invulnerable phase-out window, position snap behind/front of the
## target on the arrival tick, then the authored (delayed) strike windows land
## via the arbiter — `trigger` is `lead - 4` so the swing hits 4 ticks after
## the snap, exactly like TS `rift_step`/`afterimage_feint`.
func _resolve_teleport(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, t: int, owner_index: int, opponent: Dictionary,
) -> void:
	var lead := _lead(move)
	var trigger := maxi(1, lead - 4)
	var element := _element(ability)
	var window_start := maxi(0, trigger - TELEPORT_INVULN_BEFORE)
	var window_end := maxi(window_start, trigger - TELEPORT_INVULN_AFTER_GAP)
	if t == window_start:
		# Hold invulnerability across the whole phase window; the sim's own
		# decay brings it back to 0 right as the snap trades again.
		var held := maxi(int(attacker.get("invuln_ticks", 0)), window_end - window_start + 1)
		attacker["invuln_ticks"] = held
	if t == trigger:
		_teleport_relative(battle, attacker, opponent, true)
		_emit_vfx({
			"kind": "teleport",
			"x": float(attacker.get("x", 0.0)), "y": 1.2, "z": float(attacker.get("z", 0.0)),
			"color": _ability_color(attacker, ability, "color"), "scale": 1.2,
			"side": _side_of(owner_index), "element": element,
		})
		_emit_sfx("teleport", 0.8)


## Zone: a setup special — its payoff is the delayed burst at the opponent's
## feet, not the staging swipe (retired so a cast can never bill both).
func _resolve_zone(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, t: int, owner_index: int, opponent: Dictionary,
) -> void:
	var first_hit := _first_hit(move)
	var trigger := maxi(1, _lead(move))
	var delay := _zone_delay(ability)
	var spawn_tick := maxi(trigger, delay)
	# Retiring the swipe also matters for timing — a landed swipe's hitstop
	# freezes the attacker's own tick counter, which would otherwise delay the
	# burst past its window.
	if _hit_present(first_hit) and t >= int(first_hit.get("start", 0)):
		_consume_hit(attacker, _hit_id(move, 0))
	if t != spawn_tick:
		return
	var interval := int(ability.get("hitInterval", 0))
	var zone_life := int(ability.get("zoneLife", 90)) if interval > 0 else 0
	_spawn_zone(battle, {
		"kind": "collapse",
		"owner": owner_index,
		"x": clampf(float(opponent.get("x", 0.0)), SimConst.Arena.MIN_X, SimConst.Arena.MAX_X),
		"y": 0.05,
		"z": clampf(float(opponent.get("z", 0.0)), ARENA_MIN_Z, ARENA_MAX_Z),
		"radius": _zone_radius(ability),
		"delay_ticks": 6,
		"life_ticks": zone_life,
		"hit_interval": interval,
		"last_hit_tick": 6,
		"damage": _zone_damage(move, ability),
		"hitstun": 26,
		"launch": true,
		"element": _element(ability),
		"color": _ability_color(attacker, ability, "color"),
	})
	_emit_vfx({
		"kind": "zone_open",
		"x": float(opponent.get("x", 0.0)), "y": 0.1, "z": float(opponent.get("z", 0.0)),
		"color": _ability_color(attacker, ability, "color"), "scale": 1.4,
		"side": _side_of(owner_index), "element": _element(ability),
	})
	_emit_sfx("void_zone", 0.8)


## Clone: a decoy projectile (no hit volume) streaks past while the clone's
## strike arrives as a delayed zone on the tick the decoy would land.
func _resolve_clone(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, t: int, owner_index: int, opponent: Dictionary,
) -> void:
	var trigger := maxi(1, _lead(move))
	var element := _element(ability)
	var color := _ability_color(attacker, ability, "color")
	var facing := int(attacker.get("facing", 1))
	if t == trigger:
		var life := _projectile_life(ability, "projectile")
		_spawn_projectile(battle, {
			"kind": "clone",
			"owner": owner_index,
			"x": float(attacker.get("x", 0.0)) - facing * 0.4,
			"y": 1.3,
			"z": float(attacker.get("z", 0.0)),
			"vx": facing * _projectile_speed(ability, "projectile"),
			"vy": 0.0, "vz": 0.0,
			"facing": facing,
			"radius": _projectile_radius(ability, "projectile"),
			"damage": 0.0,
			"hitstun": 0, "blockstun": 0, "hitstop": 0,
			"knockback": Vector3.ZERO, "launch": false, "hit_level": "mid",
			"life_ticks": life, "max_life_ticks": life,
			"element": element, "color": color,
			"accent": _ability_color(attacker, ability, "accent"),
			"pierce": true,
		})
		_emit_vfx({
			"kind": "%s_clone" % element,
			"x": float(attacker.get("x", 0.0)), "y": 1.1, "z": float(attacker.get("z", 0.0)),
			"color": color, "scale": 1.3, "side": _side_of(owner_index),
		})
		_emit_sfx("teleport", 0.5)
	var clone_strike := maxi(trigger, _zone_delay(ability))
	if t == clone_strike:
		_spawn_zone(battle, {
			"kind": "collapse",
			"owner": owner_index,
			"x": clampf(float(attacker.get("x", 0.0)) + facing * 2.4, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X),
			"y": 0.05,
			"z": float(attacker.get("z", 0.0)),
			"radius": _zone_radius(ability),
			"delay_ticks": 4,
			"life_ticks": 0,
			"hit_interval": 0,
			"last_hit_tick": 4,
			"damage": _zone_damage(move, ability),
			"hitstun": 24,
			"launch": false,
			"element": element,
			"color": color,
		})
		_emit_vfx({
			"kind": "%s_clone_strike" % element,
			"x": float(attacker.get("x", 0.0)) + facing * 2.4, "y": 1.1, "z": float(attacker.get("z", 0.0)),
			"color": color, "scale": 1.2, "side": _side_of(owner_index),
		})


## Buff: positive buffs are intentionally small — they must not out-scale a
## special's damage budget (guard recovery + a sliver of meter + brief invuln).
func _resolve_buff(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, t: int, owner_index: int,
) -> void:
	var trigger := maxi(2, _zone_delay(ability))
	if t != trigger:
		return
	var first_hit := _first_hit(move)
	var base_damage := 30.0
	if _hit_present(first_hit):
		base_damage = float(first_hit.get("damage", 30.0))
	var guard_gain := clampi(int(round(base_damage * 0.6)), 10, 40)
	attacker["guard"] = minf(100.0, float(attacker.get("guard", 0.0)) + guard_gain)
	attacker["invuln_ticks"] = maxi(int(attacker.get("invuln_ticks", 0)), 10)
	var seam := _seam(battle, "gain_meter")
	if seam.is_valid():
		seam.call(owner_index, 6)
	else:
		attacker["meter"] = clampf(float(attacker.get("meter", 0.0)) + 6.0, 0.0, 100.0)
	_emit(&"toast", {"text": ("%s RESONANCE" % _element(ability)).to_upper()})
	_emit_vfx({
		"kind": "buff",
		"x": float(attacker.get("x", 0.0)), "y": 1.1, "z": float(attacker.get("z", 0.0)),
		"color": _ability_color(attacker, ability, "color"), "scale": 1.4,
		"side": _side_of(owner_index), "element": _element(ability),
	})
	_emit_sfx("charge_start", 0.6)
	_shake(battle, 0.2, 8)


## Rush / barrage / stand: authored melee windows are resolved by the arbiter;
## this layer only performs the flurry (per-hit swing vfx, afterimages). A
## spectral stand additionally looms as a decoy body and — per the Godot
## contract — delivers a delayed zone strike when one is authored.
func _resolve_flurry(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, kind: String, t: int, owner_index: int,
) -> void:
	var element := _element(ability)
	var color := _ability_color(attacker, ability, "color")
	var is_barrage := kind == "barrage"
	var hits := _move_hits(move)
	for hit_value: Variant in hits:
		if not (hit_value is Dictionary):
			continue
		var hit: Dictionary = hit_value
		if t == int(hit.get("start", -1)):
			_emit_vfx({
				"kind": "%s_%s_hit" % [element, kind],
				"x": float(attacker.get("x", 0.0)) + int(attacker.get("facing", 1)) * 0.8,
				"y": 1.35, "z": float(attacker.get("z", 0.0)),
				"color": color, "scale": 1.0 if is_barrage else 1.2,
				"side": _side_of(owner_index),
			})
			_afterimage(battle, owner_index, 3 if kind == "stand" else 1)
			_emit_sfx("swing_light" if is_barrage else "swing_heavy", 0.55)
	if kind == "stand" and t == 4:
		var life := _projectile_life(ability, "projectile")
		_spawn_projectile(battle, {
			"kind": "stand",
			"owner": owner_index,
			"x": float(attacker.get("x", 0.0)),
			"y": 1.6,
			"z": float(attacker.get("z", 0.0)),
			"vx": 0.0, "vy": 0.0, "vz": 0.0,
			"facing": int(attacker.get("facing", 1)),
			"radius": _zone_radius(ability),
			"damage": 0.0,
			"hitstun": 0, "blockstun": 0, "hitstop": 0,
			"knockback": Vector3.ZERO, "launch": false, "hit_level": "mid",
			"life_ticks": life, "max_life_ticks": life,
			"element": element, "color": color,
			"accent": _ability_color(attacker, ability, "accent"),
			"pierce": true,
		})
	if kind == "stand" and _zone_radius(ability) > 0.0 and t == maxi(4, _zone_delay(ability)):
		# Pose-only stand payoff: the spectral body's strike is a delayed zone
		# in front of the attacker (no authored melee windows needed).
		var facing := int(attacker.get("facing", 1))
		_spawn_zone(battle, {
			"kind": "collapse",
			"owner": owner_index,
			"x": clampf(float(attacker.get("x", 0.0)) + facing * 2.0, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X),
			"y": 0.05,
			"z": float(attacker.get("z", 0.0)),
			"radius": _zone_radius(ability),
			"delay_ticks": 4,
			"life_ticks": 0,
			"hit_interval": 0,
			"last_hit_tick": 4,
			"damage": _zone_damage(move, ability),
			"hitstun": 24,
			"launch": false,
			"element": element,
			"color": color,
		})
		_emit_vfx({
			"kind": "%s_stand_strike" % element,
			"x": float(attacker.get("x", 0.0)) + facing * 2.0, "y": 1.2, "z": float(attacker.get("z", 0.0)),
			"color": color, "scale": 1.3, "side": _side_of(owner_index),
		})
	if t == 8:
		_afterimage(battle, owner_index, 2)


## Slam / meteor: leap arc via vy, land exactly on the first contact frame so
## art and hitbox agree; meteor rains four short-lived shards on the way down.
func _resolve_slam(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, kind: String, t: int, owner_index: int, opponent: Dictionary,
) -> void:
	var element := _element(ability)
	var color := _ability_color(attacker, ability, "color")
	var lead := _lead(move)
	var facing := int(attacker.get("facing", 1))
	if t == 6:
		attacker["vy"] = 15.0
		attacker["y"] = maxf(float(attacker.get("y", 0.0)), 0.05)
		_emit_vfx({
			"kind": "%s_launch" % element,
			"x": float(attacker.get("x", 0.0)), "y": 0.2, "z": float(attacker.get("z", 0.0)),
			"color": color, "scale": 1.4, "side": _side_of(owner_index),
		})
		_emit_sfx("jump_heavy", 0.7)
	if t == lead:
		attacker["y"] = 0.0
		attacker["vy"] = 0.0
		var impact_x := float(attacker.get("x", 0.0)) + facing * 1.2
		_emit_vfx({
			"kind": "%s_ground_impact" % element,
			"x": impact_x, "y": 0.05, "z": float(attacker.get("z", 0.0)),
			"color": color, "scale": 2.2 if kind == "meteor" else 1.7,
			"side": _side_of(owner_index),
		})
		_emit_sfx("slam", 1.0)
		_shake(battle, 1.1 if kind == "meteor" else 0.8, 16)
	if kind == "meteor" and t == maxi(6, lead - 10):
		_spawn_meteor_shards(battle, attacker, ability, color, owner_index, opponent)


## Counter: the barrier flash is ours; the actual counterWindow → punish hit
## lives in the move's hit windows and is resolved by the arbiter.
func _resolve_counter(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, t: int, owner_index: int,
) -> void:
	if t != 2:
		return
	_emit_vfx({
		"kind": "%s_barrier" % _element(ability),
		"x": float(attacker.get("x", 0.0)), "y": 1.1, "z": float(attacker.get("z", 0.0)),
		"color": _ability_color(attacker, ability, "color"), "scale": 1.2,
		"side": _side_of(owner_index),
	})
	_emit_sfx("barrier", 0.6)


## Grab: a two-stage command throw. The throw half is suppressed unless the
## grab connected (it is a separate hit window, so it would whiff free).
func _resolve_grab(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	ability: Dictionary, t: int, owner_index: int,
) -> void:
	var hits := _move_hits(move)
	var grab_hit: Dictionary = hits[0] if hits.size() > 0 else {}
	var throw_hit: Dictionary = hits[1] if hits.size() > 1 else {}
	var trigger := maxi(1, _lead(move))
	var element := _element(ability)
	var color := _ability_color(attacker, ability, "color")
	var facing := int(attacker.get("facing", 1))
	if _hit_present(grab_hit) and _hit_present(throw_hit) and t == int(grab_hit.get("end", -1)) + 1:
		var connected := _has_hit(attacker, _hit_id(move, 0)) or _opponent_in_hitstun(battle, owner_index)
		if not connected:
			_consume_hit(attacker, _hit_id(move, 1))
	if t == trigger:
		_emit_vfx({
			"kind": "%s_grab" % element,
			"x": float(attacker.get("x", 0.0)) + facing * 0.7, "y": 1.2, "z": float(attacker.get("z", 0.0)),
			"color": color, "scale": 1.3, "side": _side_of(owner_index),
		})
	if _hit_present(throw_hit) and t == int(throw_hit.get("start", -1)) and not _has_hit(attacker, _hit_id(move, 1)):
		_emit_vfx({
			"kind": "%s_grab_throw" % element,
			"x": float(attacker.get("x", 0.0)) + facing * 0.9, "y": 0.9, "z": float(attacker.get("z", 0.0)),
			"color": color, "scale": 1.8, "side": _side_of(owner_index),
		})
		_emit_sfx("body_fall", 0.9)
		_shake(battle, 0.7, 14)


## Ultimate: the scripted cinematic is owned by CinematicUltimate; the battle
## seam starts it (W3) so damage is billed exactly once.
func _resolve_ultimate(
	attacker: Dictionary, move: Dictionary, battle: Dictionary,
	t: int, owner_index: int,
) -> void:
	if t != 0:
		return
	var seam := _seam(battle, "start_cinematic")
	if seam.is_valid():
		seam.call(owner_index, move)


# ---------------------------------------------------------------------------
# Per-tick advance (port of updateProjectiles + updateZones)
# ---------------------------------------------------------------------------

## Advance projectiles and zones exactly one fixed tick: integration, arena
## cull, life decay, clash, contact tests, damage through the arbiter seam.
func tick(battle: Dictionary) -> void:
	_advance_projectiles(battle)
	_advance_zones(battle)
	battle["projectiles"] = projectiles
	battle["zones"] = zones


func _advance_projectiles(battle: Dictionary) -> void:
	var keep: Array[Dictionary] = []
	for projectile: Dictionary in projectiles:
		if bool(projectile.get("consumed", false)):
			continue
		projectile["life_ticks"] = int(projectile.get("life_ticks", 0)) - 1
		var px := float(projectile.get("x", 0.0))
		var py := float(projectile.get("y", 0.0))
		var pz := float(projectile.get("z", 0.0))
		# One fixed step at 60 Hz — the TS `vx / 60` per-tick integration.
		px += float(projectile.get("vx", 0.0)) / 60.0
		py += float(projectile.get("vy", 0.0)) / 60.0
		pz += float(projectile.get("vz", 0.0)) / 60.0
		projectile["x"] = px
		projectile["y"] = py
		projectile["z"] = pz
		var trail: Array = projectile.get("trail", [])
		trail.append({"x": px, "y": py, "z": pz})
		if trail.size() > 10:
			trail.remove_at(0)
		if int(projectile.get("life_ticks", 0)) <= 0:
			projectile["consumed"] = true
			continue
		projectile["x"] = clampf(px, SimConst.Arena.MIN_X - 1.5, SimConst.Arena.MAX_X + 1.5)
		if float(projectile["y"]) < -0.25:
			projectile["consumed"] = true
			continue
		if _resolve_projectile_clash(battle, projectile):
			continue
		# Decoy bodies (clone afterimages, spectral stand) carry no hit volume.
		if float(projectile.get("damage", 0.0)) <= 0.0:
			continue
		var target := _target_of(battle, int(projectile.get("owner", 0)))
		var state := str(target.get("state", ""))
		if state == "ko" or state == "cinematic" or bool(target.get("invulnerable", false)):
			continue
		if Geometry.sphere_touches_fighter(
			float(projectile["x"]), float(projectile["y"]), float(projectile["z"]),
			float(projectile.get("radius", 0.4)), target,
		):
			var spec := _spec_for(projectile)
			_apply_external_hit(
				battle, int(projectile.get("owner", 0)), spec,
				float(projectile["x"]), float(projectile["y"]), float(projectile["z"]),
				float(projectile.get("radius", 0.4)), false,
			)
			projectile["consumed"] = true
			_emit_vfx({
				"kind": "projectile_hit",
				"x": float(projectile["x"]), "y": float(projectile["y"]), "z": float(projectile["z"]),
				"color": str(projectile.get("color", DEFAULT_ENERGY_COLOR)), "scale": 1.2,
				"element": str(projectile.get("element", "energy")),
			})
	for projectile: Dictionary in projectiles:
		if not bool(projectile.get("consumed", false)):
			keep.append(projectile)
	projectiles = keep


func _resolve_projectile_clash(battle: Dictionary, projectile: Dictionary) -> bool:
	var pid := int(projectile.get("id", 0))
	for other: Dictionary in projectiles:
		if int(other.get("id", 0)) <= pid or bool(other.get("consumed", false)):
			continue
		if int(other.get("owner", -1)) == int(projectile.get("owner", -2)):
			continue
		var dx := float(other.get("x", 0.0)) - float(projectile.get("x", 0.0))
		var dy := float(other.get("y", 0.0)) - float(projectile.get("y", 0.0))
		var dz := float(other.get("z", 0.0)) - float(projectile.get("z", 0.0))
		var rr := float(other.get("radius", 0.4)) + float(projectile.get("radius", 0.4))
		if dx * dx + dy * dy + dz * dz < rr * rr:
			projectile["consumed"] = true
			other["consumed"] = true
			_emit_vfx({
				"kind": "clash",
				"x": (float(other.get("x", 0.0)) + float(projectile.get("x", 0.0))) * 0.5,
				"y": (float(other.get("y", 0.0)) + float(projectile.get("y", 0.0))) * 0.5,
				"z": 0.0, "color": "#ffffff", "scale": 1.4,
			})
			_emit_sfx("clash", 0.8)
			_add_hitstop(battle, 3)
			return true
	return false


func _advance_zones(battle: Dictionary) -> void:
	var keep: Array[Dictionary] = []
	for zone: Dictionary in zones:
		if bool(zone.get("exploded", false)):
			if not _advance_burst(zone, battle):
				continue
			keep.append(zone)
			continue
		zone["age"] = int(zone.get("age", 0)) + 1
		var target := _target_of(battle, int(zone.get("owner", 0)))
		var target_alive := str(target.get("state", "")) != "cinematic" and str(target.get("state", "")) != "ko"
		var delay := int(zone.get("delay_ticks", 0))
		if int(zone["age"]) < delay and target_alive:
			# Collapse gravity: drag the target toward the ring while it winds up.
			var dx := float(zone.get("x", 0.0)) - float(target.get("x", 0.0))
			var dz := float(zone.get("z", 0.0)) - float(target.get("z", 0.0))
			var dist := sqrt(dx * dx + dz * dz)
			if dist > 0.1 and dist < float(zone.get("radius", 1.6)) * 1.6:
				var pull := 0.025
				target["x"] = clampf(float(target.get("x", 0.0)) + (dx / dist) * pull, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
				target["z"] = clampf(float(target.get("z", 0.0)) + (dz / dist) * pull, ARENA_MIN_Z, ARENA_MAX_Z)
		if int(zone["age"]) >= delay:
			_burst_zone(battle, zone, target, target_alive)
		keep.append(zone)
	zones = keep


## Post-burst zone bookkeeping: afterglow decay or periodic tick damage.
## Returns false when the zone should retire.
func _advance_burst(zone: Dictionary, battle: Dictionary) -> bool:
	var interval := int(zone.get("hit_interval", 0))
	var life_left := int(zone.get("life_ticks", 0))
	if interval > 0 and life_left > 0:
		# Periodic zones keep living — and aging — so re-hits stay spaced by
		# `hit_interval` even though the burst already went off.
		zone["age"] = int(zone.get("age", 0)) + 1
		zone["life_ticks"] = life_left - 1
		if int(zone.get("age", 0)) - int(zone.get("last_hit_tick", 0)) >= interval:
			zone["last_hit_tick"] = int(zone["age"])
			_rehit_zone(battle, zone)
		return int(zone["life_ticks"]) > 0
	# Keep the burst art alive a few ticks even while hitstop freezes the world
	# (the retirement must not depend on age or the zone leaks on a clean hit).
	zone["burst_ticks"] = int(zone.get("burst_ticks", 4)) - 1
	return int(zone["burst_ticks"]) > 0


func _burst_zone(battle: Dictionary, zone: Dictionary, target: Dictionary, target_alive: bool) -> void:
	zone["exploded"] = true
	zone["burst_ticks"] = 4
	zone["last_hit_tick"] = int(zone.get("age", 0))
	var radius := float(zone.get("radius", 1.6))
	_emit_vfx({
		"kind": "burst",
		"x": float(zone.get("x", 0.0)), "y": 0.2, "z": float(zone.get("z", 0.0)),
		"color": str(zone.get("color", DEFAULT_ENERGY_COLOR)),
		"scale": clampf(radius * 0.85, 0.9, 2.4),
		"element": str(zone.get("element", "energy")),
	})
	_emit_sfx("void_burst", 1.0)
	_shake(battle, clampf(radius * 0.35, 0.3, 0.9), 12)
	if not target_alive or bool(target.get("invulnerable", false)):
		return
	if not _zone_touches_target(zone, target):
		return
	_apply_external_hit(
		battle, int(zone.get("owner", 0)),
		{
			"damage": float(zone.get("damage", 72.0)),
			"hitstun": int(zone.get("hitstun", 30)),
			"blockstun": 16,
			"hitstop": 9,
			"knockback": Vector3(1.5, 10.0 if bool(zone.get("launch", true)) else 3.0, 0.0),
			"launch": bool(zone.get("launch", true)),
			"hit_level": "mid",
			"impact": "void",
			"chip": 0.15,
			"guard_damage": 18,
		},
		float(zone.get("x", 0.0)), 0.8, float(zone.get("z", 0.0)), radius * 0.5, false,
	)


## Periodic zones re-apply a share of their damage every `hit_interval` ticks.
func _rehit_zone(battle: Dictionary, zone: Dictionary) -> void:
	var target := _target_of(battle, int(zone.get("owner", 0)))
	var state := str(target.get("state", ""))
	if state == "ko" or state == "cinematic" or bool(target.get("invulnerable", false)):
		return
	if not _zone_touches_target(zone, target):
		return
	_emit_vfx({
		"kind": "burst",
		"x": float(zone.get("x", 0.0)), "y": 0.2, "z": float(zone.get("z", 0.0)),
		"color": str(zone.get("color", DEFAULT_ENERGY_COLOR)),
		"scale": clampf(float(zone.get("radius", 1.6)) * 0.6, 0.7, 1.8),
		"element": str(zone.get("element", "energy")),
	})
	_emit_sfx("void_burst", 0.6)
	_apply_external_hit(
		battle, int(zone.get("owner", 0)),
		{
			"damage": maxf(6.0, roundf(float(zone.get("damage", 72.0)) * 0.25)),
			"hitstun": 12,
			"blockstun": 8,
			"hitstop": 4,
			"knockback": Vector3(1.0, 2.0, 0.0),
			"launch": false,
			"hit_level": "mid",
			"impact": "void",
			"chip": 0.12,
			"guard_damage": 6,
		},
		float(zone.get("x", 0.0)), 0.8, float(zone.get("z", 0.0)), float(zone.get("radius", 1.6)) * 0.5, false,
	)


## Ground bursts are judged by horizontal overlap, not by a sphere centred at
## foot height: a tall body must still get clipped when the burst ring reaches
## it. Damage still flows through the seam, which re-checks contact.
func _zone_touches_target(zone: Dictionary, target: Dictionary) -> bool:
	if absf(float(target.get("y", 0.0))) > 2.4:
		return false
	var dx := float(target.get("x", 0.0)) - float(zone.get("x", 0.0))
	var dz := float(target.get("z", 0.0)) - float(zone.get("z", 0.0))
	return sqrt(dx * dx + dz * dz) <= float(zone.get("radius", 1.6)) + 0.4


func _spawn_meteor_shards(
	battle: Dictionary,
	attacker: Dictionary, ability: Dictionary, color: String,
	owner_index: int, opponent: Dictionary,
) -> void:
	var radius := 0.5
	if not _is_beam_like(ability):
		radius = clampf(float(ability.get("radius", 0.5)) * 0.35, 0.3, 0.7)
	else:
		radius = 0.4
	var base_x := clampf(
		(float(attacker.get("x", 0.0)) + float(opponent.get("x", 0.0))) * 0.5,
		SimConst.Arena.MIN_X, SimConst.Arena.MAX_X,
	)
	var spread: Array[float] = [-1.2, -0.4, 0.4, 1.2]
	var shard_damage := maxi(6, int(round(float(ability.get("damage", 120.0)) * 0.08)))
	for offset: float in spread:
		_spawn_projectile(battle, {
			"kind": "meteor",
			"owner": owner_index,
			"x": clampf(base_x + offset, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X),
			"y": 5.2,
			"z": 0.0,
			"vx": 0.0, "vy": -22.0, "vz": 0.0,
			"facing": int(attacker.get("facing", 1)),
			"radius": radius,
			"damage": shard_damage,
			"hitstun": 14, "blockstun": 8, "hitstop": 4,
			"knockback": Vector3(1.5, 2.0, 0.0), "launch": false, "hit_level": "overhead",
			"life_ticks": 20, "max_life_ticks": 20,
			"element": _element(ability), "color": color,
			"accent": _ability_color(attacker, ability, "accent"),
			"pierce": false,
		})
	_emit_vfx({
		"kind": "meteor",
		"x": base_x, "y": 4.0, "z": 0.0,
		"color": color, "scale": 1.6, "side": _side_of(owner_index),
	})


# ---------------------------------------------------------------------------
# Spawn helpers
# ---------------------------------------------------------------------------

func _spawn_projectile(battle: Dictionary, spec: Dictionary) -> void:
	spec["id"] = _next_projectile_id
	_next_projectile_id += 1
	spec["trail"] = spec.get("trail", [])
	spec["consumed"] = false
	spec["hit_level"] = str(spec.get("hit_level", "mid"))
	spec["knockback"] = spec.get("knockback", Vector3.ZERO)
	projectiles.append(spec)
	battle["projectiles"] = projectiles
	# The generic spawn flash (TS Battle.spawnProjectile) so consumers can key
	# on one kind for every airborne body.
	_emit_vfx({
		"kind": "projectile",
		"x": float(spec.get("x", 0.0)), "y": float(spec.get("y", 0.0)), "z": float(spec.get("z", 0.0)),
		"color": str(spec.get("color", DEFAULT_ENERGY_COLOR)),
		"scale": 1.7 if str(spec.get("kind", "")) == "bomb" else 1.1,
		"element": str(spec.get("element", "energy")),
	})


func _spawn_zone(battle: Dictionary, spec: Dictionary) -> void:
	spec["id"] = _next_zone_id
	_next_zone_id += 1
	spec["age"] = int(spec.get("age", 0))
	spec["exploded"] = false
	spec["burst_ticks"] = int(spec.get("burst_ticks", 4))
	zones.append(spec)
	battle["zones"] = zones


# ---------------------------------------------------------------------------
# Teleport / buff support (TS private helpers)
# ---------------------------------------------------------------------------

## Land the attacker at the opponent's far side (or the near side when
## `cross_up` is false) and face the target. Positions are clamped to the arena
## and, if the wall leaves no room behind the opponent, the attacker lands on
## whichever side has space instead of inside the wall.
func _teleport_relative(battle: Dictionary, attacker: Dictionary, opponent: Dictionary, cross_up: bool) -> void:
	var fighter_x := float(attacker.get("x", 0.0))
	var opponent_x := float(opponent.get("x", 0.0))
	var dir := 1.0 if opponent_x >= fighter_x else -1.0
	var behind_x := opponent_x + dir * TELEPORT_LANDING_GAP
	var front_x := opponent_x - dir * TELEPORT_LANDING_GAP
	var want_x := behind_x if cross_up else front_x
	var target_x := clampf(want_x, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	# Hitting the wall shoves the landing point on top of the target; fall back
	# to the open side so the arrival is never inside the opponent's body.
	var clamped_away := absf(target_x - want_x) > 0.01
	if clamped_away and absf(target_x - opponent_x) < TELEPORT_MIN_GAP:
		var alternate := clampf(front_x if cross_up else behind_x, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
		if absf(alternate - opponent_x) > absf(target_x - opponent_x):
			target_x = alternate
	# Last resort: step off the opponent's centre along whichever side has room.
	if absf(target_x - opponent_x) < TELEPORT_MIN_GAP:
		var prefer_right := target_x >= opponent_x
		var right := clampf(opponent_x + TELEPORT_MIN_GAP, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
		var left := clampf(opponent_x - TELEPORT_MIN_GAP, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
		var right_room := absf(right - opponent_x)
		var left_room := absf(left - opponent_x)
		target_x = (right if right_room >= left_room else left) if prefer_right else (left if left_room > right_room else right)
	var facing := -1 if target_x >= opponent_x else 1
	var seam := _seam(battle, "teleport_fighter")
	if seam.is_valid():
		seam.call(int(attacker.get("index", 0)), target_x, facing, cross_up)
		return
	# Local fallback: the snap itself.
	attacker["x"] = clampf(target_x, SimConst.Arena.MIN_X, SimConst.Arena.MAX_X)
	attacker["prev_x"] = fighter_x
	attacker["facing"] = facing
	attacker["vx"] = 0.0
	_emit_vfx({
		"kind": "teleport",
		"x": float(attacker["x"]), "y": 1.1, "z": float(attacker.get("z", 0.0)),
		"color": _energy_color(attacker), "scale": 1.0, "side": _side_of(int(attacker.get("index", 0))),
	})


func _opponent_in_hitstun(battle: Dictionary, owner_index: int) -> bool:
	var opponent := _target_of(battle, owner_index)
	var state := str(opponent.get("state", ""))
	return state == "hitstun" or state == "launched" or state == "knockdown"


## True while a damaging projectile owned by `owner` is still airborne.
func _live_payload(owner_index: int) -> bool:
	for projectile: Dictionary in projectiles:
		if int(projectile.get("owner", -1)) == owner_index and not bool(projectile.get("consumed", false)) and float(projectile.get("damage", 0.0)) > 0.0:
			return true
	return false


func _spec_for(projectile: Dictionary) -> Dictionary:
	var kind := str(projectile.get("kind", "generic"))
	if kind == "solar_lance":
		return SOLAR_HIT.duplicate()
	if kind == "void_pulse":
		return VOID_HIT.duplicate()
	var launch := bool(projectile.get("launch", false))
	return {
		"damage": float(projectile.get("damage", 0.0)),
		"hitstun": int(projectile.get("hitstun", 20)),
		"blockstun": int(projectile.get("blockstun", 12)),
		"hitstop": int(projectile.get("hitstop", 6)),
		"knockback": projectile.get("knockback", Vector3.ZERO),
		"launch": launch,
		"hit_level": str(projectile.get("hit_level", "mid")),
		"impact": "heavy" if launch else "energy",
		"chip": 0.18,
		"guard_damage": 16,
	}


# ---------------------------------------------------------------------------
# Arbiter seam + fallbacks
# ---------------------------------------------------------------------------

func _seam(battle: Dictionary, key: String) -> Callable:
	if battle.has(key):
		var flat: Variant = battle[key]
		if flat is Callable:
			return flat
	var arbiter: Variant = battle.get("arbiter", null)
	if arbiter is Dictionary:
		var value: Variant = (arbiter as Dictionary).get(key, null)
		if value is Callable:
			return value
	return Callable()


func _apply_external_hit(
	battle: Dictionary, attacker_index: int, spec: Dictionary,
	x: float, y: float, z: float, radius: float, cinematic: bool,
) -> void:
	var seam := _seam(battle, "apply_external_hit")
	if seam.is_valid():
		seam.call(attacker_index, spec, x, y, z, radius, cinematic)
		return
	_apply_external_hit_local(battle, attacker_index, spec, x, y, z, radius, cinematic)


## Fallback resolution when W3's arbiter is not wired (headless tests, boot
## order). Mirrors Battle.applyExternalHit: KO/cinematic immunity, contact
## re-check, then a plain unblocked hit on the fighter dicts.
func _apply_external_hit_local(
	battle: Dictionary, attacker_index: int, spec: Dictionary,
	x: float, y: float, z: float, radius: float, cinematic: bool,
) -> void:
	var fighters := _fighters(battle)
	if fighters.size() < 2:
		return
	var defender: Dictionary = fighters[1 - attacker_index] if fighters[1 - attacker_index] is Dictionary else {}
	var state := str(defender.get("state", ""))
	if state == "ko" or state == "cinematic":
		return
	if not cinematic and not Geometry.sphere_touches_fighter(x, y, z, radius, defender):
		return
	var attacker: Dictionary = fighters[attacker_index] if fighters.size() > attacker_index and fighters[attacker_index] is Dictionary else {}
	var damage := float(spec.get("damage", 0.0))
	defender["health"] = maxf(0.0, float(defender.get("health", 0.0)) - damage)
	var launch := bool(spec.get("launch", false))
	defender["state"] = "launched" if launch else "hitstun"
	defender["state_age"] = 0
	defender["hitstun_ticks"] = int(spec.get("hitstun", 12))
	var kb: Vector3 = spec.get("knockback", Vector3.ZERO)
	var facing := float(attacker.get("facing", 1.0)) if not attacker.is_empty() else (1.0 if float(defender.get("x", 0.0)) < x else -1.0)
	defender["vx"] = float(kb.x) * facing
	if launch:
		defender["y"] = maxf(float(defender.get("y", 0.0)), 0.2)
		defender["vy"] = maxf(float(kb.y), 4.0)
		defender["grounded"] = false
	_emit(&"hit", {
		"attackerId": str(attacker.get("definition", {}).get("id", "fighter%d" % attacker_index)),
		"defenderId": str(defender.get("definition", {}).get("id", "fighter%d" % (1 - attacker_index))),
		"damage": damage,
		"rawDamage": damage,
		"point": {"x": x, "y": y, "z": z},
		"guard": false,
		"parry": false,
		"critical": false,
		"combo": 0,
		"impact": str(spec.get("impact", "energy")),
		"attackerSide": _side_of(attacker_index),
		"facing": int(facing),
	})


func _shake(battle: Dictionary, strength: float, ticks: int) -> void:
	var seam := _seam(battle, "shake")
	if seam.is_valid():
		seam.call(strength, ticks)
		return
	_emit(&"shake", {"strength": strength, "ticks": ticks})


func _afterimage(battle: Dictionary, index: int, count: int) -> void:
	var seam := _seam(battle, "afterimage")
	if seam.is_valid():
		seam.call(index, count)
		return
	var fighters := _fighters(battle)
	if index < 0 or index >= fighters.size():
		return
	var fighter: Dictionary = fighters[index]
	_emit(&"vfx", {
		"kind": "afterimage",
		"x": float(fighter.get("x", 0.0)),
		"y": float(fighter.get("y", 0.0)),
		"z": float(fighter.get("z", 0.0)),
		"color": _energy_color(fighter),
		"scale": count,
		"side": _side_of(index),
	})


func _add_hitstop(battle: Dictionary, ticks: int) -> void:
	var seam := _seam(battle, "add_hitstop")
	if seam.is_valid():
		seam.call(ticks)
		return
	battle["hitstop_ticks"] = maxi(int(battle.get("hitstop_ticks", 0)), ticks)


# ---------------------------------------------------------------------------
# Event bus (autoload `SvcEvents`, discovered defensively for headless runs)
# ---------------------------------------------------------------------------

func _emit(event_name: StringName, payload: Dictionary) -> void:
	var bus := _bus()
	if bus != null:
		bus.call("emit_event", event_name, payload)


func _emit_vfx(opts: Dictionary) -> void:
	# Mirrors Battle.emitVfx's payload shape (TS camelCase keys).
	_emit(&"vfx", opts)


func _emit_sfx(id: String, volume: float = 0.7) -> void:
	_emit(&"sfx", {"id": id, "volume": volume, "pitch": 1.0})


static func _bus() -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		var root := (loop as SceneTree).root
		if root != null and root.has_node("SvcEvents"):
			return root.get_node("SvcEvents") as Node
	return null


# ---------------------------------------------------------------------------
# Data access / tuning (ports of the TS pure functions)
# ---------------------------------------------------------------------------

static func _fighters(battle: Dictionary) -> Array:
	var value: Variant = battle.get("fighters", [])
	if value is Array:
		return value
	return []


static func _target_of(battle: Dictionary, owner_index: int) -> Dictionary:
	var fighters := _fighters(battle)
	if fighters.size() < 2:
		return {}
	var value: Variant = fighters[1 - owner_index] if owner_index == 0 else fighters[0]
	return value if value is Dictionary else {}


static func _side_of(index: int) -> String:
	return "left" if index == 0 else "right"


static func _move_hits(move: Dictionary) -> Array:
	var value: Variant = move.get("hits", [])
	return value if value is Array else []


static func _first_hit(move: Dictionary) -> Dictionary:
	var hits := _move_hits(move)
	if hits.is_empty():
		return {}
	var value: Variant = hits[0]
	return value if value is Dictionary else {}


static func _hit_present(hit: Dictionary) -> bool:
	return not hit.is_empty()


## First contact frame: the authored hit window's start, else the JSON
## `startup` field, else the TS default of 20.
static func _lead(move: Dictionary) -> int:
	var first_hit := _first_hit(move)
	if _hit_present(first_hit):
		return int(first_hit.get("start", 20))
	return maxi(1, int(move.get("startup", 20)))


static func _hit_id(move: Dictionary, index: int) -> String:
	return "%s#%d" % [str(move.get("id", "move")), index]


static func _consume_hit(fighter: Dictionary, hit_id: String) -> void:
	var used: Variant = fighter.get("used_hits", null)
	if used is Dictionary:
		used[hit_id] = true
	elif used is Array:
		(used as Array).append(hit_id)
	else:
		fighter["used_hits"] = {hit_id: true}


static func _has_hit(fighter: Dictionary, hit_id: String) -> bool:
	var used: Variant = fighter.get("used_hits", null)
	if used is Dictionary:
		return (used as Dictionary).has(hit_id)
	if used is Array:
		return (used as Array).has(hit_id)
	return false


static func _finite(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		return is_finite(value)
	return false


static func _is_beam_like(ability: Dictionary) -> bool:
	return str(ability.get("kind", "")) == "beam" or str(ability.get("element", "")) == "blade"


static func _projectile_radius(ability: Dictionary, kind: String) -> float:
	# Roster specs occasionally carry authoring values meant for a different
	# field (e.g. a huge "radius" on a time-stop effect). These bounds keep the
	# shared layer from spawning oversized hit volumes while still honouring
	# deliberate per-fighter tuning.
	var fallback := 0.4
	if kind == "bomb":
		fallback = 0.62
	elif _is_beam_like(ability):
		fallback = 0.36
	var beam_clamp := 1.6 if not _is_beam_like(ability) else 1.0
	var authored := float(ability.get("radius", 0.0))
	var value := authored if _finite(ability.get("radius", null)) and authored > 0.0 else fallback
	return clampf(value, 0.2, beam_clamp)


static func _projectile_speed(ability: Dictionary, kind: String) -> float:
	var fallback := 24.0
	if kind == "bomb":
		fallback = 9.0
	elif kind == "projectile":
		fallback = 14.0
	var authored := float(ability.get("speed", 0.0))
	var value := authored if _finite(ability.get("speed", null)) and authored > 0.0 else fallback
	return clampf(value, 4.0, 40.0)


static func _projectile_life(ability: Dictionary, kind: String) -> int:
	var fallback := 34
	if kind == "bomb":
		fallback = 72
	var authored := float(ability.get("projectileLife", 0.0))
	var value := authored if _finite(ability.get("projectileLife", null)) and authored > 0.0 else float(fallback)
	return maxi(MIN_PROJECTILE_LIFE, int(round(value)))


static func _zone_radius(ability: Dictionary) -> float:
	var authored := float(ability.get("zoneRadius", 0.0))
	var value := authored if _finite(ability.get("zoneRadius", null)) and authored > 0.0 else 1.6
	return clampf(value, 0.8, 3.4)


static func _zone_delay(ability: Dictionary) -> int:
	var authored := float(ability.get("zoneDelay", 0.0))
	var value := authored if _finite(ability.get("zoneDelay", null)) and authored > 0.0 else 28.0
	return clampi(int(round(value)), 6, 90)


## Projectile damage keeps enough per-hit punch to read as a heavy special.
static func _projectile_damage(move: Dictionary, ability: Dictionary, kind: String) -> int:
	var first_hit := _first_hit(move)
	var base := 60.0
	if _hit_present(first_hit):
		base = float(first_hit.get("damage", 60.0))
	var fallback := int(round(base * 1.5))
	var authored := float(ability.get("damage", 0.0))
	var value := authored if _finite(ability.get("damage", null)) and authored > 0.0 else float(fallback)
	var minimum := 40
	if kind == "bomb":
		minimum = 60
	return clampi(int(round(value)), minimum, 320)


## Zone bursts carry most of the special's damage; the staging swipe is retired.
static func _zone_damage(move: Dictionary, ability: Dictionary) -> int:
	var first_hit := _first_hit(move)
	var base := 60.0
	if _hit_present(first_hit):
		base = float(first_hit.get("damage", 60.0))
	var authored := float(ability.get("damage", 0.0))
	var value := authored if _finite(ability.get("damage", null)) and authored > 0.0 else base
	return clampi(int(round(value * 0.8)), 24, 260)


static func _element(ability: Dictionary) -> String:
	var element := str(ability.get("element", "energy"))
	return element if element.length() > 0 else "energy"


static func _ability_color(fighter: Dictionary, ability: Dictionary, key: String) -> String:
	var authored := str(ability.get(key, ""))
	if authored.length() > 0:
		return authored
	if key == "accent":
		return _accent_color(fighter)
	return _energy_color(fighter)


static func _style_of(fighter: Dictionary) -> Dictionary:
	# Fighter dicts carry either definition.style (TS shape) or definition.style
	# .palette (fighter-JSON shape); accept both plus a flat style key.
	var value: Variant = fighter.get("definition", null)
	if value is Dictionary:
		var def: Dictionary = value
		var style_value: Variant = def.get("style", null)
		if style_value is Dictionary:
			return style_value
	var style_value: Variant = fighter.get("style", null)
	return style_value if style_value is Dictionary else {}


static func _energy_color(fighter: Dictionary) -> String:
	var style := _style_of(fighter)
	var energy := str(style.get("energy", ""))
	if energy.length() > 0:
		return energy
	var palette_value: Variant = style.get("palette", null)
	if palette_value is Dictionary:
		var palette_energy := str((palette_value as Dictionary).get("energy", ""))
		if palette_energy.length() > 0:
			return palette_energy
	var direct := str(fighter.get("energy_color", ""))
	if direct.length() > 0:
		return direct
	return DEFAULT_ENERGY_COLOR


static func _accent_color(fighter: Dictionary) -> String:
	var style := _style_of(fighter)
	var accent := str(style.get("accent", ""))
	if accent.length() > 0:
		return accent
	var palette_value: Variant = style.get("palette", null)
	if palette_value is Dictionary:
		var palette_accent := str((palette_value as Dictionary).get("accent", ""))
		if palette_accent.length() > 0:
			return palette_accent
	var direct := str(fighter.get("accent_color", ""))
	if direct.length() > 0:
		return direct
	return DEFAULT_ACCENT_COLOR
