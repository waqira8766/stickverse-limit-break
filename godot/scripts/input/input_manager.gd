class_name InputManager
extends RefCounted
## Merges input backends into the final per-tick frame — port of InputManager
## in src/input/InputFrame.ts plus the remap persistence the TS build kept in
## localStorage (here: user://input.cfg).
##
## Edge detection: pressed = (held & ~prevHeld) | latch — sub-tick taps arrive
## through the sources' latch and land exactly once. The last BUFFER_SIZE
## frames are kept for chain-window checks.

const BUFFER_SIZE := 8
const REMAP_PATH := "user://input.cfg"
const REMAP_VERSION := 1

const SimInputScript := preload("res://scripts/core/input_frame.gd")
const InputSourceScript := preload("res://scripts/input/input_source.gd")
const KeyboardSourceScript := preload("res://scripts/input/keyboard_source.gd")

## Structural typing note: sources are duck-typed against InputSource
## (sample/connected/reset_transient/dispose) so test stubs and future
## replay/AI sources can be passed without inheritance.

## All active backends for one player; keyboard + pad + touch may coexist.
var sources: Array = []

## Last produced frame per source object id (edge detection state).
var _prev_held := {}  # source instance id (int) -> held mask
var buffer: Array[Dictionary] = []

## Remap tables: player index -> {action: Array[keycode]}. Applied to
## KeyboardSource instances by apply_remaps().
var remaps := {}  # player -> Dictionary
## Touch layout persistence travels with the same file (null = defaults).
var touch_layout_data: Variant = null


func add_source(p_source) -> void:
	sources.append(p_source)


func remove_source(p_source) -> void:
	sources.erase(p_source)
	_prev_held.erase(p_source.get_instance_id())


func clear_sources() -> void:
	sources.clear()
	_prev_held.clear()
	buffer.clear()


## Fold one raw sample into a frame (port of InputManager.makeFrame): edge
## detection against this source's previous held mask, then digital direction
## bits add onto the analog dir values.
func make_frame(p_source, raw: Dictionary) -> Dictionary:
	var id: int = int(p_source.get_instance_id())
	var prior := int(_prev_held.get(id, 0))
	var held := int(raw.get("held", 0))
	var pressed := (held & ~prior) | int(raw.get("latch", 0))
	_prev_held[id] = held
	var dir_x := float(raw.get("dirX", 0.0))
	var dir_y := float(raw.get("dirY", 0.0))
	if (held & (1 << 0)) != 0:
		dir_x -= 1.0
	if (held & (1 << 1)) != 0:
		dir_x += 1.0
	if (held & (1 << 2)) != 0:
		dir_y -= 1.0
	if (held & (1 << 3)) != 0:
		dir_y += 1.0
	var frame := SimInputScript.make(held, pressed, dir_x, dir_y)
	return frame


## Sample every connected source, merge, and produce the tick frame. Also
## pushes it into the chain-window buffer.
func sample_tick() -> Dictionary:
	var merged := InputSourceScript.empty_raw()
	for src in sources:
		if src.connected():
			merged = InputSourceScript.merge_raw(merged, src.sample())
	var frame := make_frame_from_raw(merged)
	buffer.append(frame)
	if buffer.size() > BUFFER_SIZE:
		buffer.pop_front()
	return frame


## Same fold as make_frame but keyed on a raw sample instead of a source
## (used for the merged frame, whose edge state is tracked as id 0).
func make_frame_from_raw(raw: Dictionary) -> Dictionary:
	var prior := int(_prev_held.get(0, 0))
	var held := int(raw.get("held", 0))
	var pressed := (held & ~prior) | int(raw.get("latch", 0))
	_prev_held[0] = held
	var dir_x := float(raw.get("dirX", 0.0))
	var dir_y := float(raw.get("dirY", 0.0))
	if (held & (1 << 0)) != 0:
		dir_x -= 1.0
	if (held & (1 << 1)) != 0:
		dir_x += 1.0
	if (held & (1 << 2)) != 0:
		dir_y -= 1.0
	if (held & (1 << 3)) != 0:
		dir_y += 1.0
	return SimInputScript.make(held, pressed, dir_x, dir_y)


## True when the button was pressed within the last `ticks` buffered frames
## (inclusive of the newest). Chain windows read this, not raw pressed masks.
func pressed_in_window(bit: int, ticks: int = BUFFER_SIZE) -> bool:
	var count := mini(ticks, buffer.size())
	for i in range(buffer.size() - count, buffer.size()):
		if SimInputScript.is_pressed(buffer[i], bit):
			return true
	return false


## Drop edge state and buffer (round start, focus loss, source changes).
func reset() -> void:
	_prev_held.clear()
	buffer.clear()
	for src in sources:
		src.reset_transient()


## Poll sources that implement sub-tick edge capture.
func poll_sources() -> void:
	for src in sources:
		if src != null and src.has_method("poll"):
			src.poll()


## Dispose active sources and release references.
func dispose() -> void:
	for src in sources:
		if src != null and src.has_method("dispose"):
			src.dispose()
	clear_sources()


## Apply the loaded remap tables to any KeyboardSource in the pool.
func apply_remaps() -> void:
	for src in sources:
		if src is KeyboardSourceScript:
			var kb = src  # Untyped: dynamic access to KeyboardSource members.
			if remaps.has(kb.player):
				kb.set_bindings(KeyboardSourceScript.sanitize_bindings(kb.player, remaps[kb.player]))


# --- Persistence ------------------------------------------------------------

## Format (user://input.cfg, JSON):
## { "version": 1, "remaps": {"0": {"Light": [74]}, "1": {}}, "touch": {...} }
func save_remaps() -> bool:
	var payload := {
		"version": REMAP_VERSION,
		"remaps": {},
		"touch": touch_layout_data,
	}
	for player: int in remaps:
		payload["remaps"][str(player)] = remaps[player]
	var file := FileAccess.open(REMAP_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	return true


func load_remaps() -> void:
	remaps = {0: {}, 1: {}}
	touch_layout_data = null
	if not FileAccess.file_exists(REMAP_PATH):
		return
	var file := FileAccess.open(REMAP_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		return  # Corrupt file: defaults are safe.
	var d: Dictionary = parsed
	if int(d.get("version", 0)) != REMAP_VERSION:
		return
	var raw_remaps: Variant = d.get("remaps")
	if raw_remaps is Dictionary:
		for player: Variant in raw_remaps:
			var idx := int(player)
			if idx == 0 or idx == 1:
				remaps[idx] = KeyboardSourceScript.sanitize_bindings(idx, raw_remaps[player])
	touch_layout_data = d.get("touch")
