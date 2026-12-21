class_name SimConst
extends RefCounted
## Port of src/core/constants.ts (FIXED_HZ, ARENA, FIGHT).
## Combat runs on integer ticks; renderer interpolation never writes these.

const FIXED_HZ := 60
const FIXED_DT := 1.0 / 60.0
const FIXED_DT_SECONDS := 1.0 / 60.0

## Stage half-extents. Combat x is the screen axis; z is cosmetic depth.
class Arena:
	const MIN_X := -12.5
	const MAX_X := 12.5
	const FLOOR_Y := 0.0
	const START_GAP := 4.4

class Fight:
	const ROUND_SECONDS := 99
	const ROUNDS_TO_WIN := 2
	const MAX_ROUNDS := 3
	const ROUND_END_TICKS := 240
	const PARRY_WINDOW_TICKS := 8
	const PARRY_COOLDOWN_TICKS := 36
	const ULTIMATE_COST := 100
	const ULTIMATE_COOLDOWN := 1500
	const TRANSFORM_METER_COST := 50
	const WAKEUP_INVULN_TICKS := 8
	const WAKEUP_TICKS := 44
	const MAX_JUMPS := 2
	const GUARD_METER_MAX := 100

## Button bitmask shared by keyboard, pad, touch and AI — identical bits to
## src/input/InputFrame.ts BTN. Keep byte-exact or replays desync.
class BTN:
	const LEFT := 1 << 0
	const RIGHT := 1 << 1
	const UP := 1 << 2
	const DOWN := 1 << 3
	const LIGHT := 1 << 4
	const HEAVY := 1 << 5
	const SPECIAL1 := 1 << 6
	const SPECIAL2 := 1 << 7
	const SPECIAL3 := 1 << 8
	const SPECIAL4 := 1 << 9
	const BLOCK := 1 << 10
	const DASH := 1 << 11
	const CHARGE := 1 << 12
	const ULTIMATE := 1 << 13
	const TRANSFORM := 1 << 14
	const PAUSE := 1 << 15
	const START := 1 << 16
