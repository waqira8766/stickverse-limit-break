class_name GamepadSource
extends InputSource
## Polled standard-mapping gamepad source — port of src/input/Gamepad.ts.
##
## Buttons use the WSC/SDL standard mapping indices (Godot's JoyButton enum
## matches it); triggers are axes and count as pressed past 0.5. Sampling is
## edge-based: buttons newly held since the previous sample arrive through
## `latch`, which InputManager folds into `pressed` exactly once.
##
## Disconnect, disable paths drop held/latched state so a removed pad can never
## leave an input stuck on.

## Left-stick radial deadzone default (brief: 0.25; TS used 0.22).
const DEFAULT_STICK_DEADZONE := 0.25
const MAX_STICK_DEADZONE := 0.95
## Analog triggers count as pressed once they pass this value.
const BUTTON_VALUE_THRESHOLD := 0.5

## Standard-mapping index -> intent bit. Movement also comes from the left
## stick; d-pad bits let digital sticks play precisely. Triggers read as axes
## (JOY_AXIS_TRIGGER_LEFT/RIGHT), so indices 6/7 here are unused placeholders.
const STANDARD_BUTTON_BITS := {
	JOY_BUTTON_A: 1 << 4,        # 0  south face  -> Light
	JOY_BUTTON_B: 1 << 5,        # 1  east face   -> Heavy
	JOY_BUTTON_X: 1 << 6,        # 2  west face   -> Special1
	JOY_BUTTON_Y: 1 << 7,        # 3  north face  -> Special2
	JOY_BUTTON_LEFT_SHOULDER: 1 << 10,   # 9  LB -> Block
	JOY_BUTTON_RIGHT_SHOULDER: 1 << 11,  # 10 RB -> Dash
	JOY_BUTTON_BACK: 1 << 14,    # 4  back/select -> Transform
	JOY_BUTTON_START: 1 << 15,   # 6  start       -> Pause
	JOY_BUTTON_LEFT_STICK: 1 << 8,   # 7  L3 -> Special3
	JOY_BUTTON_RIGHT_STICK: 1 << 9,  # 8  R3 -> Special4
	JOY_BUTTON_DPAD_UP: 1 << 2,
	JOY_BUTTON_DPAD_DOWN: 1 << 3,
	JOY_BUTTON_DPAD_LEFT: 1 << 0,
	JOY_BUTTON_DPAD_RIGHT: 1 << 1,
}

signal pad_connected(device: int)
signal pad_disconnected(device: int)

var player_index: int = 0
var enabled: bool = true
var on_pause: Callable = Callable()

var _deadzone: float = DEFAULT_STICK_DEADZONE
var _last_held: int = 0
var _poll_held: int = 0
var _event_latch: int = 0
## Set while the Pause button is physically down; dedupes callback reporting.
var _pause_down: bool = false
var _connected: bool = false


func _init(p_player_index: int = 0, p_deadzone: float = DEFAULT_STICK_DEADZONE) -> void:
	kind = KIND_GAMEPAD
	player_index = maxi(0, p_player_index)
	label = "Gamepad %d" % (player_index + 1)
	_deadzone = clamp_deadzone(p_deadzone)
	# Godot exposes hotplug as a singleton signal; relay it as our own so the
	# manager/UI can react without polling.
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	_connected = connected()


func set_deadzone(value: float) -> void:
	_deadzone = clamp_deadzone(value)


func get_deadzone() -> float:
	return _deadzone


static func clamp_deadzone(value: float) -> float:
	if not is_finite(value):
		return DEFAULT_STICK_DEADZONE
	return clampf(value, 0.0, MAX_STICK_DEADZONE)


func set_enabled(value: bool) -> void:
	if enabled == value:
		return
	enabled = value
	reset_transient()


## True when a usable pad exists for this slot. P2 never falls back to another
## pad; P1 may use any pad (sparse indices), mirroring findPad in the TS source.
func connected() -> bool:
	return _find_pad() != -1


func _find_pad() -> int:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return -1
	if pads.has(player_index):
		return player_index
	if player_index != 0:
		return -1
	return int(pads[0])


## Radial deadzone: inside the radius the stick reads neutral, outside it the
## analog throw is preserved (InputManager clamps the final frame).
static func apply_stick_deadzone(x: float, y: float, deadzone: float) -> Vector2:
	var cx := clampf(x, -1.0, 1.0)
	var cy := clampf(y, -1.0, 1.0)
	if Vector2(cx, cy).length() <= maxf(0.0, deadzone):
		return Vector2.ZERO
	return Vector2(cx, cy)


## Pure pad polling step (port of readPadRaw): edges from held & ~prev,
## plus any externally latched taps.
func read_pad_raw(held: int, prev_held: int, event_latch: int, dir: Vector2) -> Dictionary:
	return {
		"held": held,
		"latch": (held & ~prev_held) | event_latch,
		"dirX": dir.x,
		"dirY": dir.y,
	}


func _read_held(device: int) -> int:
	var held: int = 0
	for btn: int in STANDARD_BUTTON_BITS:
		if Input.is_joy_button_pressed(device, btn):
			held |= int(STANDARD_BUTTON_BITS[btn])
	if Input.get_joy_axis(device, JOY_AXIS_TRIGGER_LEFT) > BUTTON_VALUE_THRESHOLD:
		held |= 1 << 12  # Charge
	if Input.get_joy_axis(device, JOY_AXIS_TRIGGER_RIGHT) > BUTTON_VALUE_THRESHOLD:
		held |= 1 << 13  # Ultimate
	return held


## Per-render-frame poll hook: accumulates sub-tick taps into the event latch
## so a press+release between two fixed ticks still registers.
func poll() -> void:
	if not enabled:
		return
	var device := _find_pad()
	if device == -1:
		reset_transient()
		return
	_event_latch |= _read_held(device) & ~_last_held


func sample() -> Dictionary:
	if not enabled:
		return empty_raw()
	var device := _find_pad()
	if device == -1:
		# Forget the previous pad's state so a reconnect starts with a clean edge.
		reset_transient()
		return empty_raw()
	var held := _read_held(device)
	var dir := apply_stick_deadzone(
		Input.get_joy_axis(device, JOY_AXIS_LEFT_X),
		Input.get_joy_axis(device, JOY_AXIS_LEFT_Y),
		_deadzone)
	var raw := read_pad_raw(held, _last_held, _event_latch, dir)
	_last_held = int(raw["held"])
	_event_latch = 0

	# Poll-based Pause edge, deduped while the button is down.
	if (int(raw["held"]) & (1 << 15)) != 0:
		if not _pause_down:
			_pause_down = true
			if on_pause.is_valid():
				on_pause.call()
	else:
		_pause_down = false
	return raw


func reset_transient() -> void:
	_last_held = 0
	_event_latch = 0
	_pause_down = false


func dispose() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	reset_transient()
	enabled = false


func _on_joy_connection_changed(device: int, p_connected: bool) -> void:
	if p_connected:
		pad_connected.emit(device)
	else:
		# Clear edges for our slot so no button stays stuck between polls; the
		# next sample() also self-heals when the pad is simply gone.
		if device == player_index or player_index == 0:
			reset_transient()
		pad_disconnected.emit(device)
