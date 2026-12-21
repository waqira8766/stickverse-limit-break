class_name Rng
extends RefCounted
## Deterministic xorshift128 PRNG — exact port of src/core/Rng.ts.
## Every simulation subsystem forks the match seed; randi()/randf() never
## enter the tick loop. GDScript ints are 64-bit, so every 32-bit wrap the TS
## version gets for free is an explicit & 0xffffffff here.

const DEFAULT_SEED := 0x51c75e12

var _s0: int = 0
var _s1: int = 0
var _s2: int = 0
var _s3: int = 0


func _init(seed: Variant = DEFAULT_SEED) -> void:
	var n := 0
	if seed is String:
		n = hash_text(seed)
	else:
		n = int(seed) & 0xffffffff
		if n == 0:
			n = 0x9e3779b9
	_s0 = n
	if _s0 == 0:
		_s0 = 0x9e3779b9
	_s1 = (n ^ 0x243f6a88) & 0xffffffff
	if _s1 == 0:
		_s1 = 0x85a308d3
	_s2 = (n ^ 0xb7e15162) & 0xffffffff
	if _s2 == 0:
		_s2 = 0x13198a2e
	_s3 = (n ^ 0xdeadbeef) & 0xffffffff
	if _s3 == 0:
		_s3 = 0x03707344
	for i in 8:
		next_uint()


## FNV-1a 32-bit string hash, matching Rng.hash in the TS core.
static func hash_text(text: String) -> int:
	var h := 0x811c9dc5
	for i in text.length():
		h = h ^ text.unicode_at(i)
		h = (h * 0x01000193) & 0xffffffff
	return h


func next_uint() -> int:
	var t := _s3
	var s := _s0
	_s3 = _s2
	_s2 = _s1
	_s1 = s
	t = (t ^ ((t << 11) & 0xffffffff)) & 0xffffffff
	t = (t ^ (t >> 8)) & 0xffffffff
	_s0 = (t ^ s ^ (s >> 19)) & 0xffffffff
	return _s0


## Uniform float in [0, 1).
func next() -> float:
	return float(next_uint()) / 4294967296.0


## Uniform float in [min, max).
func range(min_value: float, max_value: float) -> float:
	return min_value + (max_value - min_value) * next()


## Uniform int in [min_inclusive, max_exclusive).
func int_in(min_inclusive: int, max_exclusive: int) -> int:
	var span := maxi(1, max_exclusive - min_inclusive)
	return min_inclusive + (next_uint() % span)


func chance(probability: float) -> bool:
	return next() < probability


func pick(items: Array) -> Variant:
	return items[int_in(0, items.size())]


## Fork a derived stream (physics/VFX/AI) without advancing this one's outputs.
func derive(salt: int) -> Rng:
	return Rng.new(int(next_uint()) ^ salt)
