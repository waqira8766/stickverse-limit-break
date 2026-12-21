class_name KeyboardSource
extends InputSource
## Physical-key source — port of src/input/Keyboard.ts.
##
## Defaults use physical key codes (layout-independent, like `event.code`).
## Taps shorter than one tick survive: a keydown that starts and ends between
## two `sample()` calls still lands in `latch`. Key repeats never re-latch.
##
## Deterministic test/replay hooks: `simulate_key_down`, `simulate_key_up`,
## `simulate_blur` drive the same state machine as the per-frame `poll()`.

const DEFAULT_P1 := {
	"Left": [KEY_A],
	"Right": [KEY_D],
	"Up": [KEY_W],
	"Down": [KEY_S],
	"Light": [KEY_J],
	"Heavy": [KEY_K],
	"Special1": [KEY_L],
	"Special2": [KEY_I],
	"Special3": [KEY_O],
	"Special4": [KEY_P],
	"Block": [KEY_SHIFT],
	"Dash": [KEY_SPACE],
	"Charge": [KEY_C],
	"Ultimate": [KEY_U],
	"Transform": [KEY_T],
	"Pause": [KEY_ESCAPE],
	"Start": [KEY_ENTER],
}

const DEFAULT_P2 := {
	"Left": [KEY_LEFT],
	"Right": [KEY_RIGHT],
	"Up": [KEY_UP],
	"Down": [KEY_DOWN],
	"Light": [KEY_KP_1],
	"Heavy": [KEY_KP_2],
	"Special1": [KEY_KP_4],
	"Special2": [KEY_KP_5],
	"Special3": [KEY_KP_7],
	"Special4": [KEY_KP_8],
	"Block": [KEY_KP_0],
	"Dash": [KEY_KP_ENTER],
	"Charge": [KEY_KP_3],
	"Ultimate": [KEY_KP_6],
	"Transform": [KEY_KP_9],
	"Pause": [KEY_BACKSPACE],
	"Start": [KEY_KP_ADD],
}

## Keys that must never be intercepted (OS/browser behavior stays intact).
const BLOCKED_KEYS := [KEY_TAB, KEY_F5, KEY_F12]

var bindings: Dictionary = {}
var enabled: bool = true
var player: int = 0
## Optional Callable invoked on the Pause key's rising edge (no autorepeat).
var on_pause: Callable = Callable()

var _down := {}  # keycode(int) -> true
var _latch: int = 0
# Last physical state seen by poll(), for edge detection against the hardware.
var _poll_down := {}


func _init(p_player: int = 0, p_bindings: Dictionary = {}) -> void:
	kind = KIND_KEYBOARD
	player = maxi(0, p_player)
	label = "Keyboard P%d" % (player + 1)
	bindings = p_bindings if not p_bindings.is_empty() else default_bindings(player)


static func default_bindings(player: int) -> Dictionary:
	var out := {}
	var src: Dictionary = DEFAULT_P1 if player == 0 else DEFAULT_P2
	for action: String in src:
		out[action] = (src[action] as Array).duplicate()
	return out


## Merge persisted bindings over defaults, rejecting junk (port of
## sanitizeBindings): unknown actions, non-array lists and non-int codes are
## dropped; an explicitly empty array is an intentional unbind.
static func sanitize_bindings(player: int, value: Variant) -> Dictionary:
	var out := default_bindings(player)
	if not (value is Dictionary):
		return out
	for action: String in value:
		if not out.has(action):
			continue
		var codes: Variant = value[action]
		if not (codes is Array):
			continue
		var clean: Array = []
		for code: Variant in codes:
			if code is int and code > 0:
				clean.append(code)
		var unique := []
		for code: Variant in clean:
			if not unique.has(code):
				unique.append(code)
		if not (codes as Array).is_empty() and unique.is_empty():
			continue
		out[action] = unique
	return out


func set_bindings(p_bindings: Dictionary) -> void:
	bindings = p_bindings
	reset_transient()


func set_enabled(value: bool) -> void:
	if enabled == value:
		return
	enabled = value
	# A disabled source must not leak held keys or queued taps into a later enable.
	reset_transient()


func action_for_code(code: int) -> String:
	for action: String in bindings:
		var codes: Array = bindings[action]
		if codes.has(code):
			return action
	return ""


## Per-render-frame hardware poll. Rising edges latch so taps shorter than one
## 60 Hz tick still register when the integrator calls this every frame.
func poll() -> void:
	if not enabled:
		return
	for action: String in bindings:
		for code: Variant in bindings[action]:
			var key := int(code)
			var down := Input.is_physical_key_pressed(key)
			if down and not _poll_down.get(key, false):
				_apply_key(key, false)
			if not down and _poll_down.get(key, false):
				_down.erase(key)
			_poll_down[key] = down


## Shared keydown state mutation for poll() and the test hooks.
func _apply_key(code: int, repeat: bool) -> void:
	if not enabled or BLOCKED_KEYS.has(code):
		return
	var action := action_for_code(code)
	if action.is_empty():
		return
	if action == "Pause":
		# Autorepeat must not toggle pause repeatedly; drop taps queued before
		# the pause so they cannot fire as phantom presses on unpause.
		if not repeat and on_pause.is_valid():
			on_pause.call()
			_latch = 0
		return
	if not _down.has(code):
		_latch |= int(ACTION_BITS[action])
	_down[code] = true


func simulate_key_down(code: int, repeat: bool = false) -> void:
	_apply_key(code, repeat)


func simulate_key_up(code: int) -> void:
	_down.erase(code)


func simulate_blur() -> void:
	reset_transient()


func reset_transient() -> void:
	_down.clear()
	_latch = 0
	_poll_down.clear()


func sample() -> Dictionary:
	if not enabled:
		return empty_raw()
	# Pause is callback-driven; Start travels with the normal mask so the
	# contract matches touch/gamepad consumers.
	var held: int = 0
	for action: String in bindings:
		if action == "Pause":
			continue
		for code: Variant in bindings[action]:
			if _down.has(int(code)):
				held |= int(ACTION_BITS[action])
				break
	var latch := _latch
	_latch = 0
	return {"held": held, "latch": latch, "dirX": 0.0, "dirY": 0.0}


func connected() -> bool:
	return enabled
