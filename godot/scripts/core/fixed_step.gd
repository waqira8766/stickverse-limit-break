class_name FixedStep
extends RefCounted
## Fixed 60 Hz accumulator — port of the loop half of src/core/Loop.ts.
## rAF, the FPS meter and visibilitychange stay in the presentation layer
## (main.gd); this class owns only the accumulator and the integer clock.
##
## Wiring from a Node:
##   func _process(delta: float) -> void:
##       for i in _loop.advance(delta):
##           _sim.step()                      # exactly 60 ticks per sim second
##       $Camera3D.position = ...             # interpolate with _loop.alpha()
##
## Determinism: the accumulator is the only place wall time is allowed. tick()
## converts it to an integer count, so an identical delta sequence always yields
## an identical tick sequence. The tick body never sees a float dt.

const FIXED_HZ := SimConst.FIXED_HZ
const FIXED_DT := SimConst.FIXED_DT

## Catch-up cap per rendered frame. The contract for the Godot rebuild is 4
## (the TS loop used 5); the lower cap keeps a mobile hitch from fast-forwarding
## combat into an unreadable blur.
const MAX_STEPS_PER_FRAME := 4
## Single-frame delta clamp: tab restore, breakpoint pauses and shader stalls
## must not accumulate a huge backlog.
const MAX_FRAME_DELTA := 0.1
const TIME_SCALE_MIN := 0.0
const TIME_SCALE_MAX := 2.0
const SLOW_MOTION_MIN := 0.05
const SLOW_MOTION_MAX := 1.0

var _accumulator: float = 0.0
var _tick: int = 0
var _elapsed: float = 0.0
var _render_dt: float = 0.0
var _last_steps: int = 0
var _paused: bool = false
var _time_scale: float = 1.0
var _slow_motion_scale: float = 1.0
var _slow_motion_ticks: int = 0


## Feed one rendered frame. `delta_seconds` comes from _process/_physics_process.
func accumulate(delta_seconds: float) -> void:
	# A non-finite delta (broken tween/teleport in presentation code) must not
	# poison the accumulator: quarantine it as a zero-length frame.
	var raw_dt := 0.0
	if is_finite(delta_seconds):
		raw_dt = clampf(delta_seconds, 0.0, MAX_FRAME_DELTA)
	_render_dt = raw_dt
	_elapsed += raw_dt
	var step_scale := 1.0
	if _slow_motion_ticks > 0:
		step_scale = _slow_motion_scale
		_slow_motion_ticks -= 1
	if not _paused:
		_accumulator += raw_dt * _time_scale * step_scale


## Consume the accumulator and report how many integer ticks the sim must run
## this frame (0..MAX_STEPS_PER_FRAME). Advances the integer tick counter.
func tick() -> int:
	if _paused:
		_last_steps = 0
		return 0
	var steps := 0
	while _accumulator >= FIXED_DT and steps < MAX_STEPS_PER_FRAME:
		_accumulator -= FIXED_DT
		_tick += 1
		steps += 1
	if steps == MAX_STEPS_PER_FRAME:
		# Drop the remainder instead of carrying a backlog (TS parity): a stall
		# becomes a skipped frame, never a burst of extra hits.
		_accumulator = 0.0
	_last_steps = steps
	return steps


## accumulate() + tick() in one call for the common wiring.
func advance(delta_seconds: float) -> int:
	accumulate(delta_seconds)
	return tick()


func reset() -> void:
	_accumulator = 0.0
	_tick = 0
	_elapsed = 0.0
	_render_dt = 0.0
	_last_steps = 0
	_slow_motion_ticks = 0
	_slow_motion_scale = 1.0


## Pausing clears the backlog so unpausing never replays stale time. Rendering
## (and alpha) keeps working, matching the TS "menus still draw" behaviour.
func set_paused(value: bool) -> void:
	_paused = value
	if value:
		_accumulator = 0.0


func set_time_scale(scale: float) -> void:
	_time_scale = clampf(scale, TIME_SCALE_MIN, TIME_SCALE_MAX)


## Kickoff / hitstop slow-mo that decays over `ticks` rendered frames.
func set_slow_motion(scale: float, ticks: int) -> void:
	_slow_motion_scale = clampf(scale, SLOW_MOTION_MIN, SLOW_MOTION_MAX)
	_slow_motion_ticks = maxi(_slow_motion_ticks, ticks)


func clear_slow_motion() -> void:
	_slow_motion_ticks = 0
	_slow_motion_scale = 1.0


## Integer sim clock. Read-only for everyone; only tick() advances it.
func tick_index() -> int:
	return _tick


## Fraction of the next tick already elapsed, for render interpolation.
func alpha() -> float:
	if FIXED_DT <= 0.0:
		return 0.0
	return clampf(_accumulator / FIXED_DT, 0.0, 1.0)


func elapsed() -> float:
	return _elapsed


func last_steps() -> int:
	return _last_steps


func is_paused() -> bool:
	return _paused


func accumulator() -> float:
	return _accumulator


func render_dt() -> float:
	return _render_dt


func time_scale() -> float:
	return _time_scale


func slow_motion_ticks() -> int:
	return _slow_motion_ticks


## Duration helpers so data files can stay in seconds while the sim stays in
## integer ticks (e.g. 0.75 s -> 45).
static func ticks_for(seconds: float) -> int:
	return int(floor(maxf(0.0, seconds) * float(FIXED_HZ)))


static func seconds_for(ticks: int) -> float:
	return float(ticks) / float(FIXED_HZ)


## Debug/HUD snapshot — presentation consumers read this, never write it.
func snapshot() -> Dictionary:
	return {
		"tick": _tick,
		"alpha": alpha(),
		"elapsed": _elapsed,
		"accumulator": _accumulator,
		"steps": _last_steps,
		"paused": _paused,
		"timeScale": _time_scale,
		"slowMotionTicks": _slow_motion_ticks,
	}
