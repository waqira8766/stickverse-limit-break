class_name MoveKnowledge
extends RefCounted
## Frame-data view of a fighter for the CPU — port of src/ai/MoveKnowledge.ts
## against the Godot fighter JSON schema (godot/data/fighters/*.json).
##
## Ranges are estimated from the authored hit offsets plus a victim hurtbox
## radius (0.30). Lunge travel (when a move carries the optional `lunge` block)
## is folded into each hit window so a rush special is not judged by its standing
## hitbox alone. Everything here is pure data analysis: no engine calls, no time,
## no randomness.
##
## The TS source read a rich `MoveDef` (hits[], lunge, invuln, counterWindow)
## from in-memory definitions. The Godot schema is flatter — one authored hit
## window per move (startup/active/recovery + hitOffsetX/Y + hitRadius). Both
## shapes are accepted here: an optional `hits` array is honoured when present,
## otherwise a single window is synthesised from the flat fields, so the AI keeps
## the same tactical options when the exporter grows richer data.
##
## Result Dictionaries (intentionally untyped):
##   book:  definition_id, by_id, normals, light_chain, heavy, forward_heavy,
##          down_heavy, air_light, air_heavy, specials, ultimate, anti_air,
##          overhead, low, fastest_punish, best_guard_break, safe_poke,
##          projectile, rush, dive, counter, teleport, zone, max_normal_reach,
##          ideal_range
##   facts: id, name, kind, button, button_mask, startup, active, recovery,
##          duration, cooldown, cost, reach, max_hit_y, min_hit_y, hit_levels,
##          windows, launch, damage, total_damage, guard_damage, knockback_z,
##          knockback_z_signed, ability, air_ok, ground_ok, requires_down,
##          requires_forward, air_attack, invuln, counter_window, chain,
##          chain_window, lunge, lunge_distance, hitstun, blockstun, knockdown

const HURTBOX_RADIUS := 0.3

## Port of src/combat/geometry.ts hurtbox tables. W2 owns combat/geometry.gd;
## the AI keeps a local copy so the controller parses and predicts standalone
## (worker-isolation safe). Same numbers, so prediction stays byte-exact with the
## arbiter once both are wired.
const STANDING_HURTBOXES: Array = [
	{"x": 0.0, "y": 1.49, "z": 0.0, "radius": 0.25, "half_height": 0.15},
	{"x": 0.0, "y": 1.14, "z": 0.0, "radius": 0.29, "half_height": 0.28},
	{"x": 0.0, "y": 0.55, "z": 0.0, "radius": 0.24, "half_height": 0.36},
]
const CROUCHING_HURTBOXES: Array = [
	{"x": 0.0, "y": 1.12, "z": 0.0, "radius": 0.24, "half_height": 0.14},
	{"x": 0.0, "y": 0.76, "z": 0.0, "radius": 0.3, "half_height": 0.28},
	{"x": 0.0, "y": 0.34, "z": 0.0, "radius": 0.27, "half_height": 0.24},
]
const KNOCKDOWN_HURTBOXES: Array = [
	{"x": 0.0, "y": 0.32, "z": 0.0, "radius": 0.29, "half_height": 0.22},
	{"x": 0.45, "y": 0.26, "z": 0.0, "radius": 0.22, "half_height": 0.18},
]

## Specials that spawn a travelling projectile the CPU can zone with.
const PROJECTILE_ABILITIES: Array = ["solar_lance", "void_pulse", "beam", "projectile", "bomb"]
## Specials whose hit window is a falling strike from above.
const DIVE_ABILITIES: Array = ["heavensfall", "slam", "meteor"]
## Specials that place a delayed ground zone.
const ZONE_ABILITIES: Array = ["collapsed_space", "zone"]

const BTN_LIGHT := SimConst.BTN.LIGHT
const BTN_HEAVY := SimConst.BTN.HEAVY

static var _cache: Dictionary = {}


# ---------------------------------------------------------------------------
# Small tolerant readers (JSON from the exporter may use camelCase or snake)
# ---------------------------------------------------------------------------

static func _first(src: Dictionary, keys: Array, fallback: Variant) -> Variant:
	for key in keys:
		if src.has(key) and src[key] != null:
			return src[key]
	return fallback


static func _num(src: Dictionary, keys: Array, fallback: float) -> float:
	var v: Variant = _first(src, keys, null)
	if v == null:
		return fallback
	if v is int or v is float:
		return float(v)
	return fallback


static func _int(src: Dictionary, keys: Array, fallback: int) -> int:
	var v: Variant = _first(src, keys, null)
	if v == null:
		return fallback
	if v is int or v is float:
		return int(v)
	return fallback


static func _text(src: Dictionary, keys: Array, fallback: String) -> String:
	var v: Variant = _first(src, keys, null)
	if v == null:
		return fallback
	if v is String or v is StringName:
		return str(v)
	return fallback


static func _truth(src: Dictionary, keys: Array, fallback: bool) -> bool:
	var v: Variant = _first(src, keys, null)
	if v == null:
		return fallback
	if v is bool:
		return v
	if v is int or v is float:
		return float(v) != 0.0
	return fallback


static func _dict(src: Dictionary, keys: Array) -> Dictionary:
	var v: Variant = _first(src, keys, null)
	if v is Dictionary:
		return v
	return {}


static func _list(src: Dictionary, keys: Array) -> Array:
	var v: Variant = _first(src, keys, null)
	if v is Array:
		return v
	return []


## True when the ability spawns a projectile (used by HabitTracker and the book).
static func is_projectile_ability(ability: String) -> bool:
	return PROJECTILE_ABILITIES.has(ability)


## Legacy teleport-style ability names (roster uses the 'teleport' kind).
static func is_teleport_ability(ability: String) -> bool:
	return ability == "teleport" or ability.contains("afterimage") or ability.contains("rift")


# ---------------------------------------------------------------------------
# Geometry (pure hitbox prediction)
# ---------------------------------------------------------------------------

static func sphere_capsule_hit(
	sphere_x: float, sphere_y: float, sphere_z: float, sphere_r: float,
	capsule_x: float, capsule_y: float, capsule_z: float,
	capsule_half_height: float, capsule_r: float,
) -> bool:
	var closest_y := clampf(sphere_y, capsule_y - capsule_half_height, capsule_y + capsule_half_height)
	var dx := sphere_x - capsule_x
	var dy := sphere_y - closest_y
	var dz := sphere_z - capsule_z
	var rr := sphere_r + capsule_r
	return dx * dx + dy * dy + dz * dz <= rr * rr


## World-space hurtboxes for a predicted victim pose.
static func hurtboxes_for(hurt: Dictionary) -> Array:
	var knockdown := bool(hurt.get("knockdown", false))
	var crouching := bool(hurt.get("crouching", false))
	var base: Array = KNOCKDOWN_HURTBOXES if knockdown else (CROUCHING_HURTBOXES if crouching else STANDING_HURTBOXES)
	var ox := float(hurt.get("x", 0.0))
	var oy := float(hurt.get("y", 0.0))
	var oz := float(hurt.get("z", 0.0))
	var out: Array = []
	for box in base:
		out.append({
			"x": ox + float(box["x"]),
			"y": oy + float(box["y"]),
			"z": oz + float(box["z"]),
			"radius": float(box["radius"]),
			"half_height": float(box["half_height"]),
		})
	return out


## Port of testAttack(): does this hit window touch any predicted hurtbox?
static func test_attack(window: Dictionary, attacker: Dictionary, defender: Dictionary) -> bool:
	var facing := int(attacker.get("facing", 1))
	var sphere := {
		"x": float(attacker.get("x", 0.0)) + float(window.get("hit_offset_x", 0.0)) * float(facing),
		"y": float(attacker.get("y", 0.0)) + float(window.get("hit_offset_y", 0.0)),
		"z": float(attacker.get("z", 0.0)) + float(window.get("hit_offset_z", 0.0)),
		"radius": float(window.get("radius", 0.35)),
	}
	for box in hurtboxes_for(defender):
		if sphere_capsule_hit(
			float(sphere["x"]), float(sphere["y"]), float(sphere["z"]), float(sphere["radius"]),
			float(box["x"]), float(box["y"]), float(box["z"]),
			float(box["half_height"]), float(box["radius"]),
		):
			return true
	return false


## Block height rules. Standing guard loses to lows; crouch guard loses to overheads.
static func is_blocked(hit_level: String, crouching: bool) -> bool:
	match hit_level:
		"unblockable":
			return false
		"low":
			return crouching
		"overhead":
			return not crouching
		_:
			return true


# ---------------------------------------------------------------------------
# Book construction
# ---------------------------------------------------------------------------

## Cached fighter analysis. `definition` is either a raw fighter JSON dict
## (godot/data/fighters/*.json) or the MoveLoader envelope
## (`moves`: id → MoveDef, `normal_set`: snake ids). Both are accepted so the AI
## works before and after W2's normalization.
static func build(definition: Dictionary) -> Dictionary:
	var resolved: Dictionary = definition
	var moves_raw: Array = _move_entries(resolved)
	if moves_raw.is_empty():
		resolved = fallback_definition()
		moves_raw = _move_entries(resolved)
	var def_id := _text(resolved, ["id", "fighter_id"], "generic")
	var key := "%s|%d" % [def_id, moves_raw.size()]
	if _cache.has(key):
		return _cache[key]

	var roles := _resolve_roles(resolved)
	var by_id: Dictionary = {}
	for raw_v in moves_raw:
		var raw := _move_record(raw_v)
		if raw.is_empty():
			continue
		var mid := _text(raw, ["id"], "")
		if mid == "":
			continue
		by_id[mid] = _to_facts(raw, roles.get(mid, {}), resolved)

	var normal_set := _dict(resolved, ["normalSet", "normal_set"])
	var light_ids: Array = _list(normal_set, ["lightChain", "light_chain"])
	var special_ids: Array = _list(resolved, ["specials"])
	var ult_id := _text(resolved, ["ultimate"], "")

	var fallback_facts: Dictionary = _first_facts(by_id)
	var light_chain: Array = []
	for id in light_ids:
		light_chain.append(by_id.get(str(id), fallback_facts))
	var heavy: Dictionary = by_id.get(_text(normal_set, ["heavy"], ""), fallback_facts)
	var forward_heavy: Dictionary = by_id.get(_text(normal_set, ["forwardHeavy", "forward_heavy"], ""), heavy)
	var down_heavy: Dictionary = by_id.get(_text(normal_set, ["downHeavy", "down_heavy"], ""), heavy)
	var air_light: Dictionary = by_id.get(_text(normal_set, ["airLight", "air_light"], ""), light_chain[0] if not light_chain.is_empty() else fallback_facts)
	var air_heavy: Dictionary = by_id.get(_text(normal_set, ["airHeavy", "air_heavy"], ""), heavy)

	var normal_ids: Array = []
	for m in light_chain:
		if not normal_ids.has(m["id"]):
			normal_ids.append(m["id"])
	for m in [heavy, forward_heavy, down_heavy, air_light, air_heavy]:
		if not normal_ids.has(m["id"]):
			normal_ids.append(m["id"])
	var normals: Array = []
	for id in normal_ids:
		if by_id.has(id):
			normals.append(by_id[id])

	var specials: Array = []
	for id in special_ids:
		if by_id.has(str(id)):
			specials.append(by_id[str(id)])
	var ultimate: Dictionary = by_id.get(ult_id, {})

	var ground_normals: Array = []
	for m in normals:
		if bool(m["ground_ok"]) and not bool(m["air_attack"]):
			ground_normals.append(m)
	var startable_ids: Array = []
	if not light_chain.is_empty():
		startable_ids.append(light_chain[0]["id"])
	startable_ids.append(heavy["id"])
	startable_ids.append(forward_heavy["id"])
	startable_ids.append(down_heavy["id"])
	var startable: Array = []
	for m in ground_normals:
		if startable_ids.has(m["id"]):
			startable.append(m)

	# Anti-air must not inject Z knockback (see AdaptiveAI._z_safe): a leaked
	# lane drift turns every later jump-in into an unhittable stalemate.
	var aa_candidates: Array = []
	for m in startable:
		if float(m["knockback_z"]) < 0.05:
			aa_candidates.append(m)
	var anti_air: Dictionary = _best_anti_air(aa_candidates)
	if anti_air.is_empty():
		anti_air = heavy

	var overhead: Dictionary = _first_with_level(startable, "overhead")
	if overhead.is_empty():
		overhead = air_heavy if _has_level(air_heavy, "overhead") else air_light
	var low: Dictionary = _first_with_level(ground_normals, "low")
	if low.is_empty():
		low = down_heavy

	var punish_pool: Array = []
	for m in startable:
		if float(m["reach"]) >= 1.15:
			punish_pool.append(m)
	var fastest_punish: Dictionary = _best_startup_damage(punish_pool)
	if fastest_punish.is_empty():
		fastest_punish = light_chain[0] if not light_chain.is_empty() else heavy

	var guard_break_pool: Array = []
	guard_break_pool.append_array(startable)
	guard_break_pool.append_array(specials)
	var best_guard_break: Dictionary = _best_guard_break(guard_break_pool)
	if best_guard_break.is_empty():
		best_guard_break = heavy

	var safe_poke: Dictionary = _best_safe_poke(startable)
	if safe_poke.is_empty():
		safe_poke = light_chain[0] if not light_chain.is_empty() else heavy

	var projectile: Dictionary = {}
	var rush: Dictionary = {}
	var dive: Dictionary = {}
	var counter: Dictionary = {}
	var teleport: Dictionary = {}
	var zone: Dictionary = {}
	for m in specials:
		var ability := str(m["ability"])
		if projectile.is_empty() and is_projectile_ability(ability):
			projectile = m
		# Rush accepts the legacy handcrafted name, the roster factory kind
		# ("rush") and any long-lunge special (Dragon Rush-style travel).
		if rush.is_empty() and (ability == "dragon_rush" or ability == "rush"
			or (float(m["lunge_distance"]) >= 4.0 and str(m["kind"]) == "special")):
			rush = m
		if dive.is_empty() and DIVE_ABILITIES.has(ability):
			dive = m
		if counter.is_empty() and (not _as_array(m["counter_window"]).is_empty() or ability == "counter"):
			counter = m
		if teleport.is_empty() and is_teleport_ability(ability):
			teleport = m
		if zone.is_empty() and ZONE_ABILITIES.has(ability):
			zone = m

	var max_normal_reach := 0.0
	for m in normals:
		max_normal_reach = maxf(max_normal_reach, float(m["reach"]))
	# Hover just inside the light-chain tip: far enough to whiff-punish a
	# careless poke, close enough that the jab itself connects. The 1.6 cap
	# still leaves long-reach weapon fighters inside their own tip.
	var light_reach := float(light_chain[0]["reach"]) if not light_chain.is_empty() else 1.25
	var ideal_range := clampf(light_reach - 0.12, 1.0, 1.6)

	var book := {
		"definition_id": def_id,
		"by_id": by_id,
		"normals": normals,
		"light_chain": light_chain,
		"heavy": heavy,
		"forward_heavy": forward_heavy,
		"down_heavy": down_heavy,
		"air_light": air_light,
		"air_heavy": air_heavy,
		"specials": specials,
		"ultimate": ultimate,
		"anti_air": anti_air,
		"overhead": overhead,
		"low": low,
		"fastest_punish": fastest_punish,
		"best_guard_break": best_guard_break,
		"safe_poke": safe_poke,
		"projectile": projectile,
		"rush": rush,
		"dive": dive,
		"counter": counter,
		"teleport": teleport,
		"zone": zone,
		"max_normal_reach": max_normal_reach,
		"ideal_range": ideal_range,
	}
	_cache[key] = book
	return book


static func clear_cache() -> void:
	_cache.clear()


## Move entries from either shape: Array (raw schema) or Dictionary id → MoveDef.
static func _move_entries(definition: Dictionary) -> Array:
	var raw: Variant = definition.get("moves", null)
	if raw is Array:
		var list: Array = raw
		return list
	if raw is Dictionary:
		var map: Dictionary = raw
		var out: Array = []
		for move_id in map.keys():
			out.append(map[move_id])
		return out
	return []


## Normalize one move entry to the flat record this module parses.
static func _move_record(entry: Variant) -> Dictionary:
	if entry is Dictionary:
		var record: Dictionary = entry
		return record
	if entry is Object:
		var move_obj: Object = entry
		if move_obj.has_method("get_id"):
			return _move_from_object(move_obj)
	return {}


## Flatten a W2 `MoveDef` (class_name MoveDef, frame_data.gd) into the JSON field
## names `_to_facts()` already understands. Read-only: the MoveDef is untouched.
static func _move_from_object(obj: Object) -> Dictionary:
	var knockback := Vector2.ZERO
	var offset := Vector3.ZERO
	var kb_value: Variant = obj.call("get_knockback")
	if kb_value is Vector2:
		knockback = kb_value
	var offset_value: Variant = obj.call("get_hit_offset")
	if offset_value is Vector3:
		offset = offset_value
	var chains: Array = []
	var chain_value: Variant = obj.call("get_chains")
	if chain_value is Array:
		var raw_chains: Array = chain_value
		for chain_v in raw_chains:
			if chain_v is Dictionary:
				var chain: Dictionary = chain_v
				chains.append({
					"target": str(chain.get("target", "")),
					"requiresForward": bool(chain.get("requires_forward", false)),
					"requiresDown": bool(chain.get("requires_down", false)),
				})
	return {
		"id": str(obj.call("get_id")),
		"name": str(obj.call("get_move_name")),
		"kind": str(obj.call("get_kind_name")),
		"startup": int(obj.call("get_startup")),
		"active": int(obj.call("get_active")),
		"recovery": int(obj.call("get_recovery")),
		"duration": int(obj.call("get_duration")),
		"damage": int(obj.call("get_damage")),
		"reach": float(obj.call("get_reach")),
		"hitLevel": str(obj.call("get_hit_level")),
		"hitOffsetX": offset.x,
		"hitOffsetY": offset.y,
		"hitOffsetZ": offset.z,
		"hitRadius": float(obj.call("get_hit_radius")),
		"hitstun": int(obj.call("get_hitstun")),
		"blockstun": int(obj.call("get_blockstun")),
		"hitstop": int(obj.call("get_hitstop")),
		"guardDamage": int(obj.call("get_guard_damage")),
		"knockback": {"x": knockback.x, "y": knockback.y, "z": 0.0},
		"launch": bool(obj.call("is_launch")),
		"knockdown": bool(obj.call("is_knockdown")),
		"chains": chains,
		"energyCost": int(obj.call("get_energy_cost")),
		"cooldownTicks": int(obj.call("get_cooldown_ticks")),
		"airOk": bool(obj.call("is_air_ok")),
		"groundOk": bool(obj.call("is_ground_ok")),
		"ability": obj.call("get_ability"),
		"motion": str(obj.call("get_motion")),
	}


static func _first_facts(by_id: Dictionary) -> Dictionary:
	for id in by_id.keys():
		return by_id[id]
	return {}


static func _as_array(value: Variant) -> Array:
	return value if value is Array else []


static func _has_level(facts: Dictionary, level: String) -> bool:
	return _as_array(facts.get("hit_levels", [])).has(level)


static func _first_with_level(items: Array, level: String) -> Dictionary:
	for item in items:
		if _has_level(item, level):
			return item
	return {}


## Anti-air: high-reaching, fast, lane-neutral startable normal. Fallback tiers
## mirror the TS scoring (maxHitY*2 - startup*0.5, then maxHitY - startup*0.2).
static func _best_anti_air(candidates: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -INF
	for m in candidates:
		var max_y := float(m["max_hit_y"])
		var score := (max_y * 2.0 - float(m["startup"]) * 0.5) if max_y >= 1.5 else -999.0
		if score > best_score:
			best = m
			best_score = score
	if not best.is_empty():
		return best
	for m in candidates:
		var fallback_score := float(m["max_hit_y"]) - float(m["startup"]) * 0.2
		if fallback_score > best_score:
			best = m
			best_score = fallback_score
	return best


static func _best_startup_damage(items: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -INF
	for m in items:
		var score := -float(m["startup"]) * 100.0 + float(m["damage"])
		if score > best_score:
			best = m
			best_score = score
	return best


static func _best_guard_break(items: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -INF
	for m in items:
		var score := float(m["guard_damage"]) * 4.0 + float(m["damage"]) - float(m["startup"]) * 0.25
		if score > best_score:
			best = m
			best_score = score
	return best


static func _best_safe_poke(items: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -INF
	for m in items:
		var score := float(m["reach"]) * 2.0 - float(m["recovery"]) * 0.6 - float(m["startup"]) * 0.2
		if score > best_score:
			best = m
			best_score = score
	return best


## Map every move id to the button/role the input layer needs. The JSON schema
## only names moves through normalSet/specials/ultimate, so the role is derived
## from its position exactly like the TS MoveDef.button did.
static func _resolve_roles(definition: Dictionary) -> Dictionary:
	var roles: Dictionary = {}
	var normal_set := _dict(definition, ["normalSet", "normal_set"])
	var light_ids: Array = _list(normal_set, ["lightChain", "light_chain"])
	for i in light_ids.size():
		roles[str(light_ids[i])] = {
			"button": "light",
			"button_mask": BTN_LIGHT,
			"requires_forward": false,
			"requires_down": false,
			"air_attack": false,
		}
	roles[_text(normal_set, ["heavy"], "")] = {
		"button": "heavy", "button_mask": BTN_HEAVY,
		"requires_forward": false, "requires_down": false, "air_attack": false,
	}
	roles[_text(normal_set, ["forwardHeavy", "forward_heavy"], "")] = {
		"button": "heavy", "button_mask": BTN_HEAVY,
		"requires_forward": true, "requires_down": false, "air_attack": false,
	}
	roles[_text(normal_set, ["downHeavy", "down_heavy"], "")] = {
		"button": "heavy", "button_mask": BTN_HEAVY,
		"requires_forward": false, "requires_down": true, "air_attack": false,
	}
	roles[_text(normal_set, ["airLight", "air_light"], "")] = {
		"button": "light", "button_mask": BTN_LIGHT,
		"requires_forward": false, "requires_down": false, "air_attack": true,
	}
	roles[_text(normal_set, ["airHeavy", "air_heavy"], "")] = {
		"button": "heavy", "button_mask": BTN_HEAVY,
		"requires_forward": false, "requires_down": false, "air_attack": true,
	}
	roles.erase("")

	var special_ids: Array = _list(definition, ["specials"])
	var special_bits := [SimConst.BTN.SPECIAL1, SimConst.BTN.SPECIAL2, SimConst.BTN.SPECIAL3, SimConst.BTN.SPECIAL4]
	for i in special_ids.size():
		var mask: int = int(special_bits[mini(i, special_bits.size() - 1)])
		roles[str(special_ids[i])] = {
			"button": "special%d" % (i + 1),
			"button_mask": mask,
			"requires_forward": false,
			"requires_down": false,
			"air_attack": false,
		}
	var ult_id := _text(definition, ["ultimate"], "")
	if ult_id != "":
		roles[ult_id] = {
			"button": "ultimate",
			"button_mask": SimConst.BTN.ULTIMATE,
			"requires_forward": false,
			"requires_down": false,
			"air_attack": false,
		}
	return roles


static func _ability_kind(raw: Dictionary) -> String:
	var ability: Variant = raw.get("ability", null)
	if ability is Dictionary:
		return _text(ability, ["kind"], "")
	if ability is String or ability is StringName:
		return str(ability)
	return ""


static func _to_facts(raw: Dictionary, role: Dictionary, _definition: Dictionary) -> Dictionary:
	var id := _text(raw, ["id"], "")
	var lunge := _dict(raw, ["lunge"])
	var hit_level := _text(raw, ["hitLevel", "hit_level", "level"], "mid")
	var startup := _int(raw, ["startup"], 8)
	var active := maxi(1, _int(raw, ["active"], 3))
	var recovery := _int(raw, ["recovery"], 14)
	var duration := _int(raw, ["duration"], startup + active + recovery)
	var hit_offset_x := _num(raw, ["hitOffsetX", "hit_offset_x"], _num(raw, ["reach"], 0.9))
	var hit_offset_y := _num(raw, ["hitOffsetY", "hit_offset_y"], 1.1)
	var hit_offset_z := _num(raw, ["hitOffsetZ", "hit_offset_z"], 0.0)
	var hit_radius := _num(raw, ["hitRadius", "hit_radius"], 0.42)
	var base_damage := _int(raw, ["damage"], 30)
	var guard_damage := _int(raw, ["guardDamage", "guard_damage"], 8)
	var knockback := _dict(raw, ["knockback"])
	var kb_z := _num(knockback, ["z"], 0.0)
	var launch := _truth(raw, ["launch"], false)
	var knockdown := _truth(raw, ["knockdown"], false)

	var windows: Array = []
	var hits_raw := _list(raw, ["hits"])
	if not hits_raw.is_empty():
		for hv in hits_raw:
			if not (hv is Dictionary):
				continue
			var hit: Dictionary = hv
			var offset: Array = _list(hit, ["offset"])
			var ox := float(offset[0]) if offset.size() > 0 else 0.0
			var oy := float(offset[1]) if offset.size() > 1 else 1.0
			var oz := float(offset[2]) if offset.size() > 2 else 0.0
			var start_tick := _int(hit, ["start", "startTick"], startup)
			windows.append({
				"start": start_tick,
				"end": _int(hit, ["end"], start_tick + active - 1),
				"hit_level": _text(hit, ["hitLevel", "hit_level"], hit_level),
				"reach": ox + _num(hit, ["radius"], hit_radius) + HURTBOX_RADIUS + _lunge_travel_at(lunge, start_tick),
				"max_y": oy + _num(hit, ["radius"], hit_radius),
				"min_y": oy - _num(hit, ["radius"], hit_radius),
				"damage": _int(hit, ["damage"], base_damage),
				"launch": _truth(hit, ["launch"], launch),
				"hit_offset_x": ox,
				"hit_offset_y": oy,
				"hit_offset_z": oz,
				"radius": _num(hit, ["radius"], hit_radius),
			})
	else:
		windows.append({
			"start": startup,
			"end": startup + active - 1,
			"hit_level": hit_level,
			"reach": hit_offset_x + hit_radius + HURTBOX_RADIUS + _lunge_travel_at(lunge, startup),
			"max_y": hit_offset_y + hit_radius,
			"min_y": hit_offset_y - hit_radius,
			"damage": base_damage,
			"launch": launch,
			"hit_offset_x": hit_offset_x,
			"hit_offset_y": hit_offset_y,
			"hit_offset_z": hit_offset_z,
			"radius": hit_radius,
		})

	var reach := 0.0
	var max_hit_y := 0.0
	var min_hit_y := INF
	var damage := 0
	var total_damage := 0
	var knockback_z := 0.0
	var knockback_z_signed := 0.0
	var levels: Array = []
	var is_launch := launch
	var first_start := 2147483647
	var last_end := 0
	for w in windows:
		reach = maxf(reach, float(w["reach"]))
		max_hit_y = maxf(max_hit_y, float(w["max_y"]))
		min_hit_y = minf(min_hit_y, float(w["min_y"]))
		damage = maxi(damage, int(w["damage"]))
		total_damage += int(w["damage"])
		is_launch = is_launch or bool(w["launch"])
		if not levels.has(str(w["hit_level"])):
			levels.append(str(w["hit_level"]))
		first_start = mini(first_start, int(w["start"]))
		last_end = maxi(last_end, int(w["end"]))
	if first_start == 2147483647:
		first_start = startup
	if last_end == 0:
		last_end = duration
	knockback_z = absf(kb_z)
	knockback_z_signed = kb_z

	var chain: Array = []
	for cv in _list(raw, ["chains", "chain"]):
		if cv is Dictionary:
			var target := _text(cv, ["target", "id"], "")
			if target != "":
				chain.append(target)
		elif cv is String:
			chain.append(str(cv))

	var ability := _ability_kind(raw)
	var role_button := str(role.get("button", "none"))
	var requires_down := _truth(raw, ["requiresDown", "requires_down"], bool(role.get("requires_down", false)))
	var requires_forward := _truth(raw, ["requiresForward", "requires_forward"], bool(role.get("requires_forward", false)))
	var air_ok := _truth(raw, ["airOk", "air_ok"], bool(role.get("air_attack", false)))
	var ground_ok := _truth(raw, ["groundOk", "ground_ok"], not bool(role.get("air_attack", false)))
	var air_attack := _truth(raw, ["airAttack", "air_attack"], bool(role.get("air_attack", false)))
	var kind := _text(raw, ["kind"], "special" if role_button.begins_with("special") else ("ultimate" if role_button == "ultimate" else "normal"))
	if role_button == "ultimate":
		kind = "ultimate"
	var counter_window: Array = _list(raw, ["counterWindow", "counter_window"])
	if counter_window.is_empty() and ability == "counter":
		counter_window = [maxi(1, startup - 2), startup + active + 2]
	var invuln: Array = _list(raw, ["invuln"])
	var chain_window: Array = _list(raw, ["chainWindow", "chain_window"])
	if chain_window.is_empty() and not chain.is_empty():
		# The schema does not author a chain window; FighterSim derives the same
		# fallback ([startup - 1, duration]) so the CPU's chain press lands inside
		# the window the simulation actually accepts.
		chain_window = [maxi(1, first_start - 1), duration]
	var lunge_distance := 0.0
	if not lunge.is_empty():
		lunge_distance = _num(lunge, ["speed"], 0.0) * float(_int(lunge, ["ticks"], 0)) / 60.0

	return {
		"id": id,
		"name": _text(raw, ["name"], id),
		"kind": kind,
		"button": role_button,
		"button_mask": int(role.get("button_mask", 0)),
		"startup": first_start,
		"active": maxi(1, last_end - first_start + 1),
		"recovery": maxi(0, duration - last_end),
		"duration": duration,
		"cooldown": _int(raw, ["cooldownTicks", "cooldown_ticks", "cooldown"], 0),
		"cost": _int(raw, ["energyCost", "energy_cost", "cost"], 0),
		"reach": reach,
		"max_hit_y": max_hit_y,
		"min_hit_y": 0.0 if min_hit_y == INF else min_hit_y,
		"hit_levels": levels,
		"windows": windows,
		"launch": is_launch,
		"damage": damage,
		"total_damage": total_damage,
		"guard_damage": guard_damage,
		"knockback_z": knockback_z,
		"knockback_z_signed": knockback_z_signed,
		"ability": ability,
		"air_ok": air_ok,
		"ground_ok": ground_ok,
		"requires_down": requires_down,
		"requires_forward": requires_forward,
		"air_attack": air_attack,
		"invuln": invuln,
		"counter_window": counter_window,
		"chain": chain,
		"chain_window": chain_window,
		"lunge": lunge,
		"lunge_distance": lunge_distance,
		"hitstun": _int(raw, ["hitstun"], 12),
		"blockstun": _int(raw, ["blockstun"], 8),
		"knockdown": knockdown,
	}


static func _lunge_travel_at(lunge: Dictionary, tick: int) -> float:
	if lunge.is_empty():
		return 0.0
	var start := _int(lunge, ["tick"], 0)
	var span := _int(lunge, ["ticks"], 0)
	var elapsed := mini(maxi(tick - start, 0), span)
	return _num(lunge, ["speed"], 0.0) * float(elapsed) / 60.0


# ---------------------------------------------------------------------------
# Fallback kit
# ---------------------------------------------------------------------------

## Schema-shaped generic fighter used when no definition has been supplied yet
## (early integration / unit tests before W5 JSON lands). Only reach, frame data
## and ability kinds matter to the AI; the rig never reads this.
static func _mk_move(
	id: String, name: String, kind: String, startup: int, active: int,
	recovery: int, damage: int, hit_level: String, off_x: float, off_y: float,
	radius: float, guard: int, ability: Variant = null, air_ok: bool = false,
) -> Dictionary:
	return {
		"id": id, "name": name, "kind": kind, "startup": startup,
		"active": active, "recovery": recovery,
		"duration": startup + active + recovery, "damage": damage,
		"reach": off_x + radius, "hitLevel": hit_level,
		"hitOffsetX": off_x, "hitOffsetY": off_y, "hitRadius": radius,
		"hitstun": 12, "blockstun": 8, "hitstop": 4, "guardDamage": guard,
		"knockback": {"x": 2.2, "y": 0.0, "z": 0.0},
		"launch": false, "knockdown": false, "chains": [],
		"energyCost": 0, "cooldownTicks": 0,
		"airOk": air_ok, "groundOk": not air_ok, "ability": ability,
		"motion": "jab",
	}


static func fallback_definition() -> Dictionary:
	var jab: Dictionary = _mk_move("generic_n0", "Jab", "normal", 5, 4, 16, 30, "mid", 0.8, 1.1, 0.42, 6, null, false)
	var n1: Dictionary = _mk_move("generic_n1", "Cross", "normal", 6, 4, 18, 34, "mid", 0.85, 1.15, 0.42, 7)
	var n2: Dictionary = _mk_move("generic_n2", "Finisher", "normal", 9, 5, 24, 44, "mid", 0.95, 1.2, 0.46, 9)
	var heavy: Dictionary = _mk_move("generic_n3", "Heavy", "normal", 12, 5, 24, 70, "mid", 1.05, 1.25, 0.5, 12)
	var fwd: Dictionary = _mk_move("generic_n4", "Forward Heavy", "normal", 14, 6, 26, 82, "mid", 1.15, 1.2, 0.52, 14)
	var down: Dictionary = _mk_move("generic_n5", "Sweep", "normal", 10, 4, 22, 52, "low", 1.0, 0.55, 0.5, 10)
	var air_l: Dictionary = _mk_move("generic_n6", "Air Light", "normal", 6, 4, 14, 26, "mid", 0.8, 1.2, 0.4, 5, null, true)
	var air_h: Dictionary = _mk_move("generic_n7", "Air Heavy", "normal", 10, 5, 20, 60, "overhead", 0.9, 1.3, 0.5, 10, null, true)
	jab["chains"] = [
		{"target": "generic_n1", "requiresForward": false, "requiresDown": false},
		{"target": "generic_n2", "requiresForward": false, "requiresDown": false},
	]
	heavy["launch"] = true
	fwd["launch"] = true
	n2["launch"] = true
	var beam: Dictionary = _mk_move("generic_s0", "Beam", "special", 12, 4, 24, 55, "mid", 1.1, 1.1, 0.5, 8, {"kind": "projectile"})
	beam["energyCost"] = 25
	beam["cooldownTicks"] = 90
	var rush: Dictionary = _mk_move("generic_s1", "Rush", "special", 10, 5, 28, 80, "mid", 1.2, 1.15, 0.5, 14, {"kind": "rush"})
	rush["energyCost"] = 30
	rush["cooldownTicks"] = 120
	rush["lunge"] = {"tick": 4, "ticks": 14, "speed": 16.0}
	var zone: Dictionary = _mk_move("generic_s2", "Zone", "special", 16, 3, 26, 60, "mid", 0.9, 1.0, 0.5, 10, {"kind": "zone"})
	zone["energyCost"] = 35
	zone["cooldownTicks"] = 150
	var counter: Dictionary = _mk_move("generic_s3", "Counter", "special", 4, 14, 20, 40, "mid", 0.9, 1.1, 0.5, 8, {"kind": "counter"})
	counter["energyCost"] = 20
	counter["cooldownTicks"] = 120
	counter["counterWindow"] = [2, 20]
	var ultimate: Dictionary = _mk_move("generic_ult", "Limit Break", "ultimate", 20, 6, 34, 220, "unblockable", 1.0, 1.2, 0.6, 20, {"kind": "ultimate"})
	ultimate["energyCost"] = 100
	ultimate["cooldownTicks"] = 1500
	return {
		"id": "generic",
		"universe": "generic",
		"name": "Generic",
		"archetype": "balanced",
		"stats": {
			"maxHealth": 1000, "walkSpeed": 3.2, "runSpeed": 6.4, "jumpSpeed": 11.5,
			"airSpeed": 4.2, "weight": 1.0, "damageMultiplier": 1.0, "energyRegen": 0.05,
		},
		"style": {},
		"normalSet": {
			"lightChain": ["generic_n0", "generic_n1", "generic_n2"],
			"heavy": "generic_n3",
			"forwardHeavy": "generic_n4",
			"downHeavy": "generic_n5",
			"airLight": "generic_n6",
			"airHeavy": "generic_n7",
		},
		"specials": ["generic_s0", "generic_s1", "generic_s2", "generic_s3"],
		"ultimate": "generic_ult",
		"moves": [jab, n1, n2, heavy, fwd, down, air_l, air_h, beam, rush, zone, counter, ultimate],
		"forms": [],
		"unlockCost": 0,
	}
