class_name SimMath
extends RefCounted
## Pure math shared by simulation, AI and tests — port of src/core/math.ts.
## Nothing here reads time or render state, so results are identical headless or
## not, which is what lets the arbiter and AI share one implementation.
##
## GDScript already ships exact equivalents of TS `clamp` (clampf/clampi),
## `sign` (signf), `smoothstep`, `remap` and `inverse_lerp`, so those stay
## built-in; only the helpers the TS core layers on top live here. Everything is
## static — no instances, no allocation in hot paths.


## Inverse lerp that returns 0 for a degenerate range instead of dividing by 0.
static func inv_lerp(a: float, b: float, v: float) -> float:
	if a == b:
		return 0.0
	return clamp01((v - a) / (b - a))


static func clamp01(v: float) -> float:
	if v < 0.0:
		return 0.0
	if v > 1.0:
		return 1.0
	return v


## Remap v from [a, b] onto [c, d]. Named `remap_range` because `remap` is a
## GDScript global function with a different (5-arg but non-clamping) contract.
static func remap_range(v: float, a: float, b: float, c: float, d: float) -> float:
	return lerpf(c, d, inv_lerp(a, b, v))


static func smooth_step(t: float) -> float:
	var x := clamp01(t)
	return x * x * (3.0 - 2.0 * x)


static func smoother_step(t: float) -> float:
	var x := clamp01(t)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


static func ease_out_cubic(t: float) -> float:
	var x := 1.0 - clamp01(t)
	return 1.0 - x * x * x


static func ease_in_cubic(t: float) -> float:
	var x := clamp01(t)
	return x * x * x


static func ease_in_out_cubic(t: float) -> float:
	var x := clamp01(t)
	if x < 0.5:
		return 4.0 * x * x * x
	var y := -2.0 * x + 2.0
	return 1.0 - (y * y * y) * 0.5


static func ease_out_back(t: float) -> float:
	var x := clamp01(t)
	var c1 := 1.70158
	var c3 := c1 + 1.0
	var u := x - 1.0
	return 1.0 + c3 * u * u * u + c1 * u * u


static func ease_out_elastic(t: float) -> float:
	var x := clamp01(t)
	if x == 0.0 or x == 1.0:
		return x
	return pow(2.0, -10.0 * x) * sin((x * 10.0 - 0.75) * (TAU / 3.0)) + 1.0


## TS `sign` — returns 0.0 for exact zero so `facing` never flips on a tie.
static func sign_or_zero(v: float) -> float:
	if v < 0.0:
		return -1.0
	if v > 0.0:
		return 1.0
	return 0.0


## TS `directionTo`: ties resolve forward (+1) so a defender at the same x
## still faces the attacker's side deterministically.
static func direction_to(from_x: float, to_x: float) -> int:
	return 1 if to_x >= from_x else -1


## Move `value` toward `target` by at most `delta`, never overshooting.
static func approach(value: float, target: float, delta: float) -> float:
	if value < target:
		return minf(value + delta, target)
	return maxf(value - delta, target)


## Exponential smoothing. Framerate independent because the weight is derived
## from dt, unlike a raw lerp; dt == 0 is an exact identity (replay safe).
static func damp(value: float, target: float, smoothing: float, dt: float) -> float:
	if dt <= 0.0:
		return value
	return lerpf(value, target, 1.0 - exp(-smoothing * dt))


## TS `angleDiff`: shortest signed delta (a - b) in (-PI, PI].
static func angle_diff(a: float, b: float) -> float:
	var d := fmod(a - b, TAU)
	if d > PI:
		d -= TAU
	elif d < -PI:
		d += TAU
	return d


## Shortest signed delta from `from_angle` to `to_angle` in (-PI, PI].
static func shortest_delta(from_angle: float, to_angle: float) -> float:
	return angle_diff(to_angle, from_angle)


## Wrap into (-PI, PI] without changing the represented heading.
static func wrap_angle(a: float) -> float:
	return angle_diff(a, 0.0)


## Angle damp that always rotates the short way around the circle. The raw
## result is deliberately un-wrapped (continuous for callers that accumulate),
## so aiming across the PI seam does not snap 2PI in one frame.
static func damp_angle(current: float, target: float, smoothing: float, dt: float) -> float:
	if dt <= 0.0:
		return current
	var delta := angle_diff(target, current)
	return current + delta * (1.0 - exp(-smoothing * dt))


## Same as damp_angle but normalised into (-PI, PI] for hop/aim consumers.
static func damp_angle_wrapped(current: float, target: float, smoothing: float, dt: float) -> float:
	return wrap_angle(damp_angle(current, target, smoothing, dt))


## Distance on the stage plane (combat x + cosmetic depth z).
static func distance_xz(ax: float, az: float, bx: float, bz: float) -> float:
	return Vector2(ax - bx, az - bz).length()


## Snap to a quantum (frame counters, grid alignment). A zero step is a no-op
## instead of the TS NaN/Infinity result.
static func round_to(v: float, step: float) -> float:
	if step == 0.0:
		return v
	return roundf(v / step) * step
