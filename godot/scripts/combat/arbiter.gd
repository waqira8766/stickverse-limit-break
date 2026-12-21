class_name CombatArbiter
extends RefCounted
## Deterministic combat arbiter — port of the damage pipeline in
## src/combat/Battle.ts (resolveMeleeHits → normalizeMelee → resolveHit →
## resolveCounter) plus the pure math in src/combat/geometry.ts.
##
## Pure by design: nothing here writes fighter state. Each call returns a result
## Dictionary that battle.gd applies, so the same arithmetic feeds replays, the
## debug API and battle_test.gd. The TS version reads MoveDef / AttackWindow /
## FighterSim objects; this port duck-types them (Dictionary or Object) because
## the move loader (W2) and FighterSim (W4) land in parallel — see _field().
##
## Determinism: combat resolution never branches on Rng. The `rng` parameter
## exists for API symmetry with the tick systems and is intentionally unused
## (AGENTS.md: simulation must not depend on random draws).
##
## Result keys (always present):
##   hit, blocked, parried, countered, counter, damage, hitstop_ticks,
##   hitstun_ticks, blockstun_ticks, guard_damage, knockback (Vector2), launch,
##   knockdown
## Extra keys consumers use:
##   raw_damage, scaled_damage, event_damage, chip_damage, guard_broken,
##   impact, hit_level, point (Vector3), knockback_z, meter_attacker,
##   meter_defender, attacker_stun_ticks, attacker_stun_kind,
##   attacker_health_loss, defender_invuln_ticks, defender_guard_gain,
##   defender_parry_cooldown, counter_used, combo_timer, hit_id, move_id.

## Tuning mirrored from FIGHT in src/core/constants.ts. SimConst owns the shared
## subset; these are the arbitration-only values (kept here so the arbiter has a
## single source of truth without editing core/).
class Tuning:
	## Exact TS table (FIGHT.comboScaling): index = combo hits already landed.
	const COMBO_SCALING := [
		1.0, 0.94, 0.88, 0.82, 0.77, 0.72, 0.68, 0.64, 0.6, 0.56,
		0.52, 0.49, 0.46, 0.43, 0.4, 0.38, 0.36, 0.34, 0.32, 0.3,
	]
	const CHIP_RATIO := 0.12
	const METER_ON_HIT := 5.0
	const METER_ON_BLOCK := 2.2
	const METER_ON_TAKE_HIT := 3.0
	const METER_ON_PARRY := 16.0
	const METER_MAX := 100.0
	const GUARD_METER_MAX := 100.0
	## Counter-hit (defender mid-attack/charge/dash) tuning from Battle.ts.
	const COUNTER_HIT_MULTIPLIER := 1.08
	const COUNTER_HIT_HITSTUN := 4
	const COUNTER_HIT_HITSTOP := 3
	## Blocked hits freeze for 55 % of the raw hitstop (Battle.ts resolveHit).
	const BLOCK_HITSTOP_SCALE := 0.55
	## Parry stuns the attacker for 30; the reflect counter for 38.
	const PARRY_ATTACKER_STUN := 30
	const COUNTER_ATTACKER_STUN := 38
	const COUNTER_REFLECT_DAMAGE := 52
	const COUNTER_REFLECT_METER := 10.0
	const TRANSFORMED_GUARD_MULT := 0.8
	const PARRY_INVULN_TICKS := 12
	const PARRY_GUARD_GAIN := 8.0
	const COUNTER_INVULN_TICKS := 18

## Hurtbox tables (geometry.ts) — y is fighter-local height, capsule per box.
const STANDING_HURTBOXES := [
	{"y": 1.49, "radius": 0.25, "half_height": 0.15},
	{"y": 1.14, "radius": 0.29, "half_height": 0.28},
	{"y": 0.55, "radius": 0.24, "half_height": 0.36},
]
const CROUCHING_HURTBOXES := [
	{"y": 1.12, "radius": 0.24, "half_height": 0.14},
	{"y": 0.76, "radius": 0.3, "half_height": 0.28},
	{"y": 0.34, "radius": 0.27, "half_height": 0.24},
]
const KNOCKDOWN_HURTBOXES := [
	{"y": 0.32, "radius": 0.29, "half_height": 0.22},
	{"x": 0.45, "y": 0.26, "radius": 0.22, "half_height": 0.18},
]


# ---------------------------------------------------------------------------
# Duck-typed field access (MoveDef objects, exported JSON dicts, sim state)
# ---------------------------------------------------------------------------

static func _field(source: Variant, names: Array, fallback: Variant = null) -> Variant:
	if source == null:
		return fallback
	if source is Dictionary:
		var dict: Dictionary = source
		for name in names:
			if dict.has(name):
				return dict[name]
		return fallback
	if source is Object:
		# W2's MoveDef exposes get_* accessors instead of public properties, so
		# the object path checks properties and then getter methods.
		var obj: Object = source
		for name in names:
			var key := str(name)
			var value: Variant = obj.get(key)
			if value != null:
				return value
			var getter := "get_" + key
			if obj.has_method(getter):
				var via_getter: Variant = obj.call(getter)
				if via_getter != null:
					return via_getter
	return fallback


static func _num(source: Variant, names: Array, fallback: float = 0.0) -> float:
	return float(_field(source, names, fallback))


static func _int_value(source: Variant, names: Array, fallback: int = 0) -> int:
	return int(_field(source, names, fallback))


static func _bool_value(source: Variant, names: Array, fallback: bool = false) -> bool:
	return bool(_field(source, names, fallback))


static func _str_value(source: Variant, names: Array, fallback: String = "") -> String:
	return str(_field(source, names, fallback))


## Accepts Vector3, Vector2, [x, y, z] arrays and {x, y, z} dicts.
static func vec3_of(source: Variant, names: Array, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	var raw: Variant = _field(source, names, null)
	if raw is Vector3:
		return raw
	if raw is Vector2:
		var v2: Vector2 = raw
		return Vector3(v2.x, v2.y, 0.0)
	if raw is Array:
		var arr: Array = raw
		if arr.size() >= 2:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]) if arr.size() > 2 else 0.0)
	if raw is Dictionary:
		var dict: Dictionary = raw
		return Vector3(float(dict.get("x", 0.0)), float(dict.get("y", 0.0)), float(dict.get("z", 0.0)))
	return fallback


# ---------------------------------------------------------------------------
# Move / hit window access
# ---------------------------------------------------------------------------

static func move_id(move: Variant) -> String:
	return _str_value(move, ["id", "move_id"], "")


static func move_kind(move: Variant) -> String:
	# MoveDef exposes get_kind() (enum) + get_kind_name() (StringName).
	if move is Object and (move as Object).has_method("get_kind_name"):
		var named: Variant = (move as Object).call("get_kind_name")
		if str(named) != "":
			return str(named)
	return _str_value(move, ["kind", "move_kind"], "normal")


## Total move length in ticks (MoveDef.duration; 1 for flat-schema moves).
static func move_duration(move: Variant) -> int:
	return maxi(1, _int_value(move, ["duration"], 1))


static func hit_id(hit: Variant) -> String:
	var explicit_value := _str_value(hit, ["id", "hit_id"], "")
	if explicit_value != "":
		return explicit_value
	return "%s:%d" % [move_id(hit), _int_value(hit, ["start"], 0)]


static func hit_level(hit: Variant) -> String:
	return _str_value(hit, ["hit_level", "hitLevel"], "mid")


static func hit_offset(hit: Variant) -> Vector3:
	var offset := vec3_of(hit, ["offset", "hit_offset"], Vector3.ZERO)
	if offset != Vector3.ZERO:
		return offset
	# Flattened JSON schema (W5 export) fallback.
	return Vector3(
		_num(hit, ["offset_x", "hitOffsetX", "hit_offset_x"], 0.8),
		_num(hit, ["offset_y", "hitOffsetY", "hit_offset_y"], 1.1),
		_num(hit, ["offset_z", "hitOffsetZ", "hit_offset_z"], 0.0),
	)


## Returns the move's AttackWindow list, synthesizing one window from the flat
## JSON schema when `hits` is absent (loader parity, see CONTRACTS schema).
static func hits_of(move: Variant) -> Array:
	if move == null:
		return []
	var hits: Variant = _field(move, ["hits", "windows"], null)
	if hits is Array and (hits as Array).size() > 0:
		return hits
	var startup := _int_value(move, ["startup"], 0)
	var active := maxi(1, _int_value(move, ["active"], 1))
	var window := {
		"id": "%s_h0" % move_id(move),
		"start": startup,
		"end": startup + active - 1,
		"offset": hit_offset(move),
		"radius": _num(move, ["radius", "hit_radius", "hitRadius"], 0.42),
		"damage": _num(move, ["damage"], 0.0),
		"hit_level": hit_level(move),
		"hitstun": _int_value(move, ["hitstun"], 0),
		"blockstun": _int_value(move, ["blockstun"], 0),
		"hitstop": _int_value(move, ["hitstop"], 4),
		"knockback": vec3_of(move, ["knockback"], Vector3.ZERO),
		"launch": _bool_value(move, ["launch"], false),
		"knockdown": _bool_value(move, ["knockdown"], false),
		"impact": _str_value(move, ["impact"], "fist"),
		"guard_damage": _num(move, ["guard_damage", "guardDamage"], 8.0),
	}
	return [window]


static func _used_has(used: Variant, id: String) -> bool:
	if used is Array:
		return (used as Array).has(id)
	if used is Dictionary:
		return (used as Dictionary).has(id)
	return false


## Windows that are live on `move_tick` and not yet consumed.
static func active_hits(move: Variant, move_tick: int, used: Variant = []) -> Array:
	var out: Array = []
	for hit in hits_of(move):
		if _used_has(used, hit_id(hit)):
			continue
		var start := _int_value(hit, ["start"], 0)
		var end := _int_value(hit, ["end"], 0)
		if move_tick < start or move_tick > end:
			continue
		out.append(hit)
	return out


# ---------------------------------------------------------------------------
# Geometry (geometry.ts port)
# ---------------------------------------------------------------------------

static func grounded(state: Dictionary) -> bool:
	if state.has("grounded"):
		return bool(state["grounded"])
	return float(state.get("y", 0.0)) <= 0.001


static func crouching(state: Dictionary) -> bool:
	return bool(state.get("crouching", false))


static func attack_sphere(hit: Variant, fighter_x: float, fighter_y: float, fighter_z: float, facing: int) -> Dictionary:
	var offset := hit_offset(hit)
	return {
		"x": fighter_x + offset.x * float(facing),
		"y": fighter_y + offset.y,
		"z": fighter_z + offset.z,
		"radius": _num(hit, ["radius", "hit_radius", "hitRadius"], 0.42),
	}


static func hurtboxes_for(state: Dictionary) -> Array:
	var base: Array = STANDING_HURTBOXES
	if str(state.get("state", "")) == "knockdown" or int(state.get("knockdown_ticks", 0)) > 0:
		base = KNOCKDOWN_HURTBOXES
	elif bool(state.get("crouching", false)):
		base = CROUCHING_HURTBOXES
	var out: Array = []
	for box: Dictionary in base:
		out.append({
			"x": float(state.get("x", 0.0)) + float(box.get("x", 0.0)),
			"y": float(state.get("y", 0.0)) + float(box.get("y", 0.0)),
			"z": float(state.get("z", 0.0)) + float(box.get("z", 0.0)),
			"radius": float(box.get("radius", 0.25)),
			"half_height": float(box.get("half_height", 0.2)),
		})
	return out


## Port of sphereCapsuleHit in src/core/math.ts.
static func sphere_capsule_hit(sx: float, sy: float, sz: float, sr: float, cx: float, cy: float, cz: float, chh: float, cr: float) -> bool:
	var closest_y := clampf(sy, cy - chh, cy + chh)
	var dx := sx - cx
	var dy := sy - closest_y
	var dz := sz - cz
	var radius_sum := sr + cr
	return dx * dx + dy * dy + dz * dz <= radius_sum * radius_sum


## Port of testAttack: returns the VFX contact point or null on a whiff.
static func test_hit(hit: Variant, attacker_state: Dictionary, defender_state: Dictionary) -> Variant:
	var sphere := attack_sphere(
		hit,
		float(attacker_state.get("x", 0.0)),
		float(attacker_state.get("y", 0.0)),
		float(attacker_state.get("z", 0.0)),
		int(attacker_state.get("facing", 1)),
	)
	var sx := float(sphere["x"])
	var sy := float(sphere["y"])
	var sz := float(sphere["z"])
	var sr := float(sphere["radius"])
	var closest: Variant = null
	var closest_overlap := INF
	for box: Dictionary in hurtboxes_for(defender_state):
		var bx := float(box["x"])
		var by := float(box["y"])
		var bz := float(box["z"])
		if not sphere_capsule_hit(sx, sy, sz, sr, bx, by, bz, float(box["half_height"]), float(box["radius"])):
			continue
		var dx := sx - bx
		var dy := sy - by
		var dz := sz - bz
		var length := sqrt(dx * dx + dy * dy + dz * dz)
		if length <= 0.0:
			length = 1.0
		var overlap := sr + float(box["radius"]) - length
		if overlap < closest_overlap:
			closest_overlap = overlap
			closest = Vector3(
				sx - dx / length * sr * 0.6,
				sy - dy / length * sr * 0.6,
				sz - dz / length * sr * 0.6,
			)
	return closest


## Block height rules (geometry.ts isBlocked): stand guard loses to lows,
## crouch guard loses to overheads, unblockable pierces both.
static func is_blocked(level: String, crouching_now: bool) -> bool:
	if level == "unblockable":
		return false
	if level == "low":
		return crouching_now
	if level == "overhead":
		return not crouching_now
	return true


## Effective damage after combo scaling and attitude multipliers (geometry.ts
## scaledDamage): index clamps to the table, result floors at 1.
static func scaled_damage(base: float, combo_hits: int, attacker_multiplier: float = 1.0) -> int:
	var idx := clampi(combo_hits, 0, Tuning.COMBO_SCALING.size() - 1)
	return maxi(1, roundi(base * float(Tuning.COMBO_SCALING[idx]) * attacker_multiplier))


# ---------------------------------------------------------------------------
# Fighter-state derived queries (FighterSim getters, dict-keyed)
# ---------------------------------------------------------------------------

static func defense_multiplier(state: Dictionary) -> float:
	return maxf(0.01, _num(state, ["defense_multiplier", "defenseMultiplier"], 1.0))


static func damage_multiplier(state: Dictionary) -> float:
	return _num(state, ["damage_multiplier", "damageMultiplier", "damage_mult"], 1.0)


static func special_power_multiplier(state: Dictionary) -> float:
	var modifiers: Variant = state.get("modifiers", null)
	return _num(modifiers, ["special_power_multiplier", "specialPowerMultiplier"], 1.0)


static func meter_gain_multiplier(state: Dictionary) -> float:
	var modifiers: Variant = state.get("modifiers", null)
	return _num(modifiers, ["meter_gain_multiplier", "meterGainMultiplier"], 1.0)


static func is_transformed(state: Dictionary) -> bool:
	return bool(state.get("transformed", false))


static func is_invulnerable(state: Dictionary) -> bool:
	if int(state.get("invuln_ticks", 0)) > 0:
		return true
	var move: Variant = state.get("move", null)
	if move == null:
		return false
	var window: Variant = _field(move, ["invuln", "invuln_window"], null)
	if not (window is Array) or (window as Array).size() < 2:
		return false
	var ticks := int(state.get("move_tick", 0))
	var span: Array = window
	return ticks >= int(span[0]) and ticks <= int(span[1])


static func can_counter(state: Dictionary) -> bool:
	if bool(state.get("counter_used", false)):
		return false
	var move: Variant = state.get("move", null)
	if move == null:
		return false
	var window: Variant = _field(move, ["counter_window", "counterWindow"], null)
	if not (window is Array) or (window as Array).size() < 2:
		return false
	var ticks := int(state.get("move_tick", 0))
	var counter_span: Array = window
	return ticks >= int(counter_span[0]) and ticks <= int(counter_span[1])


## Mirrors FighterSim.canParry: guard raised within the parry window, off
## cooldown, on the ground. Independent of hit height (a crouch-block parries
## overheads in the TS build) — Battle.ts checks this before blocking.
static func can_parry(state: Dictionary) -> bool:
	if str(state.get("state", "")) != "block":
		return false
	if int(state.get("block_ticks", 0)) > SimConst.Fight.PARRY_WINDOW_TICKS:
		return false
	if int(state.get("parry_cooldown", 0)) > 0:
		return false
	return grounded(state)


static func health_ratio(state: Dictionary) -> float:
	var max_health := maxf(1.0, float(state.get("max_health", state.get("maxHealth", 1000.0))))
	return clampf(float(state.get("health", 0.0)) / max_health, 0.0, 1.0)


# ---------------------------------------------------------------------------
# Normalization (Battle.ts normalizeMelee / applyExternalHit)
# ---------------------------------------------------------------------------

## AttackWindow + owner MoveDef → normalized hit used by the shared pipeline.
static func normalize_melee(hit: Variant, kind: String) -> Dictionary:
	return {
		"damage": _num(hit, ["damage"], 0.0),
		"hitstun": _int_value(hit, ["hitstun"], 0),
		"blockstun": _int_value(hit, ["blockstun"], 0),
		"hitstop": _int_value(hit, ["hitstop"], 0),
		"knockback": vec3_of(hit, ["knockback"], Vector3.ZERO),
		"launch": _bool_value(hit, ["launch"], false),
		# W4 normalizes authored knockdown data onto `ground_bounce`; honour both
		# spellings in a single key (a duplicate literal key is a parse error).
		"knockdown": _bool_value(hit, ["knockdown", "ground_bounce"], false),
		"hit_level": hit_level(hit),
		"impact": _str_value(hit, ["impact"], "fist"),
		"guard_damage": _num(hit, ["guard_damage", "guardDamage"], 8.0),
		# Only specials chip; ultimates are cinematics, normals are free.
		"chip": Tuning.CHIP_RATIO if kind == "special" else 0.0,
		"kind": kind,
	}


## ExternalHitSpec (AbilitySystem) → normalized hit, same defaults as TS.
static func normalize_external(spec: Variant) -> Dictionary:
	return {
		"damage": _num(spec, ["damage"], 0.0),
		"hitstun": _int_value(spec, ["hitstun"], 0),
		"blockstun": _int_value(spec, ["blockstun"], 0),
		"hitstop": _int_value(spec, ["hitstop"], 0),
		"knockback": vec3_of(spec, ["knockback"], Vector3.ZERO),
		"launch": _bool_value(spec, ["launch"], false),
		"knockdown": _bool_value(spec, ["knockdown"], false),
		"hit_level": _str_value(spec, ["hit_level", "hitLevel"], "mid"),
		"impact": _str_value(spec, ["impact"], "energy"),
		"guard_damage": _num(spec, ["guard_damage", "guardDamage"], 10.0),
		"chip": _num(spec, ["chip"], Tuning.CHIP_RATIO),
		"kind": _str_value(spec, ["kind", "move_kind"], "special"),
	}


# ---------------------------------------------------------------------------
# Resolution
# ---------------------------------------------------------------------------

static func _empty_result(point: Vector3 = Vector3.ZERO) -> Dictionary:
	return {
		"hit": false,
		"blocked": false,
		"parried": false,
		"countered": false,
		"counter": false,
		"damage": 0.0,
		"raw_damage": 0.0,
		"scaled_damage": 0.0,
		"event_damage": 0.0,
		"chip_damage": 0.0,
		"hitstop_ticks": 0,
		"hitstun_ticks": 0,
		"blockstun_ticks": 0,
		"guard_damage": 0.0,
		"guard_broken": false,
		"knockback": Vector2.ZERO,
		"knockback_z": 0.0,
		"launch": false,
		"knockdown": false,
		"impact": "fist",
		"hit_level": "mid",
		"point": point,
		"meter_attacker": 0.0,
		"meter_defender": 0.0,
		"attacker_stun_ticks": 0,
		"attacker_stun_kind": "",
		"attacker_health_loss": 0.0,
		"defender_invuln_ticks": 0,
		"defender_guard_gain": 0.0,
		"defender_parry_cooldown": 0,
		"counter_used": false,
		"combo_timer": 0,
		"hit_id": "",
		"move_id": "",
	}


## Move-level entry point (W3 contract): resolves the first live, unused,
## geometrically-touching window of `move`. `move` is duck-typed so a W2 MoveDef
## object and an exported JSON move dictionary both work.
static func resolve_attack(attacker_state: Dictionary, defender_state: Dictionary, move: Variant, rng: Rng = null) -> Dictionary:
	var _rng_unused := rng  # Determinism: never branch on random draws.
	var dstate := str(defender_state.get("state", ""))
	if dstate == "ko" or dstate == "cinematic":
		return _empty_result()
	if is_invulnerable(defender_state):
		return _empty_result()
	var move_tick := int(attacker_state.get("move_tick", 0))
	var used: Variant = attacker_state.get("used_hits", [])
	for hit in active_hits(move, move_tick, used):
		var point: Variant = test_hit(hit, attacker_state, defender_state)
		if point == null:
			continue
		var result := resolve_hit(attacker_state, defender_state, normalize_melee(hit, move_kind(move)), point)
		result["hit_id"] = hit_id(hit)
		result["move_id"] = move_id(move)
		return result
	return _empty_result()


## Shared pipeline for melee, projectiles, zones and cinematics (Battle.ts
## resolveHit). Order matters: move-counter → parry → block → clean hit.
static func resolve_hit(attacker_state: Dictionary, defender_state: Dictionary, hit: Dictionary, point: Vector3) -> Dictionary:
	var result := _empty_result(point)
	result["impact"] = str(hit.get("impact", "fist"))
	result["hit_level"] = str(hit.get("hit_level", "mid"))
	result["raw_damage"] = float(hit.get("damage", 0.0))
	var dstate := str(defender_state.get("state", "idle"))
	if dstate == "ko" or dstate == "cinematic":
		return result

	# Shiro-style spatial counter reflects the strike before anything else.
	if can_counter(defender_state):
		return resolve_counter(attacker_state, defender_state)

	# Parry interrupts before guard (defender raised guard inside the window).
	if can_parry(defender_state) and not is_invulnerable(defender_state) and result["hit_level"] != "unblockable":
		result["hit"] = true
		result["parried"] = true
		result["hitstop_ticks"] = 14
		result["attacker_stun_ticks"] = Tuning.PARRY_ATTACKER_STUN
		result["attacker_stun_kind"] = "parry"
		result["meter_defender"] = Tuning.METER_ON_PARRY
		result["defender_invuln_ticks"] = Tuning.PARRY_INVULN_TICKS
		result["defender_guard_gain"] = Tuning.PARRY_GUARD_GAIN
		result["defender_parry_cooldown"] = SimConst.Fight.PARRY_COOLDOWN_TICKS
		return result

	var blockable := is_blocked(result["hit_level"], bool(defender_state.get("crouching", false)))
	var blocking := dstate == "block" and blockable and grounded(defender_state)
	var facing := int(attacker_state.get("facing", 1))
	var defense := defense_multiplier(defender_state)
	var kind := str(hit.get("kind", "normal"))
	var power := 1.0
	if kind == "special" or kind == "ultimate":
		power = special_power_multiplier(attacker_state)
	var counter_hit := dstate == "attack" or dstate == "charge" or dstate == "dash"
	var critical_mul := Tuning.COUNTER_HIT_MULTIPLIER if counter_hit else 1.0
	var combo_hits := int(attacker_state.get("combo_hits", 0))
	# Damage is scaled before the defense divide; combo bookkeeping uses the
	# scaled value, exactly like Battle.ts (events report `damage`, not final).
	var scaled := float(scaled_damage(float(hit.get("damage", 0.0)) * critical_mul, combo_hits, damage_multiplier(attacker_state) * power))
	var final_damage := maxi(1, roundi(scaled / defense))
	result["hit"] = true
	result["counter"] = counter_hit
	result["scaled_damage"] = scaled
	result["kind"] = kind

	if blocking:
		var chip := maxi(0, roundi(float(hit.get("damage", 0.0)) * float(hit.get("chip", 0.0)) / defense))
		var guard_hit := float(hit.get("guard_damage", 8.0)) * (Tuning.TRANSFORMED_GUARD_MULT if is_transformed(defender_state) else 1.0)
		var guard_before := float(defender_state.get("guard", Tuning.GUARD_METER_MAX))
		result["blocked"] = true
		result["chip_damage"] = float(chip)
		result["event_damage"] = float(chip)
		result["damage"] = float(chip)
		result["guard_damage"] = guard_hit
		result["guard_broken"] = guard_before - guard_hit <= 0.0
		result["blockstun_ticks"] = int(hit.get("blockstun", 0))
		# applyBlockPush halves the push impulse (Battle.ts): vx = facing * 0.6.
		result["knockback"] = Vector2(float(facing) * 1.2 * 0.5, 0.0)
		result["meter_defender"] = Tuning.METER_ON_BLOCK
		result["meter_attacker"] = Tuning.METER_ON_BLOCK * 0.6
		result["hitstop_ticks"] = maxi(2, roundi(float(hit.get("hitstop", 0)) * Tuning.BLOCK_HITSTOP_SCALE))
		return result

	var knockback := vec3_of(hit, ["knockback"], Vector3.ZERO)
	var raw_hitstun := int(hit.get("hitstun", 0))
	result["damage"] = float(final_damage)
	result["event_damage"] = scaled
	result["hitstun_ticks"] = raw_hitstun + (Tuning.COUNTER_HIT_HITSTUN if counter_hit else 0)
	result["hitstop_ticks"] = int(hit.get("hitstop", 0)) + (Tuning.COUNTER_HIT_HITSTOP if counter_hit else 0)
	result["knockback"] = Vector2(knockback.x * float(facing), knockback.y)
	result["knockback_z"] = knockback.z
	result["launch"] = bool(hit.get("launch", false))
	result["knockdown"] = bool(hit.get("knockdown", false))
	result["meter_attacker"] = Tuning.METER_ON_HIT + minf(8.0, scaled * 0.015)
	result["meter_defender"] = Tuning.METER_ON_TAKE_HIT * 0.5
	# FighterSim owns comboTimer = hitstun + 24 (raw hitstun, pre counter bonus).
	result["combo_timer"] = raw_hitstun + 24
	return result


## Battle.ts resolveCounter — a move whose counterWindow caught the attacker.
static func resolve_counter(attacker_state: Dictionary, defender_state: Dictionary) -> Dictionary:
	var point := Vector3(float(defender_state.get("x", 0.0)), 1.2, 0.0)
	var result := _empty_result(point)
	result["hit"] = true
	result["countered"] = true
	result["counter"] = true
	result["damage"] = 0.0
	result["impact"] = "void"
	result["hitstop_ticks"] = 12
	result["attacker_health_loss"] = Tuning.COUNTER_REFLECT_DAMAGE
	result["attacker_stun_ticks"] = Tuning.COUNTER_ATTACKER_STUN
	result["attacker_stun_kind"] = "parry"
	result["meter_defender"] = Tuning.COUNTER_REFLECT_METER
	result["defender_invuln_ticks"] = Tuning.COUNTER_INVULN_TICKS
	result["counter_used"] = true
	return result


## Battle.ts applyExternalHit hit test: does a projectile sphere touch any
## hurtbox of `fighter_state`?
static func sphere_touches_fighter(x: float, y: float, z: float, radius: float, fighter_state: Dictionary) -> bool:
	for box: Dictionary in hurtboxes_for(fighter_state):
		if sphere_capsule_hit(x, y, z, radius, float(box["x"]), float(box["y"]), float(box["z"]), float(box["half_height"]), float(box["radius"])):
			return true
	return false
