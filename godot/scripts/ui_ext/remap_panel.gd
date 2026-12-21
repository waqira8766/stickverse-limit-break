class_name RemapPanel
extends Control
## Input remapping UI for the Godot 4.8 rebuild (W44).
##
## Lists P1/P2 binding columns for every player action. Click or focus+Enter a
## row to enter "listen" mode: the next InputEventKey, InputEventJoypadButton
## or InputEventJoypadMotion (|axis| > 0.5) is assigned to that action. Esc
## cancels; assigning a binding already used elsewhere in the same column
## warns and swaps the two actions instead of silently stealing.
##
## Ownership seam: persistence and InputMap application stay out of
## scripts/input/ (W15). This panel only produces/consumes the binding
## Dictionary documented in docs/REMAP.md; W15's InputManager calls
## `load_bindings()` and feeds the result back through `apply()`.
##
## Self-test: `RemapPanel.validate_bindings(dict) -> Array[String]`.

signal bindings_changed(bindings: Dictionary)
signal listen_started(player: int, action: String)
signal listen_cancelled()
## Emitted (non-fatal) when the chosen event is already bound in the column.
## The conflict is resolved as a swap before this fires.
signal duplicate_detected(player: int, action: String, existing_action: String)

const SAVE_PATH := "user://input_remap.cfg"
const SAVE_VERSION := 1
## ConfigFile sections are strings; player 1 -> "p1", player 2 -> "p2".
const SECTION_FOR_PLAYER := {1: "p1", 2: "p2"}

## Ordered action list shown in each column (brief: 2 movement + 13 combat).
const ACTIONS: Array[String] = [
	"move_left", "move_right", "crouch", "jump", "dash", "block",
	"light", "heavy", "special1", "special2", "special3", "special4",
	"charge", "transform", "ultimate", "pause",
]

## One binding per action per player (shape documented in docs/REMAP.md).
## Keys prefer Godot named constants; joy defaults use the standard mapping
## GamepadSource (W15) reads, so defaults are coherent out of the box.
const DEFAULT_BINDINGS := {
	1: {
		"move_left": {"type": "key", "value": KEY_A, "axis_dir": 0},
		"move_right": {"type": "key", "value": KEY_D, "axis_dir": 0},
		"crouch": {"type": "key", "value": KEY_S, "axis_dir": 0},
		"jump": {"type": "key", "value": KEY_SPACE, "axis_dir": 0},
		"dash": {"type": "key", "value": KEY_SHIFT, "axis_dir": 0},
		"block": {"type": "key", "value": KEY_J, "axis_dir": 0},
		"light": {"type": "key", "value": KEY_U, "axis_dir": 0},
		"heavy": {"type": "key", "value": KEY_I, "axis_dir": 0},
		"special1": {"type": "key", "value": KEY_KP_7, "axis_dir": 0},
		"special2": {"type": "key", "value": KEY_KP_8, "axis_dir": 0},
		"special3": {"type": "joy_button", "value": JOY_BUTTON_LEFT_STICK, "axis_dir": 0},
		"special4": {"type": "joy_button", "value": JOY_BUTTON_RIGHT_STICK, "axis_dir": 0},
		"charge": {"type": "key", "value": KEY_O, "axis_dir": 0},
		"transform": {"type": "key", "value": KEY_T, "axis_dir": 0},
		"ultimate": {"type": "key", "value": KEY_Y, "axis_dir": 0},
		"pause": {"type": "key", "value": KEY_ESCAPE, "axis_dir": 0},
	},
	2: {
		"move_left": {"type": "key", "value": KEY_LEFT, "axis_dir": 0},
		"move_right": {"type": "key", "value": KEY_RIGHT, "axis_dir": 0},
		"crouch": {"type": "key", "value": KEY_DOWN, "axis_dir": 0},
		"jump": {"type": "key", "value": KEY_UP, "axis_dir": 0},
		"dash": {"type": "key", "value": KEY_DELETE, "axis_dir": 0},
		"block": {"type": "key", "value": KEY_KP_1, "axis_dir": 0},
		"light": {"type": "key", "value": KEY_KP_4, "axis_dir": 0},
		"heavy": {"type": "key", "value": KEY_KP_5, "axis_dir": 0},
		"special1": {"type": "key", "value": KEY_KP_7, "axis_dir": 0},
		"special2": {"type": "key", "value": KEY_KP_8, "axis_dir": 0},
		"special3": {"type": "joy_button", "value": JOY_BUTTON_LEFT_STICK, "axis_dir": 0},
		"special4": {"type": "joy_button", "value": JOY_BUTTON_RIGHT_STICK, "axis_dir": 0},
		"charge": {"type": "key", "value": KEY_KP_9, "axis_dir": 0},
		"transform": {"type": "key", "value": KEY_HOME, "axis_dir": 0},
		"ultimate": {"type": "key", "value": KEY_END, "axis_dir": 0},
		"pause": {"type": "key", "value": KEY_KP_ENTER, "axis_dir": 0},
	},
}

const AXIS_LISTEN_THRESHOLD := 0.5

var _bindings: Dictionary = {}
var _listening: Dictionary = {}  # {player:int, action:String} while capturing
var _row_buttons: Dictionary = {}  # "1:move_left" -> Button
var _listen_hint: String = ""

@onready var _grid: GridContainer = $VBox/Columns
@onready var _status: Label = $VBox/Status
@onready var _reset_button: Button = $VBox/Buttons/ResetButton


func _ready() -> void:
	_bindings = load_bindings()
	_build_rows()
	_reset_button.pressed.connect(_on_reset_pressed)
	_refresh_labels()


## --- Public API (W15 seam) -------------------------------------------------

## Load persisted bindings from user://input_remap.cfg. Returns
## {player:int -> {action:String -> {type:String, value:int, axis_dir:int}}}.
## Missing/invalid entries fall back to defaults so callers never get a
## partial dictionary.
func load_bindings() -> Dictionary:
	var merged: Dictionary = _deep_copy(DEFAULT_BINDINGS)
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return merged
	var version: int = int(cfg.get_value("meta", "version", 0))
	if version != SAVE_VERSION:
		# Unknown future version: keep defaults rather than misread fields.
		return merged
	for player: int in SECTION_FOR_PLAYER:
		var section: String = SECTION_FOR_PLAYER[player]
		if not cfg.has_section(section):
			continue
		for action: String in cfg.get_section_keys(section):
			var parsed := _parse_entry(str(cfg.get_value(section, action, "")))
			if not parsed.is_empty():
				merged[player][action] = parsed
	return merged


## Accept a bindings Dictionary (same shape `load_bindings` returns), adopt it
## as the panel state, persist it, and emit `bindings_changed`. Invalid
## entries are reported by `validate_bindings` and ignored; the caller should
## check that first if it wants strictness.
func apply(bindings: Dictionary) -> void:
	var problems := validate_bindings(bindings)
	if not problems.is_empty():
		push_warning("RemapPanel.apply: %d binding problem(s): %s" % [problems.size(), ", ".join(problems)])
	_bindings = _deep_copy(DEFAULT_BINDINGS)
	for player: int in SECTION_FOR_PLAYER:
		if not bindings.has(player):
			continue
		for action: String in ACTIONS:
			if bindings[player].has(action):
				_bindings[player][action] = _as_entry(bindings[player][action])
	if is_inside_tree():
		_refresh_labels()
	_save(_bindings)
	bindings_changed.emit.call_deferred(_bindings.duplicate(true))


## Current in-memory bindings (what the rows show right now).
func current_bindings() -> Dictionary:
	return _bindings.duplicate(true)


## Static self-test. Returns a list of human-readable problems: missing or
## unknown actions, unknown players, invalid type/value/axis_dir, and
## duplicate event bindings within one player column.
static func validate_bindings(dict: Dictionary) -> Array[String]:
	var problems: Array[String] = []
	if not (dict is Dictionary) or dict.is_empty():
		return ["bindings: dictionary is empty"]
	for player_key: Variant in dict:
		if not (player_key is int and SECTION_FOR_PLAYER.has(player_key)):
			problems.append("player %s: unknown player key" % str(player_key))
			continue
		var column: Dictionary = dict[player_key]
		var seen: Dictionary = {}
		for action: String in ACTIONS:
			if not column.has(action):
				problems.append("p%d: missing action '%s'" % [player_key, action])
				continue
			var entry: Variant = column[action]
			if not (entry is Dictionary):
				problems.append("p%d/%s: entry is not a Dictionary" % [player_key, action])
				continue
			var type_name: String = str(entry.get("type", ""))
			var value: int = int(entry.get("value", -1))
			var axis_dir: int = int(entry.get("axis_dir", 99))
			if type_name not in ["key", "joy_button", "joy_axis"]:
				problems.append("p%d/%s: invalid type '%s'" % [player_key, action, type_name])
				continue
			if value < 0:
				problems.append("p%d/%s: invalid value %d" % [player_key, action, value])
			if type_name == "joy_axis":
				if axis_dir not in [-1, 1]:
					problems.append("p%d/%s: joy_axis needs axis_dir -1 or 1" % [player_key, action])
			elif axis_dir != 0:
				problems.append("p%d/%s: axis_dir must be 0 for %s" % [player_key, action, type_name])
			# Duplicates only count within the same player column; P1 and P2
			# may legitimately share a device's keys.
			var fingerprint := "%s:%d:%d" % [type_name, value, axis_dir]
			if seen.has(fingerprint):
				problems.append("p%d: duplicate binding %s on '%s' and '%s'"
						% [player_key, fingerprint, seen[fingerprint], action])
			else:
				seen[fingerprint] = action
	return problems


## --- UI construction --------------------------------------------------------

func _build_rows() -> void:
	# Column headers (P1 | P2) already exist in the scene; fill the action
	# rows two cells at a time so keyboard focus flows P1 -> P2 per action.
	for action: String in ACTIONS:
		for player: int in SECTION_FOR_PLAYER:
			var button := Button.new()
			button.name = "P%d_%s" % [player, action.to_pascal_case()]
			button.focus_mode = Control.FOCUS_ALL  # keyboard/gamepad navigable
			button.pressed.connect(_on_row_pressed.bind(player, action))
			_grid.add_child(button)
			_row_buttons["%d:%s" % [player, action]] = button


func _on_row_pressed(player: int, action: String) -> void:
	_listening = {"player": player, "action": action}
	_listen_hint = "Listening: P%d %s — press a key/button/axis, Esc to cancel" % [player, action]
	_set_status(_listen_hint)
	listen_started.emit(player, action)


func _on_reset_pressed() -> void:
	_listening = {}
	_bindings = _deep_copy(DEFAULT_BINDINGS)
	_refresh_labels()
	_save(_bindings)
	_set_status("Bindings reset to defaults.")
	bindings_changed.emit(_bindings.duplicate(true))


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


## --- Listen capture ---------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _listening.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		if event.keycode == KEY_ESCAPE:
			_cancel_listen()
			return
		_assign({"type": "key", "value": int(event.keycode), "axis_dir": 0})
	elif event is InputEventJoypadButton and event.pressed:
		get_viewport().set_input_as_handled()
		_assign({"type": "joy_button", "value": int(event.button_index), "axis_dir": 0})
	elif event is InputEventJoypadMotion and absf(event.axis_value) > AXIS_LISTEN_THRESHOLD:
		get_viewport().set_input_as_handled()
		_assign({
			"type": "joy_axis",
			"value": int(event.axis),
			"axis_dir": 1 if event.axis_value > 0.0 else -1,
		})
	elif event is InputEventMouseButton and event.pressed:
		# Clicking anywhere else leaves listen mode.
		_cancel_listen()


func _cancel_listen() -> void:
	_listening = {}
	_set_status("Remap cancelled.")
	listen_cancelled.emit()


func _assign(entry: Dictionary) -> void:
	var player: int = _listening["player"]
	var action: String = _listening["action"]
	_listening = {}
	var fingerprint := "%s:%d:%d" % [entry["type"], entry["value"], entry["axis_dir"]]
	for other: String in ACTIONS:
		if other == action:
			continue
		var existing: Dictionary = _bindings[player][other]
		if "%s:%d:%d" % [existing["type"], existing["value"], existing["axis_dir"]] == fingerprint:
			# Duplicate in the same column: swap instead of stealing, so both
			# actions stay reachable. Across columns it is allowed.
			_bindings[player][other] = _bindings[player][action].duplicate(true)
			duplicate_detected.emit(player, action, other)
			break
	_bindings[player][action] = entry
	_refresh_labels()
	_save(_bindings)
	_set_status("P%d %s = %s" % [player, action, _entry_label(entry)])
	bindings_changed.emit(_bindings.duplicate(true))


## --- Labels & persistence ---------------------------------------------------

func _refresh_labels() -> void:
	for action: String in ACTIONS:
		for player: int in SECTION_FOR_PLAYER:
			var button: Button = _row_buttons["%d:%s" % [player, action]]
			var listening: bool = (not _listening.is_empty()
					and int(_listening["player"]) == player
					and str(_listening["action"]) == action)
			button.text = "%s: %s" % [action, "<press...>" if listening
					else _entry_label(_bindings[player][action])]


func _entry_label(entry: Dictionary) -> String:
	match str(entry["type"]):
		"key":
			return "Key %s" % OS.get_keycode_string(int(entry["value"]))
		"joy_button":
			return "Pad %d" % int(entry["value"])
		"joy_axis":
			return "Pad axis %d %+d" % [int(entry["value"]), int(entry["axis_dir"])]
	return "?"


func _save(bindings: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SAVE_VERSION)
	for player: int in SECTION_FOR_PLAYER:
		var section: String = SECTION_FOR_PLAYER[player]
		for action: String in ACTIONS:
			var entry: Dictionary = bindings[player][action]
			cfg.set_value(section, action, "%s:%d:%d"
					% [entry["type"], int(entry["value"]), int(entry["axis_dir"])])
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		push_warning("RemapPanel: could not save %s (error %d)" % [SAVE_PATH, err])


static func _parse_entry(text: String) -> Dictionary:
	var parts := text.split(":")
	if parts.size() != 3:
		return {}
	var entry := {
		"type": parts[0],
		"value": int(parts[1]),
		"axis_dir": int(parts[2]),
	}
	# Same rules validate_bindings enforces for a single entry, without
	# dragging in the whole-column missing-action noise.
	var type_name: String = entry["type"]
	if type_name not in ["key", "joy_button", "joy_axis"] or entry["value"] < 0:
		return {}
	if type_name == "joy_axis":
		return entry if entry["axis_dir"] in [-1, 1] else {}
	return entry if entry["axis_dir"] == 0 else {}


static func _as_entry(value: Variant) -> Dictionary:
	return {
		"type": str(value.get("type", "")),
		"value": int(value.get("value", -1)),
		"axis_dir": int(value.get("axis_dir", 0)),
	}


static func _deep_copy(source: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in source:
		var column: Dictionary = {}
		for action: String in source[key]:
			column[action] = (source[key][action] as Dictionary).duplicate(true)
		out[key] = column
	return out
