class_name AnimHash
extends RefCounted
## Deterministic 32-bit hashing — exact port of the helpers in
## src/fighters/roster/PoseLibrary.ts (hashString / hash32 / seededUnit /
## jitter / round).
##
## GDScript ints are 64-bit, so every wrap JS gets for free from Math.imul or
## from `>>> 0` needs an explicit & 0xffffffff mask here. There is no
## randomness anywhere in the animation pipeline: all per-fighter variation is
## a pure function of (fighter id, salt).

const FNV_OFFSET := 0x811c9dc5
const FNV_PRIME := 0x01000193
const GOLDEN32 := 0x9e3779b1


## FNV-1a over UTF-16 code units, matching Rng.hash_text / hashString().
static func fnv1a(text: String) -> int:
	var h := FNV_OFFSET
	for i in text.length():
		h = (h ^ text.unicode_at(i)) & 0xffffffff
		h = (h * FNV_PRIME) & 0xffffffff
	return h


## Stable 32-bit avalanche hash used as a tiny deterministic PRNG.
static func hash32(value: int) -> int:
	var x := value & 0xffffffff
	x = ((x ^ (x >> 16)) * 0x7feb352d) & 0xffffffff
	x = ((x ^ (x >> 15)) * 0x846ca68b) & 0xffffffff
	x = (x ^ (x >> 16)) & 0xffffffff
	return x


## Deterministic unit float in [0, 1) for a seed/salt pair.
## `seed` and `salt` accept String or int, mirroring seededUnit().
static func seeded_unit(seed: Variant = "", salt: Variant = 0) -> float:
	var base := 0
	if seed is String:
		base = fnv1a(seed)
	else:
		base = int(seed) & 0xffffffff
	var extra := 0
	if salt is String:
		extra = fnv1a(salt)
	else:
		# Math.imul(salt + 1, 0x9e3779b1) — 32-bit wrap, signed result masked.
		extra = ((int(salt) + 1) * GOLDEN32) & 0xffffffff
	return float(hash32((base ^ extra) & 0xffffffff)) / 4294967296.0


## Unit float from an already-computed seed hash and a salt hash. Hot-path
## variant used by the pose library so a pose pays for one FNV pass, not 84.
static func seeded_unit_from_base(base: int, salt_hash: int) -> float:
	return float(hash32((base ^ salt_hash) & 0xffffffff)) / 4294967296.0


## Signed jitter from precomputed hashes, same math as jitter().
static func jitter_from_base(base: int, salt_hash: int, amount: float = 1.0) -> float:
	return (seeded_unit_from_base(base, salt_hash) * 2.0 - 1.0) * amount


## Signed jitter in degrees (or root units), deterministic for seed + salt.
static func jitter(seed: String, salt: Variant = 0, amount: float = 1.0) -> float:
	return (seeded_unit(seed, salt) * 2.0 - 1.0) * amount


## JS Math.round() equivalence (half rounds toward +inf), used so derived
## profiles stay bit-comparable with the TS build.
static func rounded(value: float, digits: int = 2) -> float:
	var p := pow(10.0, float(digits))
	return floor(value * p + 0.5) / p


## Small non-negative integer from a text key, for clip length spreads.
static func hash_index(text: String, mod: int) -> int:
	if mod <= 0:
		return 0
	return fnv1a(text) % mod
