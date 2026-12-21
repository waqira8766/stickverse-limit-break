class_name MoveDef
extends RefCounted
## Data-driven move definition — port of src/combat/MoveTypes.ts reshaped to the
## single-window JSON schema in godot/CONTRACTS.md.
##
## Timing is integer ticks at 60 Hz, measured from move start (tick 0).
##   startup ticks:   [0, startup)
##   active ticks:    [startup, startup + active)
##   recovery ticks:  [startup + active, duration)
## A move is only hittable inside its active window; `duration` always includes
## the recovery tail so frame advantage can be derived without extra data.
##
## Instances are built by MoveDef.from_dict() or MoveLoader and treated as
## immutable after construction. Getter-only surface keeps the sim deterministic
## (no system mutates frame data mid-match).
##
## Optional exported extras are preserved for presentation and combat consumers:
## hits[] windows (barrages keep every hit), invuln/counterWindow/chainWindow
## tick pairs and the lunge impulse. A variant of an `Object._get` bridge exposes
## these under the JSON field names for duck-typed readers (Arbiter._field).

enum MoveState { INACTIVE, STARTUP, ACTIVE, RECOVERY }
enum MoveKind { NORMAL, SPECIAL, ULTIMATE }

## World-space hit sphere for this move's active window. The helper exists so
## arbiter, AI and VFX all derive the same centre from one place: only the
## forward offset mirrors with facing (TS attackSphere rule).
class HitboxWindow extends RefCounted:
	var offset: Vector3 = Vector3.ZERO
	var radius: float = 0.3
	var start_tick: int = 0
	## Inclusive end frame (display convention); getters use exclusive windows.
	var end_tick: int = 0

	func _init(
		p_offset: Vector3 = Vector3.ZERO,
		p_radius: float = 0.3,
		p_start_tick: int = 0,
		p_end_tick: int = 0
	) -> void:
		offset = p_offset
		radius = p_radius
		start_tick = p_start_tick
		end_tick = p_end_tick

	## World-space centre: x offset * facing, y/z in fighter space.
	func world_center(attacker_x: float, attacker_y: float, attacker_z: float, facing: int) -> Vector3:
		var dir := 1.0 if facing >= 0 else -1.0
		return Vector3(
			attacker_x + offset.x * dir,
			attacker_y + offset.y,
			attacker_z + offset.z
		)

	## {x, y, z, radius} for CombatGeometry.test_attack-style calls.
	func sphere(attacker_x: float, attacker_y: float, attacker_z: float, facing: int) -> Dictionary:
		var center := world_center(attacker_x, attacker_y, attacker_z, facing)
		return {"x": center.x, "y": center.y, "z": center.z, "radius": radius}

	func active_at(tick: int) -> bool:
		return end_tick >= start_tick and tick >= start_tick and tick <= end_tick

	func duration_ticks() -> int:
		return maxi(0, end_tick - start_tick + 1)


var _id: StringName = &""
var _move_name: String = ""
var _kind: int = MoveKind.NORMAL
var _startup: int = 0
var _active: int = 0
var _recovery: int = 0
var _duration: int = 0
var _damage: float = 0.0
var _reach: float = 0.0
var _hit_level: StringName = &"mid"
var _hit_offset: Vector3 = Vector3.ZERO
var _hit_radius: float = 0.3
var _hitstun: int = 0
var _blockstun: int = 0
var _hitstop: int = 0
var _guard_damage: int = 0
var _knockback: Vector2 = Vector2.ZERO
var _launch: bool = false
var _knockdown: bool = false
var _chains: Array[Dictionary] = []
var _chain_targets: Array[StringName] = []
var _energy_cost: int = 0
var _cooldown_ticks: int = 0
var _air_ok: bool = false
var _ground_ok: bool = true
## Null or an ability dictionary per the CONTRACTS schema (kind, element,
## damage, speed, radius, ...). AbilitySystem owns interpretation.
var _ability: Variant = null
var _motion: StringName = &""
var _description: String = ""
var _impact: StringName = &"fist"
var _animation: StringName = &""
var _button: StringName = &""
var _input_text: String = ""
var _total_hits: int = 1
## Raw exported hit array (multiple windows for barrages). Empty means the move
## is single-window and get_hits() synthesizes from the flattened fields.
var _hits: Array[Dictionary] = []
var _synthetic_hits: Array[Dictionary] = []
var _chain_window: Array = []
var _invuln: Array = []
var _counter_window: Array = []
var _lunge: Dictionary = {}
var _hitbox: HitboxWindow = null


## Parse one JSON move object. Missing timing fields are derived so a partially
## exported roster still yields executable moves; malformed values fall back to
## neutral defaults (validate() reports what is unusable).
static func from_dict(data: Dictionary, fallback_id: StringName = &"") -> MoveDef:
	var move := MoveDef.new()
	move._id = _as_string_name(data, "id", fallback_id)
	if move._id == &"":
		move._id = _as_string_name(data, "name", &"")
	move._move_name = _as_text(data, "name", String(move._id))
	move._kind = _kind_from_text(_as_text(data, "kind", "normal"))

	# Timing: derive whichever of duration/recovery is absent, then clamp.
	# CONTRACTS recovery = duration - startup - active (ticks after the last
	# active frame). The TS moveRecovery() helper subtracts the inclusive end
	# tick instead, one higher; the exporter always emits recovery, so this
	# fallback follows the schema.
	var startup := _as_int(data, "startup", 0)
	var active := _as_int(data, "active", 0)
	var recovery := _as_int(data, "recovery", -1)
	var duration := _as_int(data, "duration", -1)
	if duration < 0:
		duration = startup + active + maxi(0, recovery)
	if recovery < 0:
		recovery = duration - startup - active
	move._startup = maxi(0, startup)
	move._active = maxi(0, active)
	move._duration = maxi(0, duration)
	move._recovery = maxi(0, recovery)

	move._damage = _as_float(data, "damage", 0.0)
	move._reach = _as_float(data, "reach", 0.0)
	move._hit_level = _as_string_name(data, "hitLevel", &"mid")
	move._hit_offset = _read_offset(data)
	move._hit_radius = maxf(0.0, _as_float(data, "hitRadius", 0.3))
	move._hitstun = _as_int(data, "hitstun", 0)
	move._blockstun = _as_int(data, "blockstun", 0)
	move._hitstop = _as_int(data, "hitstop", 0)
	move._guard_damage = _as_int(data, "guardDamage", 0)
	move._knockback = _read_knockback(data)
	move._launch = _as_bool(data, "launch", false)
	move._knockdown = _as_bool(data, "knockdown", false)
	move._energy_cost = _as_int(data, "energyCost", 0)
	move._cooldown_ticks = _as_int(data, "cooldownTicks", 0)
	move._air_ok = _as_bool(data, "airOk", false)
	move._ground_ok = _as_bool(data, "groundOk", true)
	move._motion = _as_string_name(data, "motion", &"")
	move._description = _as_text(data, "description", "")
	move._impact = _as_string_name(data, "impact", &"fist")
	move._animation = _as_string_name(data, "animation", &"")
	if move._animation == &"":
		move._animation = move._motion
	move._button = _as_string_name(data, "button", &"")
	move._input_text = _as_text(data, "input", "")
	move._total_hits = maxi(1, _as_int(data, "totalHits", 1))
	move._hits = _read_hits(data, String(move._id))
	move._chain_window = _read_int_pair(data.get("chainWindow", null))
	move._invuln = _read_int_pair(data.get("invuln", null))
	move._counter_window = _read_int_pair(data.get("counterWindow", null))
	move._lunge = _read_lunge(data.get("lunge", null))

	var ability_value: Variant = data.get("ability", null)
	if ability_value is Dictionary:
		var ability_dict: Dictionary = ability_value
		move._ability = ability_dict.duplicate(true)

	move._chains = _read_chains(data)
	for chain in move._chains:
		var target := StringName(chain["target"])
		if target != &"" and not move._chain_targets.has(target):
			move._chain_targets.append(target)

	return move


## Switch-style height profile: per-chain {target, requires_forward,
## requires_down}. A flat string entry (TS chain array) is accepted and
## inherits the move-level requiresForward/requiresDown flags.
static func _read_chains(data: Dictionary) -> Array[Dictionary]:
	var chains: Array[Dictionary] = []
	var default_forward := _as_bool(data, "requiresForward", false)
	var default_down := _as_bool(data, "requiresDown", false)
	var raw: Variant = data.get("chains", null)
	if not raw is Array:
		return chains
	var entries: Array = raw
	for entry in entries:
		if entry is Dictionary:
			var chain: Dictionary = entry
			chains.append({
				"target": _as_string_name(chain, "target", &""),
				"requires_forward": _as_bool(chain, "requiresForward", default_forward),
				"requires_down": _as_bool(chain, "requiresDown", default_down),
			})
		elif entry is String or entry is StringName:
			chains.append({
				"target": StringName(entry),
				"requires_forward": default_forward,
				"requires_down": default_down,
			})
	return chains


## Prefer flattened hitOffsetX/Y/Z; accept a TS-style [forward, height, side]
## array when an early exporter emits one.
static func _read_offset(data: Dictionary) -> Vector3:
	var offset := Vector3(
		_as_float(data, "hitOffsetX", 0.0),
		_as_float(data, "hitOffsetY", 0.0),
		_as_float(data, "hitOffsetZ", 0.0)
	)
	var raw: Variant = data.get("hitOffset", null)
	if raw is Array:
		var values: Array = raw
		if values.size() >= 2:
			offset = Vector3(
				float(values[0]),
				float(values[1]),
				float(values[2]) if values.size() >= 3 else 0.0
			)
	return offset


## Schema form {x, y}; tolerate the TS triple [x, y, z] (z is cosmetic depth).
static func _read_knockback(data: Dictionary) -> Vector2:
	var raw: Variant = data.get("knockback", null)
	if raw is Dictionary:
		var kb: Dictionary = raw
		return Vector2(float(kb.get("x", 0.0)), float(kb.get("y", 0.0)))
	if raw is Array:
		var values: Array = raw
		if values.size() >= 2:
			return Vector2(float(values[0]), float(values[1]))
	return Vector2.ZERO


## Optional multi-window attack array (barrages). Entries are normalized to the
## shape Arbiter.hits_of() consumes (offset as Vector3, knockback as Vector2) so
## exposing `hits` through _get preserves every window instead of collapsing the
## move into its first flat window.
static func _read_hits(data: Dictionary, id_text: String) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var raw: Variant = data.get("hits", null)
	if not raw is Array:
		return hits
	var entries: Array = raw
	for entry in entries:
		if not entry is Dictionary:
			continue
		var hit: Dictionary = entry
		var start := _int_of(hit.get("start", null), 0)
		var end := _int_of(hit.get("end", null), start)
		hits.append({
			"id": "%s_h%d" % [id_text, hits.size()],
			"start": start,
			"end": end,
			"offset": _read_hit_offset(hit),
			"radius": maxf(0.0, _float_of(hit.get("radius", null), 0.3)),
			"damage": _float_of(hit.get("damage", null), 0.0),
			"hit_level": _string_name_of(hit.get("hitLevel", null), &"mid"),
			"hitstun": _int_of(hit.get("hitstun", null), 0),
			"blockstun": _int_of(hit.get("blockstun", null), 0),
			"hitstop": _int_of(hit.get("hitstop", null), 0),
			"knockback": _read_knockback(hit),
			"launch": _bool_of(hit.get("launch", null), false),
			"knockdown": _bool_of(hit.get("knockdown", null), false),
			"guard_damage": _int_of(hit.get("guardDamage", null), 0),
			"impact": _string_name_of(hit.get("impact", null), &"fist"),
		})
	return hits


## Per-hit offset: exported hits use offsetX/Y/Z; a TS-shaped [x, y, z] or
## Vector3 under `offset` is also accepted.
static func _read_hit_offset(hit: Dictionary) -> Vector3:
	var raw: Variant = hit.get("offset", null)
	if raw is Vector3:
		return raw
	var offset := Vector3(
		_float_of(hit.get("offsetX", null), 0.0),
		_float_of(hit.get("offsetY", null), 0.0),
		_float_of(hit.get("offsetZ", null), 0.0)
	)
	if raw is Array:
		var values: Array = raw
		if values.size() >= 2:
			offset = Vector3(
				float(values[0]),
				float(values[1]),
				float(values[2]) if values.size() >= 3 else 0.0
			)
	return offset


## [start, end] tick pair; empty when absent or malformed.
static func _read_int_pair(raw: Variant) -> Array:
	if raw is Array:
		var values: Array = raw
		if values.size() >= 2:
			return [_int_of(values[0], 0), _int_of(values[1], 0)]
	return []


## Lunge impulse block, normalized to snake-case keys. Empty when absent.
static func _read_lunge(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var source: Dictionary = raw
	var lunge := {
		"tick": _int_of(source.get("tick", null), 1),
		"speed": _float_of(source.get("speed", null), 0.0),
		"ticks": _int_of(source.get("ticks", null), 0),
	}
	if source.has("vertical"):
		lunge["vertical"] = _float_of(source.get("vertical", null), 0.0)
	return lunge


# --- config readers (JSON numbers arrive as floats; coerce once here) -------

static func _float_of(value: Variant, fallback: float) -> float:
	match typeof(value):
		TYPE_FLOAT:
			return float(value)
		TYPE_INT:
			return float(value)
		TYPE_STRING, TYPE_STRING_NAME:
			return String(value).to_float()
		_:
			return fallback


static func _int_of(value: Variant, fallback: int) -> int:
	match typeof(value):
		TYPE_FLOAT:
			return roundi(float(value))
		TYPE_INT:
			return int(value)
		TYPE_BOOL:
			return 1 if bool(value) else 0
		TYPE_STRING, TYPE_STRING_NAME:
			return String(value).to_int()
		_:
			return fallback


static func _bool_of(value: Variant, fallback: bool) -> bool:
	if value is bool:
		return bool(value)
	if value is int or value is float:
		return float(value) != 0.0
	if value is String or value is StringName:
		return String(value).to_lower() in ["true", "1", "yes"]
	return fallback


static func _text_of(value: Variant, fallback: String) -> String:
	if value is String or value is StringName:
		return String(value)
	return fallback


static func _string_name_of(value: Variant, fallback: StringName) -> StringName:
	if value is String or value is StringName:
		return StringName(String(value).strip_edges())
	return fallback


static func _as_float(data: Dictionary, key: String, fallback: float) -> float:
	return _float_of(data.get(key, null), fallback)


static func _as_int(data: Dictionary, key: String, fallback: int) -> int:
	return _int_of(data.get(key, null), fallback)


static func _as_bool(data: Dictionary, key: String, fallback: bool) -> bool:
	return _bool_of(data.get(key, null), fallback)


static func _as_text(data: Dictionary, key: String, fallback: String) -> String:
	return _text_of(data.get(key, null), fallback)


static func _as_string_name(data: Dictionary, key: String, fallback: StringName) -> StringName:
	return _string_name_of(data.get(key, null), fallback)


static func _kind_from_text(text: String) -> int:
	match text.to_lower():
		"special":
			return MoveKind.SPECIAL
		"ultimate":
			return MoveKind.ULTIMATE
		_:
			return MoveKind.NORMAL


# --- identity and classification -------------------------------------------

func get_id() -> StringName:
	return _id


func get_move_name() -> String:
	return _move_name


func get_kind() -> int:
	return _kind


func get_kind_name() -> StringName:
	match _kind:
		MoveKind.SPECIAL:
			return &"special"
		MoveKind.ULTIMATE:
			return &"ultimate"
		_:
			return &"normal"


func get_description() -> String:
	return _description


# --- frame data -------------------------------------------------------------

func get_startup() -> int:
	return _startup


func get_active() -> int:
	return _active


func get_recovery() -> int:
	return _recovery


func get_duration() -> int:
	return _duration


## Inclusive hit-frame range [start, end]; start > end when active == 0.
func active_range() -> Vector2i:
	return Vector2i(_startup, _startup + _active - 1)


func is_hit_active(tick: int) -> bool:
	return _active > 0 and tick >= _startup and tick < _startup + _active


## Phase at an absolute move tick (negative or >= duration is INACTIVE).
func state_at(tick: int) -> int:
	if tick < 0 or tick >= _duration:
		return MoveState.INACTIVE
	if tick < _startup:
		return MoveState.STARTUP
	if tick < _startup + _active:
		return MoveState.ACTIVE
	return MoveState.RECOVERY


func get_hitbox() -> HitboxWindow:
	if _hitbox == null:
		_hitbox = HitboxWindow.new(
			_hit_offset,
			_hit_radius,
			_startup,
			_startup + _active - 1
		)
	return _hitbox


# --- offense ---------------------------------------------------------------

func get_damage() -> float:
	return _damage


func get_reach() -> float:
	return _reach


func get_hit_level() -> StringName:
	return _hit_level


func get_hit_offset() -> Vector3:
	return _hit_offset


func get_hit_offset_x() -> float:
	return _hit_offset.x


func get_hit_offset_y() -> float:
	return _hit_offset.y


func get_hit_radius() -> float:
	return _hit_radius


func get_hitstun() -> int:
	return _hitstun


func get_blockstun() -> int:
	return _blockstun


func get_hitstop() -> int:
	return _hitstop


func get_guard_damage() -> int:
	return _guard_damage


func get_knockback() -> Vector2:
	return _knockback


func is_launch() -> bool:
	return _launch


func is_knockdown() -> bool:
	return _knockdown


# --- chains and economy ----------------------------------------------------

## Shared array; callers must treat it as read-only.
func get_chains() -> Array[Dictionary]:
	return _chains


func get_chain_targets() -> Array[StringName]:
	return _chain_targets


func can_chain_into(target: Variant, forward_held: bool, down_held: bool) -> bool:
	var wanted := StringName(String(target))
	for chain in _chains:
		if StringName(chain["target"]) != wanted:
			continue
		if bool(chain["requires_forward"]) and not forward_held:
			continue
		if bool(chain["requires_down"]) and not down_held:
			continue
		return true
	return false


func get_energy_cost() -> int:
	return _energy_cost


func get_cooldown_ticks() -> int:
	return _cooldown_ticks


func is_air_ok() -> bool:
	return _air_ok


func is_ground_ok() -> bool:
	return _ground_ok


## Null or the ability dictionary (kind, element, damage, speed, ...).
func get_ability() -> Variant:
	return _ability


func get_motion() -> StringName:
	return _motion


## VFX/audio profile key from the exported move ("fist", "slash", ...).
func get_impact() -> StringName:
	return _impact


## Presentation clip id (W7); falls back to the motion tag when absent at load.
func get_animation() -> StringName:
	return _animation


func get_button() -> StringName:
	return _button


func get_input_text() -> String:
	return _input_text


func get_total_hits() -> int:
	return maxi(_total_hits, _hits.size())


## Attack windows in tick order. Always at least one entry: moves exported
## without a hits[] array synthesize a single window from the flat fields.
## Shared array — treat as read-only.
func get_hits() -> Array[Dictionary]:
	if not _hits.is_empty():
		return _hits
	if _synthetic_hits.is_empty():
		_synthetic_hits.append({
			"id": "%s_h0" % String(_id),
			"start": _startup,
			"end": _startup + _active - 1,
			"offset": _hit_offset,
			"radius": _hit_radius,
			"damage": _damage,
			"hit_level": _hit_level,
			"hitstun": _hitstun,
			"blockstun": _blockstun,
			"hitstop": _hitstop,
			"knockback": _knockback,
			"launch": _launch,
			"knockdown": _knockdown,
			"guard_damage": _guard_damage,
			"impact": _impact,
		})
	return _synthetic_hits


func has_multi_hits() -> bool:
	return _hits.size() > 1


## [start, end] tick window or [] when the exporter omitted it.
func get_chain_window() -> Array:
	return _chain_window


## Invulnerability tick window ([start, end]) or [].
func get_invuln() -> Array:
	return _invuln


## Counter/reflect tick window ([start, end]) or [].
func get_counter_window() -> Array:
	return _counter_window


## Empty Dictionary when the move has no lunge impulse.
func get_lunge() -> Dictionary:
	return _lunge


func is_invulnerable_at(tick: int) -> bool:
	return _in_window(_invuln, tick)


func in_counter_window(tick: int) -> bool:
	return _in_window(_counter_window, tick)


func in_chain_window(tick: int) -> bool:
	return _in_window(_chain_window, tick)


static func _in_window(window: Array, tick: int) -> bool:
	return window.size() >= 2 and tick >= int(window[0]) and tick <= int(window[1])


## Property bridge for duck-typed consumers: Arbiter/Battle read moves through
## Object.get() with schema field names (see arbiter.gd _field), while HUD/AI
## use the typed getters above. Both resolve to the same stored values; unknown
## properties return null so the arbiter's own fallbacks still apply.
func _get(property: StringName) -> Variant:
	match property:
		&"id", &"move_id":
			return _id
		&"name", &"move_name":
			return _move_name
		&"kind", &"move_kind":
			return get_kind_name()
		&"startup":
			return _startup
		&"active":
			return _active
		&"recovery":
			return _recovery
		&"duration":
			return _duration
		&"damage":
			return _damage
		&"reach":
			return _reach
		&"hitLevel", &"hit_level":
			return _hit_level
		&"offset", &"hit_offset":
			return _hit_offset
		&"hitOffsetX", &"hit_offset_x":
			return _hit_offset.x
		&"hitOffsetY", &"hit_offset_y":
			return _hit_offset.y
		&"hitOffsetZ", &"hit_offset_z":
			return _hit_offset.z
		&"radius", &"hitRadius", &"hit_radius":
			return _hit_radius
		&"hitstun":
			return _hitstun
		&"blockstun":
			return _blockstun
		&"hitstop":
			return _hitstop
		&"guardDamage", &"guard_damage":
			return _guard_damage
		&"knockback":
			return _knockback
		&"launch":
			return _launch
		&"knockdown":
			return _knockdown
		&"chains":
			return _chains
		&"energyCost", &"energy_cost", &"cost":
			return _energy_cost
		&"cooldownTicks", &"cooldown_ticks", &"cooldown":
			return _cooldown_ticks
		&"airOk", &"air_ok":
			return _air_ok
		&"groundOk", &"ground_ok":
			return _ground_ok
		&"ability":
			return _ability
		&"motion":
			return _motion
		&"description":
			return _description
		&"impact":
			return _impact
		&"animation":
			return _animation
		&"button":
			return _button
		&"input":
			return _input_text
		&"totalHits", &"total_hits":
			return get_total_hits()
		&"hits", &"windows":
			return get_hits()
		&"chainWindow", &"chain_window":
			return _chain_window
		&"invuln", &"invuln_window":
			return _invuln
		&"counterWindow", &"counter_window":
			return _counter_window
		&"lunge":
			return _lunge
		_:
			return null


# --- validation ------------------------------------------------------------

## Structural checks only (no roster policy). Empty array == usable move.
func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	var id_text := String(_id)
	if _duration <= 0:
		errors.append("%s: duration must be positive" % id_text)
	if _active <= 0:
		errors.append("%s: no active frames" % id_text)
	if _startup + _active > _duration:
		errors.append("%s: hit window %d-%d exceeds duration %d" % [
			id_text, _startup, _startup + _active - 1, _duration,
		])
	if _hits.is_empty():
		if _hit_radius <= 0.0:
			errors.append("%s: hit radius must be > 0" % id_text)
		if _damage <= 0.0:
			errors.append("%s: damage must be > 0" % id_text)
		if _hitstun <= 0:
			errors.append("%s: hitstun must be > 0" % id_text)
	else:
		for hit in _hits:
			var label := "%s/%s" % [id_text, hit["id"]]
			var hit_start := int(hit["start"])
			var hit_end := int(hit["end"])
			if hit_start < 0 or hit_end < hit_start or hit_end >= _duration:
				errors.append("%s: invalid hit window %d-%d for duration %d" % [
					label, hit_start, hit_end, _duration,
				])
			if float(hit["radius"]) <= 0.0:
				errors.append("%s: hit radius must be > 0" % label)
			if float(hit["damage"]) <= 0.0:
				errors.append("%s: damage must be > 0" % label)
			if int(hit["hitstun"]) <= 0:
				errors.append("%s: hitstun must be > 0" % label)
	if not _chain_window.is_empty():
		var chain_start := int(_chain_window[0])
		var chain_end := int(_chain_window[1])
		if chain_start < 0 or chain_end < chain_start or chain_end > _duration:
			errors.append("%s: invalid chain window %d-%d" % [id_text, chain_start, chain_end])
	if _energy_cost < 0 or _cooldown_ticks < 0:
		errors.append("%s: negative energy cost or cooldown" % id_text)
	if not _air_ok and not _ground_ok:
		errors.append("%s: neither air nor ground executable" % id_text)
	for chain in _chains:
		if StringName(chain["target"]) == &"":
			errors.append("%s: chain entry without target" % id_text)
	return errors
