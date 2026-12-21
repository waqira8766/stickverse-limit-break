class_name ShotRig
extends RefCounted
## Named cinematic shot presets for the ultimate scripts (replaces the
## hand-authored camera key arrays in src/abilities/Cinematics.ts with
## parametric rigs keyed by name). Pure functions.
##
## Context dictionary keys (all optional, defaulted):
##   attacker_x, attacker_y, defender_x, defender_y : float
##   facing : int (1 attacker faces +x, -1 faces -x)
##   t : float in [0,1] — normalized progress through the beat for animated
##       shots (spin_orbit sweep, impact_push dolly).
##
## Returns {position: Vector3, look_at: Vector3, fov: float, roll: float}.

const PRESET_NAMES: Array[String] = [
	"over_shoulder",
	"low_hero",
	"wide_establish",
	"close_face",
	"spin_orbit",
	"impact_push",
	"slam_down",
]


static func has_shot(shot_name: String) -> bool:
	return PRESET_NAMES.has(shot_name)


static func shot(shot_name: String, ctx: Dictionary = {}) -> Dictionary:
	var ax := float(ctx.get("attacker_x", -3.0))
	var ay := float(ctx.get("attacker_y", 0.0))
	var dx := float(ctx.get("defender_x", 3.0))
	var dy := float(ctx.get("defender_y", 0.0))
	var facing := 1.0 if int(ctx.get("facing", 1)) >= 0 else -1.0
	var t := clampf(float(ctx.get("t", 0.0)), 0.0, 1.0)

	match shot_name:
		"over_shoulder":
			return {
				position = Vector3(ax - facing * 1.4, 1.9 + ay * 0.2, 3.1),
				look_at = Vector3(dx, 1.5 + dy * 0.2, 0.0),
				fov = 30.0,
				roll = 0.02,
			}
		"low_hero":
			var mid := (ax + dx) * 0.5
			return {
				position = Vector3(mid - facing * 2.2, 0.55, 2.6),
				look_at = Vector3(mid + facing * 0.6, 1.6, 0.0),
				fov = 26.0,
				roll = 0.0,
			}
		"wide_establish":
			return {
				position = Vector3(0.0, 7.5, 12.0),
				look_at = Vector3(0.0, 1.0, 0.0),
				fov = 46.0,
				roll = 0.0,
			}
		"close_face":
			return {
				position = Vector3(ax + facing * 0.5, 1.6 + ay * 0.2, 1.9),
				look_at = Vector3(ax + facing * 0.9, 1.55 + ay * 0.2, 0.0),
				fov = 18.0,
				roll = -0.02,
			}
		"spin_orbit":
			var angle := t * TAU
			var center := Vector3((ax + dx) * 0.5, 1.7 + maxf(ay, dy) * 0.2, 0.0)
			return {
				position = center + Vector3(sin(angle) * 3.6, 0.0, cos(angle) * 3.6),
				look_at = center,
				fov = 30.0,
				roll = 0.03,
			}
		"impact_push":
			var pull := 2.8 - 1.6 * t
			return {
				position = Vector3(dx - facing * pull, 1.4, 2.4 - 0.8 * t),
				look_at = Vector3(dx, 1.45 + dy * 0.2, 0.0),
				fov = 24.0,
				roll = 0.0,
			}
		"slam_down":
			return {
				position = Vector3(dx + facing * 1.8, 6.5, 3.2),
				look_at = Vector3(dx, 0.3, 0.0),
				fov = 34.0,
				roll = 0.05,
			}
		_:
			# Unknown names fall back to the establishing wide — never crash
			# a cinematic mid-beat.
			return shot("wide_establish", ctx)
