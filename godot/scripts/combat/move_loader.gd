class_name MoveLoader
extends RefCounted
## Fighter definition loader — reads godot/data/fighters/<id>.json (schema in
## godot/CONTRACTS.md) into a typed runtime envelope:
##
##   {
##     "id": StringName,
##     "moves": Dictionary,            # StringName -> MoveDef
##     "normal_set": Dictionary,       # light_chain: Array[StringName],
##                                     # heavy/forward_heavy/down_heavy/
##                                     # air_light/air_heavy: StringName
##     "specials": Array[StringName],
##     "ultimate": StringName,
##     "forms": Array[Dictionary],
##     "stats": Dictionary,
##     "style": Dictionary,
##     "meta": Dictionary,             # id, name, universe, archetype,
##                                     # unlock_cost, challenge, source
##   }
##
## Missing data is a supported boot state while the roster export (W5) lands:
## load_fighter() pushes a warning and returns an EMPTY Dictionary — a typed
## Dictionary cannot hold null — so callers must guard with .is_empty().
## Misses are never cached, so a file that appears later loads on next call.
## Loaded envelopes are cached by lowercase id and shared read-only.
## load_fighter_json() exposes the same file as the raw schema Dictionary for
## consumers (FighterSim.normalize_fighter) that still expect plain moves.

const DATA_DIR := "res://data/fighters"
const REQUIRED_NORMALS := 8
const REQUIRED_SPECIALS := 4
const NORMAL_SET_KEYS := ["heavy", "forward_heavy", "down_heavy", "air_light", "air_heavy"]

static var _cache: Dictionary = {}
static var _raw_cache: Dictionary = {}


# --- public API ------------------------------------------------------------

## Load and cache one fighter. `fighter_id` accepts String or StringName (state
## dictionaries carry String move/fighter ids). Empty Dictionary when the JSON
## is absent or unreadable; check is_empty() before use.
static func load_fighter(fighter_id: Variant) -> Dictionary:
	var key := _normalize_id(fighter_id)
	if key.is_empty():
		push_warning("MoveLoader: empty fighter id")
		return {}
	if _cache.has(key):
		return _cache[key]
	var root := load_fighter_json(key)
	if root.is_empty():
		return {}
	var definition := from_dictionary(root, _path_for(key))
	if definition.is_empty():
		return {}
	_cache[key] = definition
	return definition


## Parse and cache the raw fighter JSON root (the exact CONTRACTS schema shape).
## FighterSim.normalize_fighter() and presentation tools that still want plain
## dictionaries consume this; it shares the file read with load_fighter().
## The cached root is SHARED AND READ-ONLY — duplicate(true) before mutating.
## Missing/unreadable/non-object JSON returns an empty Dictionary + warning.
static func load_fighter_json(fighter_id: Variant) -> Dictionary:
	var key := _normalize_id(fighter_id)
	if key.is_empty():
		push_warning("MoveLoader: empty fighter id")
		return {}
	if _raw_cache.has(key):
		return _raw_cache[key]
	var path := _path_for(key)
	if not FileAccess.file_exists(path):
		push_warning("MoveLoader: no fighter data at %s yet (roster export pending)" % path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("MoveLoader: cannot open %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return {}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning("MoveLoader: %s parse error on line %d: %s" % [
			path, json.get_error_line(), json.get_error_message(),
		])
		return {}
	if not json.data is Dictionary:
		push_warning("MoveLoader: %s root must be a JSON object" % path)
		return {}
	var root: Dictionary = json.data
	_raw_cache[key] = root
	return root


## Build an envelope from an already-parsed dictionary (tests, tools, or a
## future bundled export that skips FileAccess). Never cached.
static func from_dictionary(root: Dictionary, path_hint: String = "<memory>") -> Dictionary:
	var fighter_id := _coerce_string(root.get("id", null), "").strip_edges().to_lower()
	if fighter_id.is_empty():
		push_warning("MoveLoader: fighter data at %s has no id; skipped" % path_hint)
		return {}

	var moves: Dictionary = {}
	var raw_moves: Variant = root.get("moves", null)
	var entries: Array = []
	if raw_moves is Array:
		entries = raw_moves
	elif raw_moves is Dictionary:
		# Tolerate an id-keyed map if an exporter emits one; CONTRACTS uses an array.
		var move_map: Dictionary = raw_moves
		entries = move_map.values()
	else:
		push_warning("MoveLoader: %s has no moves[] array" % path_hint)
	for entry in entries:
		if not entry is Dictionary:
			push_warning("MoveLoader: %s contains a non-object move; skipped" % path_hint)
			continue
		var move := MoveDef.from_dict(entry)
		var move_id := move.get_id()
		if move_id == &"":
			push_warning("MoveLoader: %s contains a move without id; skipped" % path_hint)
			continue
		if moves.has(move_id):
			push_warning("MoveLoader: %s duplicate move id %s; kept first" % [path_hint, move_id])
			continue
		moves[move_id] = move

	var challenge_value: Variant = root.get("challenge", null)
	var challenge: Variant = null
	if challenge_value is Dictionary:
		var challenge_dict: Dictionary = challenge_value
		challenge = challenge_dict.duplicate(true)

	var meta := {
		"id": StringName(fighter_id),
		"name": _coerce_string(root.get("name", null), fighter_id),
		"universe": StringName(_coerce_string(root.get("universe", null), "")),
		"archetype": StringName(_coerce_string(root.get("archetype", null), "")),
		"unlock_cost": _to_int(root.get("unlockCost", null), 0),
		"challenge": challenge,
		"source": path_hint,
	}

	return {
		"id": StringName(fighter_id),
		"moves": moves,
		"normal_set": _parse_normal_set(root.get("normalSet", null)),
		"specials": _to_string_names(root.get("specials", null)),
		"ultimate": _to_string_name(root.get("ultimate", null)),
		"forms": _dict_array(root.get("forms", null)),
		"stats": _dict_copy(root.get("stats", null)),
		"style": _dict_copy(root.get("style", null)),
		"meta": meta,
	}


## True when the fighter JSON exists on disk (may still fail to parse).
static func has_fighter(fighter_id: Variant) -> bool:
	var key := _normalize_id(fighter_id)
	return not key.is_empty() and FileAccess.file_exists(_path_for(key))


static func is_loaded(fighter_id: Variant) -> bool:
	return _cache.has(_normalize_id(fighter_id))


## Drop cached envelopes (hot reload / roster export during a dev session).
static func clear_cache() -> void:
	_cache.clear()
	_raw_cache.clear()


## Null when the move id is unknown for this fighter. `move_id` accepts String
## or StringName (sim state stores move ids as String).
static func get_move(fighter: Dictionary, move_id: Variant) -> MoveDef:
	var key := StringName(String(move_id).strip_edges())
	var moves: Dictionary = fighter.get("moves", {})
	var found: Variant = moves.get(key, null)
	if found is MoveDef:
		return found
	return null


## Sorted move ids of a loaded envelope (stable for UI/AI inspection).
static func move_ids(fighter: Dictionary) -> Array[StringName]:
	var ids: Array[StringName] = []
	var moves: Dictionary = fighter.get("moves", {})
	for key in moves.keys():
		ids.append(StringName(key))
	ids.sort()
	return ids


## Canonical 8 normal ids: light chain order, then heavy, forward, down,
## air light, air heavy. Missing slots are omitted (validate_fighter reports).
static func normal_ids(fighter: Dictionary) -> Array[StringName]:
	var ids: Array[StringName] = []
	var normal_set: Dictionary = fighter.get("normal_set", {})
	var chain: Variant = normal_set.get("light_chain", null)
	if chain is Array:
		var chain_entries: Array = chain
		for entry in chain_entries:
			var id := _to_string_name(entry)
			if id != &"":
				ids.append(id)
	for key in NORMAL_SET_KEYS:
		var id := _to_string_name(normal_set.get(key, null))
		if id != &"":
			ids.append(id)
	return ids


## Roster-level checks: structural validity of every move, set completeness and
## intra-fighter chain resolution. Empty array == shippable fighter data.
static func validate_fighter(fighter: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	var moves: Dictionary = fighter.get("moves", {})
	if moves.is_empty():
		errors.append("fighter has no moves")
		return errors

	for move_id in moves.keys():
		var move: MoveDef = moves[move_id]
		if move != null:
			errors.append_array(move.validate())

	var normals := normal_ids(fighter)
	if normals.size() != REQUIRED_NORMALS:
		errors.append("normal set has %d ids, expected %d" % [normals.size(), REQUIRED_NORMALS])
	for move_id in normals:
		if not moves.has(move_id):
			errors.append("normal %s missing from moves" % move_id)
			continue
		var normal_move: MoveDef = moves[move_id]
		if normal_move.get_kind() != MoveDef.MoveKind.NORMAL:
			errors.append("normal %s has kind %s" % [move_id, normal_move.get_kind_name()])

	var specials: Array[StringName] = _to_string_names(fighter.get("specials", null))
	if specials.size() != REQUIRED_SPECIALS:
		errors.append("specials list has %d ids, expected %d" % [specials.size(), REQUIRED_SPECIALS])
	for move_id in specials:
		if not moves.has(move_id):
			errors.append("special %s missing from moves" % move_id)
			continue
		var special_move: MoveDef = moves[move_id]
		if special_move.get_kind() != MoveDef.MoveKind.SPECIAL:
			errors.append("special %s has kind %s" % [move_id, special_move.get_kind_name()])

	var ultimate := _to_string_name(fighter.get("ultimate", null))
	if ultimate == &"":
		errors.append("no ultimate id")
	elif not moves.has(ultimate):
		errors.append("ultimate %s missing from moves" % ultimate)
	else:
		var ultimate_move: MoveDef = moves[ultimate]
		if ultimate_move.get_kind() != MoveDef.MoveKind.ULTIMATE:
			errors.append("ultimate %s has kind %s" % [ultimate, ultimate_move.get_kind_name()])

	for move_id in moves.keys():
		var move: MoveDef = moves[move_id]
		if move == null:
			continue
		for target in move.get_chain_targets():
			if not moves.has(target):
				errors.append("%s chains to unknown move %s" % [move_id, target])
	return errors


## Fighter ids found on disk (empty until the roster export lands).
static func list_fighter_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	if not DirAccess.dir_exists_absolute(DATA_DIR):
		return ids
	var dir := DirAccess.open(DATA_DIR)
	if dir == null:
		return ids
	for file in dir.get_files():
		if file.ends_with(".json"):
			ids.append(StringName(file.get_basename().to_lower()))
	ids.sort()
	return ids


## Convenience for roster menus; skips fighters whose JSON failed to load.
static func load_all() -> Dictionary:
	var definitions := {}
	for fighter_id in list_fighter_ids():
		var definition := load_fighter(fighter_id)
		if not definition.is_empty():
			definitions[fighter_id] = definition
	return definitions


# --- parsing helpers -------------------------------------------------------

static func _normalize_id(fighter_id: Variant) -> String:
	if fighter_id == null:
		return ""
	return String(fighter_id).strip_edges().to_lower()


static func _path_for(key: String) -> String:
	return "%s/%s.json" % [DATA_DIR, key]


static func _parse_normal_set(raw: Variant) -> Dictionary:
	var chain_ids: Array[StringName] = []
	var out := {
		"light_chain": chain_ids,
		"heavy": &"",
		"forward_heavy": &"",
		"down_heavy": &"",
		"air_light": &"",
		"air_heavy": &"",
	}
	if not raw is Dictionary:
		return out
	var data: Dictionary = raw
	var chain: Variant = data.get("lightChain", null)
	if chain is Array:
		var chain_values: Array = chain
		for entry in chain_values:
			var id := _to_string_name(entry)
			if id != &"":
				chain_ids.append(id)
	out["light_chain"] = chain_ids
	out["heavy"] = _to_string_name(data.get("heavy", null))
	out["forward_heavy"] = _to_string_name(data.get("forwardHeavy", null))
	out["down_heavy"] = _to_string_name(data.get("downHeavy", null))
	out["air_light"] = _to_string_name(data.get("airLight", null))
	out["air_heavy"] = _to_string_name(data.get("airHeavy", null))
	return out


## Local string-coercion helper. Named `_coerce_string` rather than
## `_to_string` because every Object already declares `_to_string() -> String`;
## reusing that name with a different signature is a parse error.
static func _coerce_string(value: Variant, fallback: String) -> String:
	if value is String or value is StringName:
		return String(value)
	return fallback


static func _to_string_name(value: Variant) -> StringName:
	if value is String or value is StringName:
		return StringName(String(value).strip_edges())
	return &""


static func _to_string_names(value: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if value is Array:
		var items: Array = value
		for entry in items:
			var id := _to_string_name(entry)
			if id != &"":
				out.append(id)
	return out


static func _to_int(value: Variant, fallback: int) -> int:
	if value is int:
		return int(value)
	if value is float:
		return roundi(float(value))
	if value is String or value is StringName:
		return String(value).to_int()
	return fallback


static func _dict_copy(value: Variant) -> Dictionary:
	if value is Dictionary:
		var data: Dictionary = value
		return data.duplicate(true)
	return {}


static func _dict_array(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		var items: Array = value
		for entry in items:
			if entry is Dictionary:
				var data: Dictionary = entry
				out.append(data.duplicate(true))
	return out
