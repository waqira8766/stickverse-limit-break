class_name CameraModes
extends RefCounted
## Port of the framing presets scattered across src/camera/FightCamera.ts
## (menu drift, showcase orbit, result pose) plus per-arena bias angles.
## Pure data + pure functions — no state, no rendering dependencies.

## Menu: slow orbit around the arena center (TS updateMenu).
const MENU := {
	center = Vector3(0.2, 1.5, 0.0),
	radius = 12.6,
	height = 3.5,
	height_wobble = 0.2,
	speed = 0.22, # radians-ish per second, advanced by tick * FIXED_DT
	x_wobble = 1.4,
	fov = 40.0,
	lambda = 1.8,
}

## Select screen showcase: gentle orbit around one fighter (TS updateShowcase).
const SHOWCASE := {
	distance = 4.9,
	base_angle = 0.55,
	angle_wobble = 0.24,
	orbit_speed = 0.22,
	height = 2.0,
	height_wobble = 0.1,
	look_height = 1.1,
	fov = 33.0,
}

## Result pose framing (TS RESULT_CAMERA + updateResultCamera).
const RESULT := {
	distance = 8.0,
	height = 3.5,
	look_height = 1.2,
	fov = 36.0,
	lambda = 3.5,
}

## Per-arena bias angles (radians) added to the fight camera x offset so each
## stage reads slightly differently. Mirrors src/arenas stage ids; unknown
## arenas fall back to 0.0.
const ARENA_BIAS := {
	"celestial-torii": 0.35,
	"dragonball": -0.25,
	"onepiece": 0.15,
	"naruto": 0.0,
	"jojo": 0.2,
	"bleach": -0.15,
}


static func arena_bias(arena_id: String) -> float:
	if ARENA_BIAS.has(arena_id):
		return float(ARENA_BIAS[arena_id])
	return 0.0


## Menu orbit pose at a given tick: {position, look_at, fov}.
static func menu_pose(tick: int) -> Dictionary:
	var t := float(tick) * float(MENU.speed) * SimConst.FIXED_DT
	return {
		position = Vector3(
			sin(t) * float(MENU.x_wobble) + 0.8,
			float(MENU.height) + sin(t * 0.7) * float(MENU.height_wobble),
			float(MENU.radius)
		),
		look_at = MENU.center,
		fov = float(MENU.fov),
	}


## Showcase orbit around one fighter: {position, look_at, fov}.
static func showcase_pose(fighter_position: Vector3, facing: int, tick: int) -> Dictionary:
	var angle_seed := float(tick) * float(SHOWCASE.orbit_speed) * SimConst.FIXED_DT
	var dir_sign := 1.0 if facing >= 0 else -1.0
	var angle := dir_sign * (-float(SHOWCASE.base_angle) + sin(angle_seed) * float(SHOWCASE.angle_wobble))
	return {
		position = Vector3(
			fighter_position.x + sin(angle) * float(SHOWCASE.distance) + dir_sign * 0.1,
			float(SHOWCASE.height) + sin(angle_seed * 0.7) * float(SHOWCASE.height_wobble),
			fighter_position.z + cos(angle) * float(SHOWCASE.distance)
		),
		look_at = Vector3(fighter_position.x, float(SHOWCASE.look_height), fighter_position.z),
		fov = float(SHOWCASE.fov),
	}


## Result pose around the winner with the loser held in frame:
## {position, look_at, fov}.
static func result_pose(winner_x: float, winner_y: float, loser_x: float, loser_y: float, winner_facing: int) -> Dictionary:
	var mid_x := winner_x * 0.6 + loser_x * 0.4
	var high := maxf(winner_y, loser_y)
	var distance := float(RESULT.distance) + absf(winner_x - loser_x) * 0.15
	return {
		position = Vector3(
			mid_x * 0.6 + float(winner_facing) * 0.8,
			float(RESULT.height) + high * 0.15,
			distance
		),
		look_at = Vector3(mid_x, float(RESULT.look_height) + high * 0.1, 0.0),
		fov = float(RESULT.fov),
	}
