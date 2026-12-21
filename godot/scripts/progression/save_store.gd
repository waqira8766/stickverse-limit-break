class_name SaveStore
extends RefCounted
## Local profile persistence for the Godot build.
## Port of the observable behavior of src/progression/ProfileStore.ts: load once,
## synchronous `get`, debounced writes (300 ms), listener fan-out, versioned
## document migration, export/import JSON and a memory fallback that keeps
## headless/CI runs working when no writable path exists.
##
## The store lives outside the simulation. Time reads are allowed here (debounce
## and timestamps only) and never feed combat state.

const ProfileApi := preload("res://scripts/progression/profile.gd")

## Mirrors PlayerProfile.SCHEMA_VERSION; the migration hook delegates to
## PlayerProfile.migrate_dict so the document version has one owner.
const SCHEMA_VERSION := 1
const SAVE_DEBOUNCE_MS := 300
const RECORD_KEY := "local-player"
const DEFAULT_PATH := "user://profile.json"
## CI / sandbox fallbacks, tried in order when the requested path is unwritable.
const FALLBACK_PATHS := ["user://stickverse/profile.json", "res://.cache/profile.json"]
const STORAGE_FILE := "file"
const STORAGE_MEMORY := "memory"

var profile: ProfileApi
var path: String = DEFAULT_PATH
var storage_mode: String = STORAGE_FILE
var is_closed: bool = false
var last_error: String = ""
var save_count: int = 0

var _listeners: Dictionary = {}
var _next_listener_id: int = 0
var _dirty: bool = false
var _due_msec: int = -1
var _last_saved_msec: int = 0


## Loads the profile at `initial_path` (pass "" for an in-memory store).
func _init(load_now: int = 0, initial_path: String = DEFAULT_PATH) -> void:
	path = _resolve_path(initial_path)
	_load_or_default(load_now)


static func open(load_path: String = DEFAULT_PATH, load_now: int = 0) -> SaveStore:
	return SaveStore.new(load_now, load_path)


## Test-safe store with no filesystem access.
static func create_memory(load_now: int = 0) -> SaveStore:
	return SaveStore.new(load_now, "")


## Versioned migration hook: rejects documents written by a newer schema and
## normalizes older ones. The per-version transforms live in
## `PlayerProfile.migrate_dict`; bump both SCHEMA_VERSION constants together.
## Result envelope: {ok, error, data}.
static func migrate_document(raw: Dictionary) -> Dictionary:
	return ProfileApi.migrate_dict(raw)


func get_profile() -> ProfileApi:
	return profile


func get_storage_mode() -> String:
	return storage_mode


func is_save_pending() -> bool:
	return _dirty


## Mutates the live profile, then notifies subscribers and schedules a save.
## GDScript has no exceptions, so a failing mutator cannot be rolled back the way
## the TS store does it; validate before mutating.
func update(mutator: Callable) -> void:
	if is_closed:
		push_error("SaveStore.update: store is closed")
		return
	mutator.call(profile)
	commit()


## Notify + debounce after an in-place mutation made by a progression helper.
func commit() -> void:
	if is_closed:
		return
	profile.updated_at = ProfileApi.now_ms()
	_notify()
	schedule_save()


func subscribe(listener: Callable) -> int:
	_next_listener_id += 1
	_listeners[_next_listener_id] = listener
	return _next_listener_id


func unsubscribe(handle: int) -> void:
	_listeners.erase(handle)


func schedule_save(delay_ms: int = SAVE_DEBOUNCE_MS) -> void:
	if is_closed or storage_mode == STORAGE_MEMORY:
		return
	_dirty = true
	_due_msec = _now_msec() + maxi(0, delay_ms)


## Call once per frame from main.gd (outside the sim): flushes a due save.
func tick(now_msec: int = -1) -> bool:
	if is_closed or not _dirty or _due_msec < 0:
		return false
	var current := now_msec if now_msec >= 0 else _now_msec()
	if current < _due_msec:
		return false
	return save_now()


## Cancels the debounce and writes immediately.
func save_now() -> bool:
	if is_closed:
		return false
	_dirty = false
	_due_msec = -1
	save_count += 1
	_last_saved_msec = _now_msec()
	if storage_mode == STORAGE_MEMORY:
		return true

	var document := {
		"key": RECORD_KEY,
		"schemaVersion": ProfileApi.SCHEMA_VERSION,
		"savedAt": ProfileApi.now_ms(),
		"profile": profile.to_dict(),
	}
	var text := JSON.stringify(document, "  ")
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		last_error = "Could not open %s for writing (%d)" % [temp_path, FileAccess.get_open_error()]
		return false
	file.store_string(text)
	file.close()
	last_error = ""

	var directory := DirAccess.open(path.get_base_dir())
	if directory != null:
		if directory.rename(temp_path.get_file(), path.get_file()) != OK:
			last_error = "Could not replace %s" % path
			return _write_direct(text)
		return true
	return _write_direct(text)


func reset(reset_now: int = 0) -> void:
	if is_closed:
		return
	profile = ProfileApi.create_default(reset_now)
	_notify()
	save_now()


func export_json() -> String:
	return profile.export_json("  ")


## Accepts exported profile JSON or a stored record wrapper. Never throws:
## invalid JSON or a newer schema leaves the current profile untouched.
## Result envelope: {ok, error, profile}.
func import_json(text: String, import_now: int = 0) -> Dictionary:
	if is_closed:
		return {"ok": false, "error": "store-closed", "profile": profile}
	var parsed := ProfileApi.parse_json(text, import_now)
	if not bool(parsed["ok"]):
		last_error = String(parsed["error"])
		return {"ok": false, "error": last_error, "profile": profile}
	profile = parsed["profile"]
	_notify()
	save_now()
	return {"ok": true, "error": "", "profile": profile}


## Best-effort final flush; listeners stop firing afterwards.
func close() -> void:
	if is_closed:
		return
	save_now()
	is_closed = true
	_listeners.clear()


func _load_or_default(load_now: int) -> void:
	if path.is_empty():
		storage_mode = STORAGE_MEMORY
		profile = ProfileApi.create_default(load_now)
		_dirty = true
		return
	if not FileAccess.file_exists(path):
		profile = ProfileApi.create_default(load_now)
		# First launch: persist the defaults immediately so the file exists even
		# if the host never pumps `tick()`.
		save_now()
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		last_error = "Could not read %s (%d)" % [path, FileAccess.get_open_error()]
		profile = ProfileApi.create_default(load_now)
		_dirty = true
		return
	var text := file.get_as_text()
	file.close()
	var parsed := ProfileApi.parse_json(text, load_now)
	if not bool(parsed["ok"]):
		# Corrupt or newer-than-build document: keep playing on a fresh profile.
		last_error = String(parsed["error"])
		push_warning("SaveStore: %s; using a default profile." % last_error)
		profile = ProfileApi.create_default(load_now)
		_dirty = true
		return
	profile = parsed["profile"]


func _resolve_path(requested: String) -> String:
	if requested.is_empty():
		storage_mode = STORAGE_MEMORY
		return ""
	var candidates: Array[String] = [requested]
	for fallback: String in FALLBACK_PATHS:
		if not candidates.has(fallback):
			candidates.append(fallback)
	for candidate: String in candidates:
		if _probe_writable(candidate):
			storage_mode = STORAGE_FILE
			return candidate
	storage_mode = STORAGE_MEMORY
	last_error = "No writable profile path; progression is in-memory only."
	return ""


func _probe_writable(candidate: String) -> bool:
	var directory_path := candidate.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory_path):
		if DirAccess.make_dir_recursive_absolute(directory_path) != OK:
			return false
	var probe_path := candidate + ".probe"
	var probe := FileAccess.open(probe_path, FileAccess.WRITE)
	if probe == null:
		return false
	probe.store_string("1")
	probe.close()
	DirAccess.remove_absolute(probe_path)
	return true


func _write_direct(text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		last_error = "Could not write %s (%d)" % [path, FileAccess.get_open_error()]
		return false
	file.store_string(text)
	file.close()
	last_error = ""
	return true


func _notify() -> void:
	for handle: Variant in _listeners.keys():
		var listener: Variant = _listeners[handle]
		if not (listener is Callable):
			continue
		var callable: Callable = listener
		if not callable.is_valid():
			continue
		callable.call(profile)


func _now_msec() -> int:
	return Time.get_ticks_msec()
