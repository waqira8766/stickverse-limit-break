class_name TrainingConfig
extends Resource
## Training-mode options (W28). Pure data — no simulation logic lives here.
##
## TIME-SCALE CAVEAT: `slow_motion` is PRESENTATION ONLY. It is applied as
## `Engine.time_scale` by the training scene, which stretches real time but
## never changes `SimConst.FIXED_HZ` (60) or the integer tick accumulation:
## every simulated tick still runs the identical 1/60 s step, so frame data,
## hit windows and inputs are unaffected. Never implement slow-mo by scaling
## `FIXED_DT`, skipping ticks or accumulating fractional ticks.

enum DummyBehaviour {
	STAND = 0,
	BLOCK_ALL = 1,
	CROUCH_BLOCK = 2,
	JAB_ONLY = 3,
	RANDOM_AI = 4,
}

enum SlowMotion {
	NORMAL = 0, ## 1.0
	HALF = 1, ## 0.5
	QUARTER = 2, ## 0.25
}

enum ComboReset {
	NEVER = 0,
	AFTER_IDLE = 1, ## reset when no hit lands for `combo_reset_idle_ticks`
}

const SLOW_MOTION_SCALE := {SlowMotion.NORMAL: 1.0, SlowMotion.HALF: 0.5, SlowMotion.QUARTER: 0.25}

## Default idle ticks before the combo readout resets (AFTER_IDLE mode).
const DEFAULT_COMBO_RESET_IDLE_TICKS := 45

@export var dummy_behaviour: DummyBehaviour = DummyBehaviour.STAND: set = set_dummy_behaviour
## P1 keeps full health (health is restored to max every tick in the harness).
@export var infinite_health := true
## P1 meter/energy pinned to max every tick in the harness.
@export var infinite_meter := true
## Show HitboxDebug wireframes (red hit / green hurt / blue push).
@export var hitbox_display := false
## Show the FrameDataOverlay timeline + live state readout.
@export var frame_data_readout := true
## Presentation-only Engine.time_scale (see class comment).
@export var slow_motion: SlowMotion = SlowMotion.NORMAL: set = set_slow_motion
## Show the per-tick P1 input readout (held/pressed bits).
@export var input_display := true
## When the on-screen combo counter resets.
@export var combo_reset: ComboReset = ComboReset.AFTER_IDLE
@export var combo_reset_idle_ticks: int = DEFAULT_COMBO_RESET_IDLE_TICKS
## Seed for RANDOM_AI. Fixed default keeps dummy behaviour reproducible.
@export var random_ai_seed: int = 0x72616e64


func set_dummy_behaviour(value: DummyBehaviour) -> void:
	dummy_behaviour = value
	emit_changed()


func set_slow_motion(value: SlowMotion) -> void:
	slow_motion = value
	emit_changed()


func time_scale() -> float:
	return float(SLOW_MOTION_SCALE.get(slow_motion, 1.0))
