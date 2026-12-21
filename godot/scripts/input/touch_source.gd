class_name TouchSource
extends InputSource
## Touch backend driven by the on-screen controls — port of src/input/Touch.ts.
##
## The UI (touch_controls.gd) owns hit testing and calls `set_stick`/
## `set_button`; this class only keeps deterministic input state, so it also
## works headless in tests and never installs input handlers that could fight
## the UI.
##
## Button presses are latched immediately: a tap that begins and ends between
## two fixed ticks still lands in exactly one InputFrame. Stick movement is
## intentionally not latched — holding produces held direction bits, releasing
## clears them.

## Neutral-radius bounds accepted by set_deadzone (matches the settings slider
## range in TouchControls.ts).
const STICK_DEADZONE_MIN := 0.05
const STICK_DEADZONE_MAX := 0.35
const DEFAULT_DEADZONE := 0.14

var enabled: bool = true

var _button_held: int = 0
var _stick_held: int = 0
var _latch: int = 0
var _dir := Vector2.ZERO
var _deadzone: float = DEFAULT_DEADZONE


func _init(p_deadzone: float = -1.0) -> void:
	kind = KIND_TOUCH
	label = "Touch"
	if p_deadzone >= 0.0:
		set_deadzone(p_deadzone)


## Sets the neutral stick radius. Pure configuration for the deterministic
## sample step: same inputs at the same deadzone always yield the same bits,
## and changing it mid-match is safe because it only thresholds stateless math.
func set_deadzone(value: float) -> void:
	if not is_finite(value):
		return
	_deadzone = clampf(value, STICK_DEADZONE_MIN, STICK_DEADZONE_MAX)


func get_deadzone() -> float:
	return _deadzone


func set_enabled(value: bool) -> void:
	if enabled == value:
		return
	enabled = value
	clear_all()


func connected() -> bool:
	return enabled


## Accepts a normalized [-1,1] stick vector with positive Y pointing down.
## Direction bits exist for digital consumers (combos, movement intents) while
## dirX/dirY keep the original analog values.
func set_stick(x: float, y: float) -> void:
	if not enabled:
		return
	var cx := clampf(x, -1.0, 1.0)
	var cy := clampf(y, -1.0, 1.0)
	var active := Vector2(cx, cy).length() > _deadzone
	_dir = Vector2(cx, cy) if active else Vector2.ZERO
	_stick_held = 0
	if not active:
		return
	if cx < 0.0:
		_stick_held |= 1 << 0  # Left
	elif cx > 0.0:
		_stick_held |= 1 << 1  # Right
	if cy < 0.0:
		_stick_held |= 1 << 2  # Up
	elif cy > 0.0:
		_stick_held |= 1 << 3  # Down


## Adds/removes a button and latches the press. Releasing before the next
## sample does not erase the latch, so quick taps survive.
func set_button(action: String, pressed: bool) -> void:
	if not enabled:
		return
	var bit := int(ACTION_BITS.get(action, 0))
	if bit == 0:
		return
	if pressed:
		if (_button_held & bit) == 0:
			_latch |= bit
		_button_held |= bit
	else:
		_button_held &= ~bit


func clear_all() -> void:
	_button_held = 0
	_stick_held = 0
	_latch = 0
	_dir = Vector2.ZERO


func sample() -> Dictionary:
	if not enabled:
		return empty_raw()
	var latch := _latch
	_latch = 0
	return {
		"held": _button_held | _stick_held,
		"latch": latch,
		"dirX": _dir.x,
		"dirY": _dir.y,
	}


func reset_transient() -> void:
	clear_all()
