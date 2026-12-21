class_name StateHash
extends RefCounted
## Stable state hashing for replay verification — W38 determinism core.
##
## Scheme: two independent 32-bit FNV-1a passes over a canonical byte encoding
## of the state Dictionary, combined into one signed 64-bit int. A true 64-bit
## FNV-1a would need 64-bit multiply wrap, which is not cleanly defined in
## GDScript arithmetic; two masked 32-bit passes are exact everywhere.
##   - pass A: standard offset basis, bytes forward
##   - pass B: second offset basis, bytes reversed (so the passes are
##     independent, not just differently seeded)
##   - combine: `(A & 0x7fffffff) << 32 | (B ^ A >> 31)` — every output bit is
##     used and the result always fits in a non-negative int64.
##
## Canonical encoding rules (these make hashes platform-stable):
##   - Dictionary keys are SORTED lexicographically; insertion order never
##     affects the hash.
##   - Floats are quantized: round to 1e-4, then to int. Bit-level float drift
##     across platforms never flips a hash; -0.0 and 0.0 hash identically.
##   - Every value carries a type tag, so int 1, float 1.0, bool true and
##     String "1" never collide.
##   - `hash_battle` / `hash_fighter` mix a domain tag first, so identical
##     content in different domains cannot collide.
## State keys are Strings (the FighterSim contract); non-string keys go
## through str(). Unknown value types hash only their type number and push an
## error — sim state per the contracts is scalars / dicts / arrays / vectors.

const _FNV_OFFSET_A := 0x811c9dc5
const _FNV_OFFSET_B := 0x9dc5811c
const _FNV_PRIME := 0x01000193
const _QUANT := 10000.0
const _QUANT_LIMIT := 9.2e18
const _DOMAIN_BATTLE := "battle"
const _DOMAIN_FIGHTER := "fighter"

# Value type tags (canonical stream).
const _TAG_NIL := 0
const _TAG_BOOL := 1
const _TAG_INT := 2
const _TAG_FLOAT := 3
const _TAG_STRING := 4
const _TAG_DICT := 5
const _TAG_ARRAY := 6
const _TAG_UNKNOWN := 7
const _TAG_VECTOR2 := 8
const _TAG_VECTOR3 := 9


## Hash a full battle state Dictionary (fighter sub-states, tick, meters...).
static func hash_battle(battle_state: Dictionary) -> int:
	return _hash_state(battle_state, _DOMAIN_BATTLE)


## Hash one fighter's public state Dictionary (x/y/vx/health/...).
static func hash_fighter(fighter_state: Dictionary) -> int:
	return _hash_state(fighter_state, _DOMAIN_FIGHTER)


static func _hash_state(state: Dictionary, domain: String) -> int:
	var bytes: Array = []
	_append_string(domain, bytes)
	_encode_dict(state, bytes)
	var packed := PackedByteArray(bytes)
	var a := _fnv1a(packed, _FNV_OFFSET_A)
	var b := _fnv1a_reversed(packed, _FNV_OFFSET_B)
	# Fold pass A's dropped high bit into pass B: 64 output bits, no overflow.
	return ((a & 0x7fffffff) << 32) | (b ^ (a >> 31))


# ---------------------------------------------------------------- quantization

## Round to 1e-4 then to int. Sim floats (positions, health, meters) are far
## below the saturation bound; the clamp only keeps the int() conversion
## defined for absurd magnitudes. Non-finite values map to 0 so a stray NaN
## still produces a stable (though meaningless) hash.
static func _quantize(v: float) -> int:
	if is_nan(v) or is_inf(v):
		return 0
	var scaled := v * _QUANT
	if scaled >= _QUANT_LIMIT:
		return 9223372036854775807
	if scaled <= -_QUANT_LIMIT:
		# -(2^63) spelled safely: the bare literal would overflow int64.
		return -9223372036854775807 - 1
	return int(roundf(scaled))


# ------------------------------------------------------------------- encoding

static func _encode_dict(d: Dictionary, out: Array) -> void:
	var keys := d.keys()
	keys.sort()  # lexicographic — insertion order never matters
	_append_i32(keys.size(), out)
	for key in keys:
		_append_string(str(key), out)
		_encode_value(d[key], out)


static func _encode_value(value: Variant, out: Array) -> void:
	match typeof(value):
		TYPE_NIL:
			out.append(_TAG_NIL)
		TYPE_BOOL:
			out.append(_TAG_BOOL)
			out.append(1 if bool(value) else 0)
		TYPE_INT:
			out.append(_TAG_INT)
			_append_i64(int(value), out)
		TYPE_FLOAT:
			out.append(_TAG_FLOAT)
			_append_i64(_quantize(float(value)), out)
		TYPE_STRING, TYPE_STRING_NAME:
			out.append(_TAG_STRING)
			_append_string(String(value), out)
		TYPE_DICTIONARY:
			out.append(_TAG_DICT)
			_encode_dict(value, out)
		TYPE_ARRAY:
			out.append(_TAG_ARRAY)
			var arr: Array = value
			_append_i32(arr.size(), out)
			for item in arr:
				_encode_value(item, out)
		TYPE_VECTOR2:
			out.append(_TAG_VECTOR2)
			var v2: Vector2 = value
			_append_i64(_quantize(v2.x), out)
			_append_i64(_quantize(v2.y), out)
		TYPE_VECTOR3:
			out.append(_TAG_VECTOR3)
			var v3: Vector3 = value
			_append_i64(_quantize(v3.x), out)
			_append_i64(_quantize(v3.y), out)
			_append_i64(_quantize(v3.z), out)
		_:
			push_error("StateHash: unsupported value type %d in state" % typeof(value))
			out.append(_TAG_UNKNOWN)
			_append_i32(typeof(value), out)


## Length-prefixed UTF-8 — self-delimiting, no separator ambiguity.
static func _append_string(s: String, out: Array) -> void:
	var b := s.to_utf8_buffer()
	_append_i32(b.size(), out)
	for i in b.size():
		out.append(b[i])


static func _append_i32(v: int, out: Array) -> void:
	var x := v & 0xffffffff
	for i in 4:
		out.append((x >> (8 * i)) & 0xff)


static func _append_i64(v: int, out: Array) -> void:
	for i in 8:
		# Arithmetic shift on negatives still yields the correct two's
		# complement little-endian bytes once masked.
		out.append((v >> (8 * i)) & 0xff)


# ------------------------------------------------------------------- FNV-1a 32

static func _fnv1a(bytes: PackedByteArray, offset_basis: int) -> int:
	var h := offset_basis
	for i in bytes.size():
		h = ((h ^ bytes[i]) * _FNV_PRIME) & 0xffffffff
	return h


static func _fnv1a_reversed(bytes: PackedByteArray, offset_basis: int) -> int:
	var h := offset_basis
	var n := bytes.size()
	for i in n:
		h = ((h ^ bytes[n - 1 - i]) * _FNV_PRIME) & 0xffffffff
	return h
