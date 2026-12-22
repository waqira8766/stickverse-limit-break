class_name FightCamera
extends Camera3D
## Port of src/camera/FightCamera.ts — presentation only, never writes sim state.
##
## Determinism contract:
## - Advanced by exactly one call to tick_fight() / tick_idle() per simulation
##   tick at FIXED_HZ. Smoothing uses the fixed step (1/60), never delta, so
##   hitstop pausing combat ticks does NOT pause, speed up or desync the camera.
## - Shake offsets are drawn from an Rng stream supplied at construction
##   (a derived stream of the match seed). Same seed → identical offsets.

const DT := SimConst.FIXED_DT

# src/core/constants.ts CAMERA block.
const BASE_FOV := 38.0
const MIN_DISTANCE := 7.4
const MAX_DISTANCE := 22.0
const HEIGHT := 3.15
const LOOK_HEIGHT := 1.05

# src/camera/FightCamera.ts framing bounds and tuning.
const SAFE_MIN_X := -10.0
const SAFE_MAX_X := 10.0
const SAFE_MIN_Y := 0.5
const SAFE_MAX_Y := 8.0
const SAFE_MIN_Z := 5.0
const SAFE_MAX_Z := 24.0
const TELEPORT_THRESHOLD := 3.0
const TALL_FORM_HEIGHT_MULTIPLIER := 1.4
const RESULT_DISTANCE := 8.0
const RESULT_HEIGHT := 3.5
const RESULT_LOOK_HEIGHT := 1.2
const RESULT_FOV := 36.0

# Deterministic shake tuning (amplitudes per trauma^2 unit, TS applyShake).
const SHAKE_AMP_X := 0.09
const SHAKE_AMP_X2 := 0.025
const SHAKE_AMP_Y := 0.075
const SHAKE_AMP_Z := 0.045
const SHAKE_DECAY_PER_SECOND := 1.6
const IMPACT_ZOOM_DECAY_PER_SECOND := 0.55

var mode: StringName = &"menu"
var trauma := 0.0
var impact_zoom := 0.0

var _pos := Vector3(0.0, 3.2, 11.0)
var _look := Vector3(0.0, 1.1, 0.0)
var _desired := Vector3(0.0, 3.2, 11.0)
var _desired_look := Vector3(0.0, 1.1, 0.0)
var _fov := BASE_FOV
var _shake_rng: Rng
var _shake_offset := Vector3.ZERO
var _shake_time := 0.0
var _low_health := 1.0
var _arena_bias := 0.0
var _reduce_motion := false
var _last_ax := 0.0
var _last_bx := 0.0
var _has_last_positions := false


func _init(shake_stream: Rng = null) -> void:
	# Presentation may own a derived RNG stream; the match stream must never be
	# advanced by rendering. Callers pass Rng.new(match_seed).derive(salt).
	_shake_rng = shake_stream if shake_stream != null else Rng.new(0xC3A5A1)
	fov = _fov
	position = _pos
	_look_at_target(_look)


## Mode is one of &"fight" | &"menu" | &"result" | &"cinematic" (&"showcase"
## is driven through CameraModes showcase presets + tick_idle).
func set_mode(new_mode: StringName) -> void:
	mode = new_mode


func set_arena_bias(bias_radians: float) -> void:
	_arena_bias = bias_radians


func set_low_health(fraction: float) -> void:
	_low_health = clampf(fraction, 0.0, 1.0)


func set_reduce_motion(value: bool) -> void:
	_reduce_motion = value


## Trauma model: accumulate (clamped), decays per tick in _apply_shake.
func add_trauma(amount: float, ticks: int = 10) -> void:
	trauma = minf(1.2, trauma + amount * clampf(float(ticks) / 12.0, 0.4, 1.4))


func add_impact_zoom(amount: float) -> void:
	impact_zoom = minf(0.25, impact_zoom + amount)


## Instant cinematic cut: snap position/look/fov, no smoothing.
func apply_cut(cam_position: Vector3, look_target: Vector3, cam_fov: float, cam_roll: float = 0.0) -> void:
	_pos = cam_position
	_look = look_target
	_fov = cam_fov
	rotation.z = cam_roll
	_push_transform()


## Smooth cinematic move: set targets, damped over the next ticks.
func move_to(cam_position: Vector3, look_target: Vector3, cam_fov: float, cam_roll: float = 0.0, lambda: float = 8.0) -> void:
	_desired = cam_position
	_desired_look = look_target
	_damp_fov(cam_fov, lambda)
	_damp_position(lambda)
	_look = _damp_vec(_look, _desired_look, lambda)
	rotation.z = cam_roll
	_push_transform()


## One fixed tick of fight framing. Pass both fighters' sim x/y (read-only)
## plus their current vx for the speed-based dolly. Safe to call during
## hitstop: the camera never reads hitstop state, it just keeps its own tick.
func tick_fight(ax: float, ay: float, avx: float, bx: float, by: float, bvx: float, sim_tick: int) -> void:
	if mode != &"fight" and mode != &"result":
		mode = &"fight"

	var mid_x := (ax + bx) * 0.5
	var high := maxf(ay, by)
	var separation := absf(ax - bx)

	# Teleport snap: large per-tick x jumps cut instead of damping (TS parity).
	var teleported := _has_last_positions and (
		absf(ax - _last_ax) > TELEPORT_THRESHOLD or absf(bx - _last_bx) > TELEPORT_THRESHOLD
	)
	_last_ax = ax
	_last_bx = bx
	_has_last_positions = true

	var tall := ay > 1.5 or by > 1.5
	var height_mult := TALL_FORM_HEIGHT_MULTIPLIER if tall else 1.0

	# Distance: separation + height + speed-based dolly (fighters moving fast
	# pull the camera back so the action stays framed).
	var speed := (absf(avx) + absf(bvx)) * 0.5
	var dolly := clampf(speed * 0.18, 0.0, 2.2)
	var base_distance := MIN_DISTANCE + separation * 0.45 + high * 0.15 + dolly
	var distance := clampf(base_distance * height_mult, MIN_DISTANCE + 0.4, MAX_DISTANCE)

	var x := mid_x * 0.72 + 1.0 + _arena_bias + sin(float(sim_tick) * 0.0009) * 0.12
	var y := HEIGHT * height_mult + high * 0.22 + sin(float(sim_tick) * 0.0012) * 0.035
	_desired = Vector3(x, y, distance)
	_desired_look = Vector3(mid_x + 0.1, LOOK_HEIGHT + high * 0.28 + separation * 0.0, 0.0)

	if _reduce_motion:
		_desired = Vector3(mid_x + 1.0 + _arena_bias, HEIGHT * height_mult, distance)
		_desired_look = Vector3(mid_x, LOOK_HEIGHT, 0.0)

	if teleported:
		_pos = _desired
		_look = _desired_look
	else:
		_damp_position(5.2)
		_look = _damp_vec(_look, _desired_look, 6.0)

	# FOV: wide for separation, tighter at low health (drama zoom).
	var low_zoom := 0.0
	if _low_health < 0.3:
		low_zoom = (0.3 - _low_health) / 0.3 * 5.0
	var target_fov := BASE_FOV + clampf(separation * 0.28, 0.0, 4.4) - low_zoom - impact_zoom * 30.0
	_damp_fov(target_fov, 5.0)

	_tick_shake()
	_push_transform()


## Menu / showcase / result idle drift, advanced one tick per sim tick.
func tick_idle(sim_tick: int) -> void:
	match mode:
		&"menu":
			var t := float(sim_tick) * 0.22 * DT
			_desired = Vector3(sin(t) * 1.4 + 0.8, 3.5 + sin(t * 0.7) * 0.2, 12.6)
			_desired_look = Vector3(0.2, 1.5, 0.0)
			_damp_position(1.8)
			_look = _damp_vec(_look, _desired_look, 2.0)
			_damp_fov(40.0, 2.4)
		&"result":
			_desired = Vector3(_pos.x * 0.98, RESULT_HEIGHT, RESULT_DISTANCE)
			_desired_look = Vector3(_look.x * 0.98, RESULT_LOOK_HEIGHT, 0.0)
			_damp_position(2.4)
			_look = _damp_vec(_look, _desired_look, 8.0)
			_damp_fov(RESULT_FOV, 6.0)
		&"cinematic", &"fight":
			pass # driven via apply_cut / move_to / tick_fight
		_:
			tick_idle_menu_orbit(sim_tick)
	_tick_shake()
	_push_transform()


## Slow showcase orbit used by select screens (angle from tick, deterministic).
func tick_idle_menu_orbit(sim_tick: int) -> void:
	var t := float(sim_tick) * 0.22 * DT
	_desired = Vector3(sin(t) * 1.4 + 0.8, 3.5 + sin(t * 0.7) * 0.2, 12.6)
	_desired_look = Vector3(0.2, 1.5, 0.0)
	_damp_position(1.8)
	_look = _damp_vec(_look, _desired_look, 2.0)
	_damp_fov(40.0, 2.4)


## Result pose framing around the winner (called each tick in result mode).
func frame_result(winner_x: float, winner_y: float, loser_x: float, loser_y: float, facing: float) -> void:
	mode = &"result"
	var mid_x := winner_x * 0.6 + loser_x * 0.4
	var high := maxf(winner_y, loser_y)
	var distance := RESULT_DISTANCE + absf(winner_x - loser_x) * 0.15
	_desired = Vector3(mid_x * 0.6 + facing * 0.8, RESULT_HEIGHT + high * 0.15, distance)
	_desired_look = Vector3(mid_x, RESULT_LOOK_HEIGHT + high * 0.1, 0.0)
	_damp_position(3.5)
	_look = _damp_vec(_look, _desired_look, 8.0)
	_damp_fov(RESULT_FOV - impact_zoom * 25.0, 6.0)
	_tick_shake()
	_push_transform()


## Last computed deterministic shake offset (for tests and debug overlay).
func get_shake_offset() -> Vector3:
	return _shake_offset


func get_framing_distance(ax: float, ay: float, bx: float, by: float) -> float:
	var separation := absf(ax - bx)
	var high := maxf(ay, by)
	var tall := ay > 1.5 or by > 1.5
	var height_mult := TALL_FORM_HEIGHT_MULTIPLIER if tall else 1.0
	return clampf(
		(MIN_DISTANCE + separation * 0.45 + high * 0.15) * height_mult,
		MIN_DISTANCE + 0.4,
		MAX_DISTANCE
	)


func reset() -> void:
	_pos = Vector3(0.0, 3.2, 11.0)
	_look = Vector3(0.0, 1.1, 0.0)
	_desired = _pos
	_desired_look = _look
	_fov = BASE_FOV
	trauma = 0.0
	impact_zoom = 0.0
	_shake_offset = Vector3.ZERO
	_shake_time = 0.0
	_low_health = 1.0
	_has_last_positions = false
	mode = &"menu"
	_push_transform()


func _damp_position(lambda: float) -> void:
	_pos.x = clampf(_dampf(_pos.x, _desired.x, lambda), SAFE_MIN_X, SAFE_MAX_X)
	_pos.y = clampf(_dampf(_pos.y, _desired.y, lambda), SAFE_MIN_Y, SAFE_MAX_Y)
	_pos.z = clampf(_dampf(_pos.z, _desired.z, lambda), SAFE_MIN_Z, SAFE_MAX_Z)


func _damp_fov(target: float, lambda: float) -> void:
	_fov = _dampf(_fov, target, lambda)


func _damp_vec(current: Vector3, target: Vector3, lambda: float) -> Vector3:
	return Vector3(
		_dampf(current.x, target.x, lambda),
		_dampf(current.y, target.y, lambda),
		_dampf(current.z, target.z, lambda)
	)


## Exponential smoothing over the fixed step — TS damp(a, b, lambda, dt).
func _dampf(current: float, target: float, lambda: float) -> float:
	return lerpf(current, target, 1.0 - exp(-lambda * DT))


func _tick_shake() -> void:
	_shake_time += DT
	trauma = maxf(0.0, trauma - SHAKE_DECAY_PER_SECOND * DT)
	impact_zoom = maxf(0.0, impact_zoom - IMPACT_ZOOM_DECAY_PER_SECOND * DT)
	_shake_offset = Vector3.ZERO
	if trauma <= 0.0:
		return
	var strength := trauma * trauma * (0.15 if _reduce_motion else 1.0)
	# Seeded stream draws — deterministic per (seed, draw count).
	var nx := _shake_rng.next() * 2.0 - 1.0
	var nx2 := _shake_rng.next() * 2.0 - 1.0
	var ny := _shake_rng.next() * 2.0 - 1.0
	var nz := _shake_rng.next() * 2.0 - 1.0
	_shake_offset = Vector3(
		(nx * SHAKE_AMP_X + nx2 * SHAKE_AMP_X2) * strength,
		ny * SHAKE_AMP_Y * strength,
		nz * SHAKE_AMP_Z * strength
	)


func _push_transform() -> void:
	position = _pos + _shake_offset
	var look := _look + Vector3(_shake_offset.x * 0.25, _shake_offset.y * 0.3, 0.0)
	_look_at_target(look)
	fov = _fov


## look_at without tree dependencies or degenerate-direction errors.
func _look_at_target(target: Vector3) -> void:
	var dir := target - position
	if dir.length_squared() < 0.0001:
		return
	if absf(dir.normalized().dot(Vector3.UP)) > 0.999:
		dir.z = 0.001
	# `look_at()` requires the node to be inside the tree (the director fires
	# this from unparented cameras too), so use the tree-free variant.
	look_at_from_position(position, position + dir, Vector3.UP)
