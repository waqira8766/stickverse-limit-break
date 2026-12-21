class_name AbilityGeometry
extends RefCounted
## LOCAL FALLBACK combat geometry for the ability layer — port of
## src/combat/geometry.ts (hurtbox tables, sphere/capsule tests) plus
## Battle.sphereTouchesFighter from src/combat/Battle.ts.
##
## W2 owns `godot/scripts/combat/geometry.gd`; it has not landed yet, so the
## ability module ships this private copy to stay buildable and testable.
## When W2's geometry arrives, `AbilitySystem` can delegate here or W2's
## implementation — both must keep these exact tables and predicates, because
## projectile/zone contact results are replay-visible. Until then this file is
## the single source of truth for the ability layer.
##
## All functions are static; nothing here reads timing, RNG or quality settings.

const STANDING_HURTBOXES: Array[Dictionary] = [
	{"x": 0.0, "y": 1.49, "z": 0.0, "radius": 0.25, "half_height": 0.15},
	{"x": 0.0, "y": 1.14, "z": 0.0, "radius": 0.29, "half_height": 0.28},
	{"x": 0.0, "y": 0.55, "z": 0.0, "radius": 0.24, "half_height": 0.36},
]

const CROUCHING_HURTBOXES: Array[Dictionary] = [
	{"x": 0.0, "y": 1.12, "z": 0.0, "radius": 0.24, "half_height": 0.14},
	{"x": 0.0, "y": 0.76, "z": 0.0, "radius": 0.30, "half_height": 0.28},
	{"x": 0.0, "y": 0.34, "z": 0.0, "radius": 0.27, "half_height": 0.24},
]

const KNOCKDOWN_HURTBOXES: Array[Dictionary] = [
	{"x": 0.0, "y": 0.32, "z": 0.0, "radius": 0.29, "half_height": 0.22},
	{"x": 0.45, "y": 0.26, "z": 0.0, "radius": 0.22, "half_height": 0.18},
]


## Sphere-vs-vertical-capsule overlap — exact port of src/core/math.ts
## sphereCapsuleHit. Pure: no floats from frame time or presets in here.
static func sphere_capsule_hit(
	sphere_x: float,
	sphere_y: float,
	sphere_z: float,
	sphere_r: float,
	capsule_x: float,
	capsule_y: float,
	capsule_z: float,
	capsule_half_height: float,
	capsule_r: float,
) -> bool:
	var closest_y := clampf(sphere_y, capsule_y - capsule_half_height, capsule_y + capsule_half_height)
	var dx := sphere_x - capsule_x
	var dy := sphere_y - closest_y
	var dz := sphere_z - capsule_z
	var rr := sphere_r + capsule_r
	return dx * dx + dy * dy + dz * dz <= rr * rr


## Hurtbox capsules for a hurt state dict {x, y, z, crouching, airborne,
## knockdown}. Mirrors hurtboxesFor() — offsets are added to the body origin.
static func hurtboxes_for(state: Dictionary) -> Array[Dictionary]:
	var base: Array[Dictionary] = STANDING_HURTBOXES
	if state.get("knockdown", false):
		base = KNOCKDOWN_HURTBOXES
	elif state.get("crouching", false):
		base = CROUCHING_HURTBOXES
	var out: Array[Dictionary] = []
	var sx := float(state.get("x", 0.0))
	var sy := float(state.get("y", 0.0))
	var sz := float(state.get("z", 0.0))
	for box: Dictionary in base:
		out.append({
			"x": sx + float(box["x"]),
			"y": sy + float(box["y"]),
			"z": sz + float(box["z"]),
			"radius": float(box["radius"]),
			"half_height": float(box["half_height"]),
		})
	return out


## True when a sphere touches any of the fighter's hurtbox capsules.
## `fighter` is a FighterSim-style state dict (x/y/z, grounded, crouching,
## state) so this works with or without W4's sim object.
static func sphere_touches_fighter(
	sphere_x: float,
	sphere_y: float,
	sphere_z: float,
	sphere_r: float,
	fighter: Dictionary,
) -> bool:
	var state := {
		"x": float(fighter.get("x", 0.0)),
		"y": float(fighter.get("y", 0.0)),
		"z": float(fighter.get("z", 0.0)),
		"crouching": bool(fighter.get("crouching", false)),
		"airborne": not bool(fighter.get("grounded", true)),
		"knockdown": str(fighter.get("state", "")) == "knockdown",
	}
	for box: Dictionary in hurtboxes_for(state):
		if sphere_capsule_hit(
			sphere_x, sphere_y, sphere_z, sphere_r,
			float(box["x"]), float(box["y"]), float(box["z"]),
			float(box["half_height"]), float(box["radius"]),
		):
			return true
	return false
