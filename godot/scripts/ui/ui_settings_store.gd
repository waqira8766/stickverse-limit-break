class_name UiSettingsStore
extends RefCounted
## Settings + input-binding persistence for the menu layer.
##
## Mirrors the `GameSettings` surface from src/core/Settings.ts, but stores to
## `user://settings.cfg` through ConfigFile (Godot-native, no JSON file to
## migrate). UI screens read and write this store; they never touch the core
## settings module directly, so W1 can adopt it as the single source later.
##
## Bindings are persisted in the same file and exposed as a signal. The store
## does NOT rewrite InputMap global actions — W15 owns input actions. It exposes
## `get_key` / `get_pad` so the input layer can build its action table from the
## same data.

signal changed(values: Dictionary)

const CONFIG_PATH := "user://settings.cfg"

const DEFAULT_VALUES := {
	"quality": "medium",
	"master_volume": 0.8,
	"sfx_volume": 0.85,
	"music_volume": 0.55,
	"touch_controls": "auto",
	"touch_scale": 1.0,
	"touch_opacity": 0.9,
	"touch_deadzone": 0.14,
	"left_handed": false,
	"fullscreen": false,
	"reduce_motion": false,
	"show_fps": false,
	"screen_shake": 1.0,
	"flash_intensity": 1.0,
}

## Combat actions listed in the remap panel, in reading order.
const ACTIONS := [
	{ "id": "light", "label": "LIGHT" },
	{ "id": "heavy", "label": "HEAVY" },
	{ "id": "special1", "label": "SPECIAL I" },
	{ "id": "special2", "label": "SPECIAL II" },
	{ "id": "special3", "label": "SPECIAL III" },
	{ "id": "special4", "label": "SPECIAL IV" },
	{ "id": "ultimate", "label": "ULTIMATE" },
	{ "id": "dash", "label": "DASH" },
	{ "id": "block", "label": "GUARD" },
	{ "id": "charge", "label": "CHARGE" },
	{ "id": "transform", "label": "LIMIT BREAK" },
	{ "id": "pause", "label": "PAUSE" },
]

const DEFAULT_KEYS := {
	"p1": {
		"light": KEY_J, "heavy": KEY_K, "special1": KEY_U, "special2": KEY_I,
		"special3": KEY_O, "special4": KEY_L, "ultimate": KEY_H,
		"dash": KEY_SPACE, "block": KEY_SHIFT, "charge": KEY_C,
		"transform": KEY_T, "pause": KEY_ESCAPE,
	},
	"p2": {
		"light": KEY_KP_1, "heavy": KEY_KP_2, "special1": KEY_KP_4, "special2": KEY_KP_5,
		"special3": KEY_KP_7, "special4": KEY_KP_8, "ultimate": KEY_KP_6,
		"dash": KEY_KP_0, "block": KEY_KP_ENTER, "charge": KEY_KP_ADD,
		"transform": KEY_KP_SUBTRACT, "pause": KEY_BACKSPACE,
	},
}

const DEFAULT_PADS := {
	"p1": {
		"light": 2, "heavy": 3, "special1": 0, "special2": 1,
		"special3": 9, "special4": 10, "ultimate": -1,
		"dash": 4, "block": 10, "charge": -1,
		"transform": -1, "pause": 6,
	},
	"p2": {
		"light": 2, "heavy": 3, "special1": 0, "special2": 1,
		"special3": 9, "special4": 10, "ultimate": -1,
		"dash": 4, "block": 10, "charge": -1,
		"transform": -1, "pause": 6,
	},
}

var values: Dictionary = DEFAULT_VALUES.duplicate(true)
var bindings: Dictionary = {}


func _init() -> void:
	bindings = _default_bindings()
	load_file()


func _default_bindings() -> Dictionary:
	var out: Dictionary = {}
	for player_key in ["p1", "p2"]:
		var keys: Dictionary = DEFAULT_KEYS[player_key]
		var pads: Dictionary = DEFAULT_PADS[player_key]
		var player_bindings: Dictionary = {}
		for action in keys.keys():
			player_bindings[action] = {
				"key": int(keys[action]),
				"pad": int(pads.get(action, -1)),
			}
		out[player_key] = player_bindings
	return out


func load_file() -> void:
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return
	for key in DEFAULT_VALUES.keys():
		values[key] = config.get_value("settings", key, DEFAULT_VALUES[key])
	for player_key in ["p1", "p2"]:
		var player_bindings: Dictionary = bindings[player_key]
		var default_keys: Dictionary = DEFAULT_KEYS[player_key]
		for action in default_keys.keys():
			var fallback: Dictionary = player_bindings.get(action, { "key": int(default_keys[action]), "pad": -1 })
			var key_code: int = int(config.get_value("bindings", "%s_%s_key" % [player_key, action], fallback.get("key", -1)))
			var pad_code: int = int(config.get_value("bindings", "%s_%s_pad" % [player_key, action], fallback.get("pad", -1)))
			player_bindings[action] = { "key": key_code, "pad": pad_code }
		bindings[player_key] = player_bindings


func save() -> void:
	var config := ConfigFile.new()
	for key in values.keys():
		config.set_value("settings", key, values[key])
	for player_key in ["p1", "p2"]:
		var player_bindings: Dictionary = bindings[player_key]
		for action in player_bindings.keys():
			var entry: Dictionary = player_bindings[action]
			config.set_value("bindings", "%s_%s_key" % [player_key, action], int(entry.get("key", -1)))
			config.set_value("bindings", "%s_%s_pad" % [player_key, action], int(entry.get("pad", -1)))
	config.save(CONFIG_PATH)


## Mirror the W44 RemapPanel binding document into settings.cfg. The panel owns
## `user://input_remap.cfg`; this keeps the profile-style config complete so a
## single file can restore settings + navigation bindings for the menu layer.
func save_remap_snapshot(snapshot: Dictionary) -> void:
	var config := ConfigFile.new()
	config.load(CONFIG_PATH)
	config.set_value("remap", "bindings", snapshot)
	config.save(CONFIG_PATH)


func get_value(key: String, fallback: Variant = null) -> Variant:
	return values.get(key, fallback if fallback != null else DEFAULT_VALUES.get(key))


func set_value(key: String, value: Variant, save_now: bool = true) -> void:
	if values.get(key) == value:
		return
	values[key] = value
	if save_now:
		save()
	changed.emit(values)


func reset_defaults() -> void:
	values = DEFAULT_VALUES.duplicate(true)
	bindings = _default_bindings()
	save()
	changed.emit(values)


func player_key(player_index: int) -> String:
	return "p2" if player_index == 1 else "p1"


func get_binding(player_index: int, action: String) -> Dictionary:
	var player_bindings: Dictionary = bindings.get(player_key(player_index), {})
	var entry: Dictionary = player_bindings.get(action, { "key": -1, "pad": -1 })
	return entry


func get_key(player_index: int, action: String) -> int:
	return int(get_binding(player_index, action).get("key", -1))


func get_pad(player_index: int, action: String) -> int:
	return int(get_binding(player_index, action).get("pad", -1))


func set_binding(player_index: int, action: String, source: String, code: int) -> void:
	var key_name := player_key(player_index)
	if not bindings.has(key_name):
		bindings[key_name] = {}
	var player_bindings: Dictionary = bindings[key_name]
	if not player_bindings.has(action):
		player_bindings[action] = { "key": -1, "pad": -1 }
	var entry: Dictionary = player_bindings[action]
	if source == "pad":
		entry["pad"] = code
	else:
		entry["key"] = code
	player_bindings[action] = entry
	save()
	changed.emit(values)


## Bind the first key / joypad button inside an input event. Returns an empty
## dictionary when the event is not a remappable source.
static func event_to_binding(event: InputEvent) -> Dictionary:
	var key_event := event as InputEventKey
	if key_event != null and key_event.pressed and not key_event.echo:
		return { "source": "key", "code": int(key_event.keycode) }
	var pad_event := event as InputEventJoypadButton
	if pad_event != null and pad_event.pressed:
		return { "source": "pad", "code": int(pad_event.button_index) }
	return {}


static func key_text(code: int) -> String:
	if code <= 0:
		return "—"
	var text := OS.get_keycode_string(code)
	return text.to_upper() if text.length() <= 3 else text


static func pad_text(code: int) -> String:
	if code < 0:
		return "—"
	return "PAD %d" % code
