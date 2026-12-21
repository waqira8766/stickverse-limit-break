class_name DebugApi
extends RefCounted
## Headless-safe debug surface — port of the `window.STICKVERSE` object that
## src/main.ts exposes to Playwright.
##
## Godot has no window object, so attach() publishes an equivalent Dictionary on
## SceneTree.root metadata under `&"Stickverse"`. MCP tools, integration tests
## and the remote console can then snapshot state, poke values and call commands
## without reaching into gameplay nodes.
##
## Determinism: nothing here reads Time / OS ticks. Callers stamp entries with
## the sim tick, so a log is replay-comparable and never introduces wall clock
## into the simulation.

const META_KEY := &"Stickverse"
const LOG_CAPACITY := 200
const VERSION := "0.4.0-godot"

var _root: Window = null
var _surface: Dictionary = {}
var _entries: Array = []
var _values: Dictionary = {}
var _commands: Dictionary = {}
var _seq: int = 0
var _tick: int = 0

## Debug surface master switch. Disabled surfaces still accept logs but drop
## them, so shipping/QA builds can be toggled without tearing down wiring.
## Declared after the state it mirrors: the setter must never touch a null dict.
var enabled: bool = true:
	set(value):
		enabled = value
		if not _surface.is_empty():
			_surface["enabled"] = value


## Publish the surface on the tree root. Returns false when the node is outside
## the tree (headless unit tests, tooling scripts) instead of erroring.
func attach(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var tree := node.get_tree()
	if tree == null or tree.root == null:
		return false
	_root = tree.root
	_ensure_surface()
	_root.set_meta(META_KEY, _surface)
	return true


func is_attached() -> bool:
	if _root == null or not is_instance_valid(_root):
		return false
	if not _root.has_meta(META_KEY):
		return false
	return is_same(_root.get_meta(META_KEY), _surface)


## Remove the meta entry (only if it is still ours) and drop the surface so the
## Callables do not keep this object alive.
func detach() -> void:
	if _root != null and is_instance_valid(_root) and _root.has_meta(META_KEY):
		if is_same(_root.get_meta(META_KEY), _surface):
			_root.remove_meta(META_KEY)
	_root = null
	_surface = {}


func _ensure_surface() -> void:
	if not _surface.is_empty():
		return
	_surface = {
		"enabled": enabled,
		"version": VERSION,
		"tick": _tick,
		"log": _entries,
		"values": _values,
		"dump": dump,
		"dump_text": dump_text,
		"log_event": log_event,
		"clear_log": clear_log,
		"set_value": set_value,
		"call": call_command,
	}


## The dictionary shared through root metadata (empty until attach()).
func surface() -> Dictionary:
	return _surface


## Stamp the current sim tick; log_event() uses it when no explicit tick is
## passed. Presentation/UI code may advance it freely — it is metadata only.
func set_tick(value: int) -> void:
	_tick = maxi(0, value)
	if not _surface.is_empty():
		_surface["tick"] = _tick


func tick() -> int:
	return _tick


## Append to the 200-entry ring. Payloads are stored by reference (no copy) so
## high-frequency events stay cheap; dump() duplicates before returning.
func log_event(event_name: StringName, payload: Dictionary = {}, event_tick: int = -1) -> Dictionary:
	if not enabled:
		return {}
	var entry := {
		"seq": _seq,
		"tick": _tick if event_tick < 0 else event_tick,
		"event": String(event_name),
		"payload": payload,
	}
	_seq += 1
	_entries.append(entry)
	while _entries.size() > LOG_CAPACITY:
		_entries.pop_front()
	return entry


## Copy of the ring, oldest entry first.
func entries() -> Array:
	return _entries.duplicate()


func clear_log() -> void:
	_entries.clear()
	_seq = 0


func set_value(key: String, value: Variant) -> void:
	_values[key] = value


func get_value(key: String, fallback: Variant = null) -> Variant:
	return _values.get(key, fallback)


func register_command(command_name: String, handler: Callable) -> void:
	if command_name.is_empty() or not handler.is_valid():
		return
	_commands[command_name] = handler


func unregister_command(command_name: String) -> void:
	_commands.erase(command_name)


func command_names() -> PackedStringArray:
	var names := PackedStringArray()
	for key in _commands.keys():
		names.append(str(key))
	names.sort()
	return names


## Invoke a registered command. Unknown names warn and return null so a bad
## tool call cannot take down the game.
func call_command(command_name: String, args: Array = []) -> Variant:
	if not _commands.has(command_name):
		push_warning("DebugApi: unknown command '%s'" % command_name)
		return null
	var handler: Callable = _commands[command_name]
	if not handler.is_valid():
		return null
	return handler.callv(args)


## Auto-log everything on SvcEvents (autoload). Returns an unsubscribe Callable
## so the wiring node can disconnect on teardown.
func bind_events(bus: Object) -> Callable:
	if bus == null or not bus.has_signal("dispatched"):
		return Callable()
	if not bus.is_connected("dispatched", _on_dispatched):
		bus.connect("dispatched", _on_dispatched)
	var source := bus
	return func() -> void:
		if is_instance_valid(source) and source.is_connected("dispatched", _on_dispatched):
			source.disconnect("dispatched", _on_dispatched)


func _on_dispatched(event_name: StringName, payload: Dictionary) -> void:
	log_event(event_name, payload)


## Machine-readable snapshot: the integration-test truth source.
func dump() -> Dictionary:
	return {
		"enabled": enabled,
		"version": VERSION,
		"attached": is_attached(),
		"tick": _tick,
		"seq": _seq,
		"entries": _entries.duplicate(),
		"values": _values.duplicate(true),
		"commands": command_names(),
	}


## Human-readable dump for logs / the in-game console.
func dump_text() -> String:
	var lines := PackedStringArray()
	lines.append("Stickverse debug %s enabled=%s attached=%s tick=%d entries=%d/%d" % [
		VERSION, str(enabled), str(is_attached()), _tick, _entries.size(), LOG_CAPACITY,
	])
	for entry in _entries:
		var row: Dictionary = entry
		lines.append("#%03d t=%-6d %-14s %s" % [
			int(row.get("seq", 0)),
			int(row.get("tick", 0)),
			str(row.get("event", "")),
			str(row.get("payload", {})),
		])
	var keys := _values.keys()
	keys.sort()
	for key in keys:
		lines.append("  %s = %s" % [str(key), str(_values[key])])
	return "\n".join(lines)


## Wipe log + values + commands (used between e2e specs).
func clear() -> void:
	clear_log()
	_values.clear()
	_commands.clear()
