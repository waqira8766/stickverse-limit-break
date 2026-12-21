class_name TrainingDummy
extends RefCounted
## Input-source-compatible dummy adapter (W28). Produces SimInput frames that
## implement the configured TrainingConfig behaviour — and NOTHING else.
## It contains zero combat logic: it only presses buttons, exactly like a
## human input device would. The battle/FighterSim (other workers) consumes
## the produced frames through the normal input seam.
##
## INPUT-SOURCE CONTRACT (see godot/docs/TRAINING.md):
##   - `tick()` is called exactly once per simulation tick, in tick order.
##   - It returns a frame Dictionary in the SimInput shape:
##       { "held": int, "pressed": int, "dirX": float, "dirY": float }
##     built exclusively via `SimInput.make()` with `SimConst.BTN` bits.
##   - `pressed` is set only on the tick a button goes down (edge), matching
##     human input; held bits persist for the configured duration.
##   - Behaviour is deterministic: RANDOM_AI uses an `Rng` stream derived from
##     the configured seed — never `randi()`/`randf()`.

const JAB_PERIOD_TICKS := 48
const JAB_HOLD_TICKS := 3
const RANDOM_HOLD_TICKS_MIN := 6
const RANDOM_HOLD_TICKS_MAX := 24

var config: TrainingConfig
var _rng: Rng
var _tick_counter := 0
var _held_mask := 0
var _held_until := -1
var _pending_pressed := 0


func _init(training_config: TrainingConfig = null) -> void:
	config = training_config if training_config != null else TrainingConfig.new()
	_rng = Rng.new(config.random_ai_seed).derive(Rng.hash_text("training_dummy"))


## Advance one simulation tick and return this tick's input frame.
func tick() -> Dictionary:
	var held := 0
	var pressed := 0
	match config.dummy_behaviour:
		TrainingConfig.DummyBehaviour.STAND:
			pass
		TrainingConfig.DummyBehaviour.BLOCK_ALL:
			held = SimConst.BTN.BLOCK
		TrainingConfig.DummyBehaviour.CROUCH_BLOCK:
			held = SimConst.BTN.BLOCK | SimConst.BTN.DOWN
		TrainingConfig.DummyBehaviour.JAB_ONLY:
			var into_cycle := _tick_counter % JAB_PERIOD_TICKS
			if into_cycle < JAB_HOLD_TICKS:
				held = SimConst.BTN.LIGHT
				if into_cycle == 0:
					pressed = SimConst.BTN.LIGHT
		TrainingConfig.DummyBehaviour.RANDOM_AI:
			if _tick_counter >= _held_until:
				_begin_random_action()
			held = _held_mask
			pressed = _pending_pressed
			_pending_pressed = 0
	_tick_counter += 1
	return SimInput.make(held, pressed, _dir_x(held), _dir_y(held))


func reset() -> void:
	_tick_counter = 0
	_held_mask = 0
	_held_until = -1
	_pending_pressed = 0


func _begin_random_action() -> void:
	# Weighted pick: mostly blocking/jabbing, occasionally a special or walk.
	var roll := _rng.int_in(0, 100)
	var btn := 0
	if roll < 30:
		btn = SimConst.BTN.BLOCK
	elif roll < 55:
		btn = SimConst.BTN.LIGHT
	elif roll < 70:
		btn = SimConst.BTN.HEAVY
	elif roll < 82:
		btn = SimConst.BTN.SPECIAL1 if _rng.chance(0.5) else SimConst.BTN.SPECIAL2
	elif roll < 90:
		btn = SimConst.BTN.RIGHT if _rng.chance(0.5) else SimConst.BTN.LEFT
	# else: stand still this cycle.
	_held_mask = btn
	_pending_pressed = btn
	var hold := _rng.int_in(RANDOM_HOLD_TICKS_MIN, RANDOM_HOLD_TICKS_MAX + 1)
	_held_until = _tick_counter + maxi(hold, 1)


static func _dir_x(held: int) -> float:
	if (held & SimConst.BTN.RIGHT) != 0:
		return 1.0
	if (held & SimConst.BTN.LEFT) != 0:
		return -1.0
	return 0.0


static func _dir_y(held: int) -> float:
	return 1.0 if (held & SimConst.BTN.DOWN) != 0 else 0.0
