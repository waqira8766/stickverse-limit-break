class_name UiRosterRepository
extends RefCounted
## Read-only roster model for the menu layer.
##
## Loads `godot/data/roster_manifest.json` and `godot/data/fighters/<id>.json`
## with FileAccess (MoveLoader-style reads) and falls back to a complete
## 25-fighter placeholder roster when the data-export worker has not landed
## yet. Screens can therefore be opened, navigated and screenshotted before any
## JSON exists, and the real data slots in without a UI change.
##
## The repository is deliberately tolerant: every malformed field falls back to
## a sane value instead of failing the screen. It never writes data files.

const MANIFEST_PATH := "res://data/roster_manifest.json"
const FIGHTERS_DIR := "res://data/fighters"

## Roster order + unlock costs mirror src/fighters/roster/universes/*.ts.
const FALLBACK_ROSTER := [
	["goku", "GOKU", "dragonball", 0, true],
	["vegeta", "VEGETA", "dragonball", 500, false],
	["broly", "BROLY", "dragonball", 900, false],
	["gohan", "GOHAN", "dragonball", 650, false],
	["frieza", "FRIEZA", "dragonball", 800, false],
	["luffy", "LUFFY", "onepiece", 0, true],
	["zoro", "ZORO", "onepiece", 550, false],
	["sanji", "SANJI", "onepiece", 600, false],
	["shanks", "SHANKS", "onepiece", 850, false],
	["law", "LAW", "onepiece", 750, false],
	["naruto", "NARUTO", "naruto", 0, true],
	["sasuke", "SASUKE", "naruto", 650, false],
	["madara", "MADARA", "naruto", 1000, false],
	["kakashi", "KAKASHI", "naruto", 600, false],
	["obito", "OBITO", "naruto", 700, false],
	["jotaro", "JOTARO", "jojo", 0, true],
	["dio", "DIO", "jojo", 900, false],
	["giorno", "GIORNO", "jojo", 800, false],
	["josuke", "JOSUKE", "jojo", 600, false],
	["diavolo", "DIAVOLO", "jojo", 850, false],
	["ichigo", "ICHIGO", "bleach", 0, true],
	["aizen", "AIZEN", "bleach", 1000, false],
	["kenpachi", "KENPACHI", "bleach", 700, false],
	["byakuya", "BYAKUYA", "bleach", 750, false],
	["yamamoto", "YAMAMOTO", "bleach", 950, false],
]

const STARTING_IDS := ["goku", "luffy", "naruto", "jotaro", "ichigo"]


class FighterEntry extends RefCounted:
	var id: String = ""
	var display_name: String = ""
	var universe_id: String = "dragonball"
	var archetype: String = "balanced"
	var epithet: String = "Unsummoned"
	var title: String = ""
	var quote: String = ""
	var unlock_cost: int = 0
	var starting: bool = false
	var has_data: bool = false
	var max_health: float = 1000.0
	var walk_speed: float = 3.0
	var run_speed: float = 6.4
	var damage_multiplier: float = 1.0
	var weight: float = 1.0
	var energy_regen: float = 0.05
	var primary: Color = UiKit.EMBER
	var accent: Color = UiKit.GOLD
	var energy_color: Color = UiKit.GOLD
	var normals: Array = []
	var specials: Array = []
	var ultimate: Dictionary = {}
	var forms: Array = []
	var challenge: Dictionary = {}
	var tags: Array = []

	func universe() -> Dictionary:
		return UiKit.universe(universe_id)

	func universe_label() -> String:
		return str(universe().get("label", universe_id.to_upper()))

	func unlock_text() -> String:
		return "STARTING" if starting or unlock_cost <= 0 else "LOCKED · %d CR" % unlock_cost

	## Normalized 0..1 bars. Ceilings mirror src/ui/data.ts statCeiling().
	func stat_bars() -> Array:
		return [
			{
				"label": "VITALITY",
				"value": clampf(max_health / 1200.0, 0.0, 1.0),
				"display": "%d" % int(max_health),
			},
			{
				"label": "POWER",
				"value": clampf(damage_multiplier / 1.3, 0.0, 1.0),
				"display": "%d%%" % int(round(damage_multiplier * 100.0)),
			},
			{
				"label": "VELOCITY",
				"value": clampf(run_speed / 7.6, 0.0, 1.0),
				"display": "%.1f" % run_speed,
			},
		]

	func all_moves() -> Array:
		var out: Array = []
		out.append_array(normals)
		out.append_array(specials)
		if not ultimate.is_empty():
			out.append(ultimate)
		return out


var _entries: Array = []
var _by_id: Dictionary = {}
var _manifest_meta: Dictionary = {}
var _loaded := false


func load_roster() -> void:
	_entries.clear()
	_by_id.clear()
	_manifest_meta.clear()
	var ids := _read_manifest_ids()
	if ids.is_empty():
		for row in FALLBACK_ROSTER:
			ids.append(str(row[0]))
	elif ids.size() < FALLBACK_ROSTER.size():
		# A partial manifest (data export still running) keeps its order but the
		# missing fighters stay reachable as placeholders.
		for row in FALLBACK_ROSTER:
			var fallback_id := str(row[0])
			if not ids.has(fallback_id):
				ids.append(fallback_id)
	for raw_id in ids:
		var entry := _load_entry(str(raw_id))
		_entries.append(entry)
		_by_id[entry.id] = entry
	_loaded = true


func reload() -> void:
	load_roster()


func count() -> int:
	return _entries.size()


func all() -> Array:
	return _entries


func ids() -> Array:
	var out: Array = []
	for entry in _entries:
		out.append(entry.id)
	return out


func by_id(fighter_id: String) -> FighterEntry:
	return _by_id.get(fighter_id, null)


func first() -> FighterEntry:
	return null if _entries.is_empty() else _entries[0]


func by_universe(universe_id: String) -> Array:
	if universe_id == "" or universe_id == "all":
		return _entries.duplicate()
	var out: Array = []
	for entry in _entries:
		if entry.universe_id == universe_id:
			out.append(entry)
	return out


func starting_ids() -> Array:
	var out: Array = []
	for entry in _entries:
		if entry.starting:
			out.append(entry.id)
	return out


## Build a throwaway placeholder for an id the manifest never mentioned.
func placeholder(fighter_id: String) -> FighterEntry:
	return _load_entry(fighter_id, true)


# --- manifest --------------------------------------------------------------

func _read_manifest_ids() -> Array:
	# Explicit Variant: _read_json returns Variant, and inference from a
	# Variant is a warning-as-error in this project's GDScript settings.
	var parsed: Variant = _read_json(MANIFEST_PATH)
	if parsed == null:
		return []
	if parsed is Array:
		var parsed_array: Array = parsed
		return _ids_from_array(parsed_array)
	if parsed is Dictionary:
		var manifest: Dictionary = parsed
		for key in ["fighters", "ids", "order", "roster"]:
			if manifest.has(key):
				var candidate: Variant = manifest[key]
				if candidate is Array:
					var candidate_array: Array = candidate
					return _ids_from_array(candidate_array)
		for key in manifest.keys():
			var value: Variant = manifest[key]
			if value is Dictionary:
				var row: Dictionary = value
				if not row.has("id"):
					row = row.duplicate()
					row["id"] = str(key)
				_manifest_meta[str(row.get("id", key))] = row
		return manifest.keys()
	return []


func _ids_from_array(source: Array) -> Array:
	var out: Array = []
	for item in source:
		if item is Dictionary:
			var row: Dictionary = item
			var row_id := str(row.get("id", ""))
			if row_id != "":
				_manifest_meta[row_id] = row
				out.append(row_id)
		elif item is String or item is StringName:
			var item_id := str(item)
			if item_id != "":
				out.append(item_id)
	return out

# --- entry loading ---------------------------------------------------------

func _load_entry(fighter_id: String, force_placeholder: bool = false) -> FighterEntry:
	var entry := FighterEntry.new()
	entry.id = fighter_id
	var fallback := _fallback_row(fighter_id)
	var meta: Dictionary = _manifest_meta.get(fighter_id, {})
	var data: Dictionary = {}
	if not force_placeholder:
		var parsed: Variant = _read_json("%s/%s.json" % [FIGHTERS_DIR, fighter_id])
		if parsed is Dictionary:
			data = parsed
	entry.has_data = not data.is_empty()

	entry.display_name = str(data.get("name", meta.get("name", fallback.get("name", fighter_id.to_upper())))).to_upper()
	entry.universe_id = str(data.get("universe", meta.get("universe", fallback.get("universe", "dragonball"))))
	entry.archetype = str(data.get("archetype", meta.get("archetype", "balanced")))
	entry.epithet = str(data.get("epithet", meta.get("epithet", "Unrecorded challenger")))
	entry.title = str(data.get("title", meta.get("title", entry.epithet.to_upper())))
	entry.quote = str(data.get("quote", meta.get("quote", "“A limit is just a door. Break it.”")))
	entry.unlock_cost = int(_pick_number([meta, data], ["unlockCost", "unlock_cost", "cost"], float(fallback.get("cost", 0))))
	entry.starting = bool(meta.get("starting", fallback.get("starting", entry.unlock_cost <= 0))) or entry.unlock_cost <= 0

	var stats: Dictionary = _as_dict(data.get("stats", {}))
	entry.max_health = _pick_number([stats], ["maxHealth", "max_health"], 1000.0)
	entry.walk_speed = _pick_number([stats], ["walkSpeed", "walk_speed"], 3.0)
	entry.run_speed = _pick_number([stats], ["runSpeed", "run_speed"], 6.4)
	entry.damage_multiplier = _pick_number([stats], ["damageMultiplier", "damage_multiplier"], 1.0)
	entry.weight = _pick_number([stats], ["weight"], 1.0)
	entry.energy_regen = _pick_number([stats], ["energyRegen", "energy_regen"], 0.05)

	var palette: Dictionary = _as_dict(_as_dict(data.get("style", {})).get("palette", {}))
	var theme: Dictionary = _as_dict(data.get("theme", {}))
	entry.primary = UiKit.hex(str(palette.get("primary", theme.get("primary", "#e8541e"))), UiKit.EMBER)
	entry.accent = UiKit.hex(str(palette.get("accent", theme.get("glow", "#ffcf5c"))), UiKit.GOLD)
	entry.energy_color = UiKit.hex(str(palette.get("energy", "#ffcf5c")), UiKit.GOLD)

	_build_moves(entry, data)
	entry.forms = _as_array(data.get("forms", []))
	entry.challenge = _as_dict(data.get("challenge", {}))
	entry.tags = _as_array(data.get("tags", []))
	return entry


func _build_moves(entry: FighterEntry, data: Dictionary) -> void:
	var raw_moves: Array = _as_array(data.get("moves", []))
	var move_by_id: Dictionary = {}
	for item in raw_moves:
		if item is Dictionary:
			var move: Dictionary = item
			var move_id := str(move.get("id", ""))
			if move_id != "":
				move_by_id[move_id] = move

	var normal_set: Dictionary = _as_dict(data.get("normalSet", {}))
	var light_chain: Array = _as_array(normal_set.get("lightChain", []))
	var normal_ids: Array = []
	for index in range(3):
		normal_ids.append(str(light_chain[index]) if index < light_chain.size() else "")
	for key in ["heavy", "forwardHeavy", "downHeavy", "airLight", "airHeavy"]:
		normal_ids.append(str(normal_set.get(key, "")))

	entry.normals = []
	for slot_index in range(8):
		var lookup_id := str(normal_ids[slot_index]) if slot_index < normal_ids.size() else ""
		var fallback_label: String = UiKit.NORMAL_SLOT_LABELS[slot_index]
		entry.normals.append(_move_entry(move_by_id, lookup_id, fallback_label, "normal", slot_index))

	var special_ids: Array = _as_array(data.get("specials", []))
	entry.specials = []
	for slot_index in range(4):
		var lookup_id := str(special_ids[slot_index]) if slot_index < special_ids.size() else ""
		var fallback_label: String = UiKit.SPECIAL_SLOT_LABELS[slot_index]
		entry.specials.append(_move_entry(move_by_id, lookup_id, fallback_label, "special", slot_index))

	var ultimate_id := str(data.get("ultimate", ""))
	entry.ultimate = _move_entry(move_by_id, ultimate_id, "LIMIT BREAK", "ultimate", 0)
	if str(entry.ultimate.get("name", "")) == "LIMIT BREAK":
		entry.ultimate["name"] = str(data.get("ultimateName", "LIMIT BREAK")).to_upper()


func _move_entry(move_by_id: Dictionary, move_id: String, fallback_name: String, kind: String, slot: int) -> Dictionary:
	var raw: Dictionary = {}
	if move_id != "" and move_by_id.has(move_id):
		raw = move_by_id[move_id]
	var move_name := str(raw.get("name", fallback_name)).to_upper()
	# Beam/zone specials carry their payload on `ability.damage`; the dossier
	# should show what the move actually threatens, so take the largest of the
	# direct hit, the ability payload and the summed hit list.
	var damage := _pick_number([raw], ["damage"], 0.0)
	var ability := _as_dict(raw.get("ability", {}))
	if not ability.is_empty():
		damage = maxf(damage, _pick_number([ability], ["damage"], 0.0))
	var hit_total := 0.0
	for hit in _as_array(raw.get("hits", [])):
		if hit is Dictionary:
			hit_total += _pick_number([hit], ["damage"], 0.0)
	damage = maxf(damage, hit_total)
	return {
		"id": move_id,
		"name": move_name,
		"slot": fallback_name,
		"slot_index": slot,
		"kind": str(raw.get("kind", kind)),
		"startup": int(_pick_number([raw], ["startup"], 0.0)),
		"active": int(_pick_number([raw], ["active"], 0.0)),
		"recovery": int(_pick_number([raw], ["recovery"], 0.0)),
		"damage": int(damage),
		"cost": int(_pick_number([raw], ["energyCost", "cost"], 0.0)),
		"cooldown": int(_pick_number([raw], ["cooldownTicks", "cooldown"], 0.0)),
		"hit_level": str(raw.get("hitLevel", "mid")).to_upper(),
		"has_data": not raw.is_empty(),
	}


func _fallback_row(fighter_id: String) -> Dictionary:
	for row in FALLBACK_ROSTER:
		if str(row[0]) == fighter_id:
			return {
				"name": str(row[1]),
				"universe": str(row[2]),
				"cost": int(row[3]),
				"starting": bool(row[4]),
			}
	return {
		"name": fighter_id.to_upper(),
		"universe": "dragonball",
		"cost": 0,
		"starting": false,
	}

# --- tolerant JSON helpers -------------------------------------------------

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	return JSON.parse_string(text)


static func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		var dict: Dictionary = value
		return dict
	return {}


static func _as_array(value: Variant) -> Array:
	if value is Array:
		var array: Array = value
		return array
	return []


static func _pick_number(sources: Array, keys: Array, fallback: float) -> float:
	for source in sources:
		if source is not Dictionary:
			continue
		var dict: Dictionary = source
		for key in keys:
			if not dict.has(key):
				continue
			var value: Variant = dict[key]
			if value is float or value is int:
				return float(value)
	return fallback
