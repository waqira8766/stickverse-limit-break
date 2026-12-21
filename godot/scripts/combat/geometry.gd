class_name CombatGeometry
extends RefCounted
## Deterministic hit geometry — exact port of src/combat/geometry.ts and
## sphereCapsuleHit from src/core/math.ts.
##
## Pure static math: no nodes, no scene tree, no Rng, no clock. The browser
## build is the reference; keep the capsule segments, the closest-overlap
## selection and the 0.6 impact-point pull-back identical or hit outcomes
## desync from the TS replays.
##
## Axes: x is the fight axis (mirrors with facing), y is up, z is cosmetic
## depth. Facing is 1 or -1; any value >= 0 counts as 1 (TS type is 1|-1).
## Hurtbox dictionaries use keys x, y, z, radius, half_height.

## Hurt capsule stacks, local to the fighter origin. Ported verbatim.
const STANDING_HURTBOXES := [
	{"x": 0.0, "y": 1.49, "z": 0.0, "radius": 0.25, "half_height": 0.15},
	{"x": 0.0, "y": 1.14, "z": 0.0, "radius": 0.29, "half_height": 0.28},
	{"x": 0.0, "y": 0.55, "z": 0.0, "radius": 0.24, "half_height": 0.36},
]

const CROUCHING_HURTBOXES := [
	{"x": 0.0, "y": 1.12, "z": 0.0, "radius": 0.24, "half_height": 0.14},
	{"x": 0.0, "y": 0.76, "z": 0.0, "radius": 0.30, "half_height": 0.28},
	{"x": 0.0, "y": 0.34, "z": 0.0, "radius": 0.27, "half_height": 0.24},
]

const KNOCKDOWN_HURTBOXES := [
	{"x": 0.0, "y": 0.32, "z": 0.0, "radius": 0.29, "half_height": 0.22},
	{"x": 0.45, "y": 0.26, "z": 0.0, "radius": 0.22, "half_height": 0.18},
]

## Combo scaling table — byte-identical to FIGHT.comboScaling in
## src/core/constants.ts. Index = hits already landed in the combo.
const COMBO_SCALING := [
	1.0, 0.94, 0.88, 0.82, 0.77, 0.72, 0.68, 0.64, 0.6, 0.56,
	0.52, 0.49, 0.46, 0.43, 0.4, 0.38, 0.36, 0.34, 0.32, 0.3,
]


## Deterministic sphere vs vertical capsule. TS parity: the capsule segment is
## clamped in Y only, radius sum inclusive (<=), no epsilon.
static func sphere_capsule_hit(
	sphere_x: float,
	sphere_y: float,
	sphere_z: float,
	sphere_radius: float,
	capsule_x: float,
	capsule_y: float,
	capsule_z: float,
	capsule_half_height: float,
	capsule_radius: float
) -> bool:
	var closest_y := clampf(sphere_y, capsule_y - capsule_half_height, capsule_y + capsule_half_height)
	var dx := sphere_x - capsule_x
	var dy := sphere_y - closest_y
	var dz := sphere_z - capsule_z
	var rr := sphere_radius + capsule_radius
	return dx * dx + dy * dy + dz * dz <= rr * rr


## World-space hurt capsules for a HurtState-shaped dictionary.
## `airborne` is accepted for call-site parity but does not change the stack:
## the TS build reuses standing capsules for jumps (presentation-only lean).
static func hurtboxes_for(state: Dictionary) -> Array[Dictionary]:
	var source: Array = STANDING_HURTBOXES
	if bool(state.get("knockdown", false)):
		source = KNOCKDOWN_HURTBOXES
	elif bool(state.get("crouching", false)):
		source = CROUCHING_HURTBOXES
	var ox := float(state.get("x", 0.0))
	var oy := float(state.get("y", 0.0))
	var oz := float(state.get("z", 0.0))
	var boxes: Array[Dictionary] = []
	for entry in source:
		var box: Dictionary = entry
		boxes.append({
			"x": ox + float(box["x"]),
			"y": oy + float(box["y"]),
			"z": oz + float(box["z"]),
			"radius": float(box["radius"]),
			"half_height": float(box["half_height"]),
		})
	return boxes


## Facing-mirrored attack offset. Only the forward (x) component flips; height
## and depth stay in fighter space. TS: offset[0] * facing.
static func mirror_offset(offset: Vector3, facing: int) -> Vector3:
	var dir := 1.0 if facing >= 0 else -1.0
	return Vector3(offset.x * dir, offset.y, offset.z)


## World-space attack sphere as {x, y, z, radius} (TS attackSphere shape).
static func attack_sphere(
	offset: Vector3,
	radius: float,
	fighter_x: float,
	fighter_y: float,
	fighter_z: float,
	facing: int
) -> Dictionary:
	var dir := 1.0 if facing >= 0 else -1.0
	return {
		"x": fighter_x + offset.x * dir,
		"y": fighter_y + offset.y,
		"z": fighter_z + offset.z,
		"radius": radius,
	}


## Sphere vs every capsule in the defender stack. Returns the impact point of
## the capsule with the smallest overlap (deepest penetration, TS `closest`
## selection) or null on a whiff. Point is pulled 0.6 radius back from the
## sphere centre toward that capsule's centre.
static func test_attack(
	offset: Vector3,
	radius: float,
	attacker_x: float,
	attacker_y: float,
	attacker_z: float,
	facing: int,
	defender: Dictionary
) -> Variant:
	var sphere := attack_sphere(offset, radius, attacker_x, attacker_y, attacker_z, facing)
	var sphere_x: float = sphere["x"]
	var sphere_y: float = sphere["y"]
	var sphere_z: float = sphere["z"]
	var sphere_radius: float = sphere["radius"]
	var closest: Variant = null
	var closest_overlap := INF
	for box in hurtboxes_for(defender):
		if not sphere_capsule_hit(
			sphere_x, sphere_y, sphere_z, sphere_radius,
			float(box["x"]), float(box["y"]), float(box["z"]),
			float(box["half_height"]), float(box["radius"])
		):
			continue
		var dx := sphere_x - float(box["x"])
		var dy := sphere_y - float(box["y"])
		var dz := sphere_z - float(box["z"])
		var length := sqrt(dx * dx + dy * dy + dz * dz)
		if length == 0.0:
			length = 1.0
		var overlap := sphere_radius + float(box["radius"]) - length
		if overlap < closest_overlap:
			closest_overlap = overlap
			closest = {
				"x": sphere_x - (dx / length) * sphere_radius * 0.6,
				"y": sphere_y - (dy / length) * sphere_radius * 0.6,
				"z": sphere_z - (dz / length) * sphere_radius * 0.6,
			}
	return closest


## Block height rules (TS parity). Standing guard loses to lows; crouch guard
## loses to overheads. Unblockable always lands.
static func is_blocked(hit_level: StringName, crouching: bool) -> bool:
	match hit_level:
		&"unblockable":
			return false
		&"low":
			return crouching
		&"overhead":
			return not crouching
		_:
			return true


## Height-level reachability: can an attack of this level threaten a defender
## in this posture at all? Separate from guard (`is_blocked`): this models
## whiffs, guard models damage. "high" is a head-level strike (anti-air), an
## extension over the TS levels for data that uses it.
static func level_reaches(
	hit_level: StringName,
	crouching: bool,
	airborne: bool,
	knockdown: bool
) -> bool:
	match hit_level:
		&"unblockable":
			return true
		&"low":
			# Sweeps stay under jumpers and cannot touch a downed body.
			return not airborne and not knockdown
		&"high":
			# Head-height strikes sail over crouchers and downed bodies.
			return not crouching and not knockdown
		&"overhead":
			return not knockdown
		_:
			# mid and unknown levels reach every posture (TS hurtbox parity).
			return true


## Convenience wrapper for HurtState-shaped dictionaries.
static func level_reaches_state(hit_level: StringName, defender: Dictionary) -> bool:
	return level_reaches(
		hit_level,
		bool(defender.get("crouching", false)),
		bool(defender.get("airborne", false)),
		bool(defender.get("knockdown", false))
	)


## Combo-scaled damage with the 1-damage floor. TS: max(1, round(...)).
static func scaled_damage(
	base: float,
	combo_hits: int,
	scaling_table: Array,
	attacker_multiplier: float = 1.0
) -> int:
	if scaling_table.is_empty():
		# TS reads scalingTable[-1] (undefined) and falls back to ?? 0.3.
		return maxi(1, roundi(base * 0.3 * attacker_multiplier))
	var idx := clampi(combo_hits, 0, scaling_table.size() - 1)
	return maxi(1, roundi(base * float(scaling_table[idx]) * attacker_multiplier))


## Symmetric body push-out in the x/z plane (TS pushOut). No-op when already
## separated or exactly stacked (distance < 0.0001 avoids a zero normal).
static func push_out(
	ax: float,
	az: float,
	bx: float,
	bz: float,
	radius: float
) -> Dictionary:
	var dx := bx - ax
	var dz := bz - az
	var dist := sqrt(dx * dx + dz * dz)
	if dist >= radius * 2.0 or dist < 0.0001:
		return {"ax": ax, "az": az, "bx": bx, "bz": bz}
	var overlap := radius * 2.0 - dist
	var nx := dx / dist
	var nz := dz / dist
	return {
		"ax": ax - nx * overlap * 0.5,
		"az": az - nz * overlap * 0.5,
		"bx": bx + nx * overlap * 0.5,
		"bz": bz + nz * overlap * 0.5,
	}
