class_name RosterBrowser
extends RefCounted
## Data layer for the character select screen (consumed by scripts/ui/character_select.gd).
##
## Reads `data/roster_manifest.json` + `data/fighters/<id>.json`, enriches each
## manifest row into a select-entry Dictionary, and answers filter/search/
## unlock/dossier/portrait/grid questions for the UI. Progression state is
## injected as a duck-typed Dictionary (W12's PlayerProfile seam) so this
## module never depends on that class existing. Read-only: never writes data.

const MANIFEST_PATH := "res://data/roster_manifest.json"
const FIGHTERS_DIR := "res://data/fighters"
const PORTRAIT_DIR := "res://assets/portraits"

## Fixed universe ids + presentation names (order mirrors the manifest).
const UNIVERSE_NAMES := {
	"dragonball": "Dragon Ball",
	"onepiece": "One Piece",
	"naruto": "Naruto",
	"jojo": "JoJo's Bizarre Adventure",
	"bleach": "Bleach",
}

## Stat-bar normalization ceilings (0..1 = value / ceiling, clamped).
const STAT_HEALTH_MAX := 1400.0
const STAT_DAMAGE_MAX := 1.3
const STAT_SPEED_MAX := 9.0
const STAT_WEIGHT_MAX := 1.3

var _entries: Array[Dictionary] = []
var _raw_by_id: Dictionary = {}
var _loaded := false
var _warned_missing: Dictionary = {}


## Loads the manifest + every fighter file, returning enriched select entries.
## Missing fighter files are skipped with a single warning each; results cached.
func load_roster() -> Array[Dictionary]:
	if _loaded:
		return _entries
	_entries.clear()
	_raw_by_id.clear()
	var manifest: Variant = _read_json(MANIFEST_PATH)
	if manifest is Dictionary and manifest.get("fighters") is Array:
		for row: Variant in manifest["fighters"]:
			if row is not Dictionary:
				continue
			var row_dict: Dictionary = row
			var id := String(row_dict.get("id", ""))
			if id.is_empty():
				continue
			var raw: Variant = _read_json("%s/%s.json" % [FIGHTERS_DIR, id])
			if raw is not Dictionary:
				_warn_missing(id)
				continue
			var fighter: Dictionary = raw
			_raw_by_id[id] = fighter
			var portrait_path := "%s/%s_front.png" % [PORTRAIT_DIR, id]
			_entries.append({
				"id": id,
				"universe": String(row_dict.get("universe", fighter.get("universe", ""))),
				"name": String(row_dict.get("name", fighter.get("name", id))),
				"display_name": String(row_dict.get("name", fighter.get("name", id))).to_upper(),
				"archetype": String(row_dict.get("archetype", fighter.get("archetype", "balanced"))),
				"unlock_cost": int(row_dict.get("unlockCost", fighter.get("unlockCost", 0))),
				"form_count": int(row_dict.get("formCount", (fighter.get("forms", []) as Array).size())),
				"move_count": int(row_dict.get("moveCount", (fighter.get("moves", []) as Array).size())),
				"portrait_path": portrait_path,
				"portrait_available": ResourceLoader.exists(portrait_path),
				# No profile applied yet: starters (cost 0) are available.
				"available": int(row_dict.get("unlockCost", 0)) == 0,
			})
	_loaded = true
	return _entries


## Filter options for the universe tabs: "All" + the 5 universes in roster order.
func universes() -> Array:
	var options: Array = [{"id": "all", "name": "All"}]
	for id: String in UNIVERSE_NAMES:
		options.append({"id": id, "name": UNIVERSE_NAMES[id]})
	return options


## Entries whose universe matches, or all entries for "all"/"".
func filter(universe: String) -> Array:
	var roster := load_roster()
	if universe == "all" or universe.is_empty():
		return roster.duplicate()
	var result: Array = []
	for entry: Dictionary in roster:
		if String(entry.get("universe", "")) == universe:
			result.append(entry)
	return result


## Case-insensitive substring match on display name and id.
func search(query: String) -> Array:
	var roster := load_roster()
	var needle := query.strip_edges().to_lower()
	if needle.is_empty():
		return roster.duplicate()
	var result: Array = []
	for entry: Dictionary in roster:
		var name := String(entry.get("name", "")).to_lower()
		var id := String(entry.get("id", "")).to_lower()
		if name.contains(needle) or id.contains(needle):
			result.append(entry)
	return result


## Marks each entry available/unavailable from a duck-typed PlayerProfile
## Dictionary. Accepts unlockedFighters/unlocked_fighters as either an
## Array of ids or a Dictionary keyed by id. Unrecognized profiles are ignored.
func apply_profile(profile: Dictionary) -> void:
	var roster := load_roster()
	var unlocked := _unlocked_ids(profile)
	for entry: Dictionary in roster:
		entry["available"] = unlocked.has(String(entry.get("id", "")))


## Unlock gate for the select screen.
## Returns {ok: bool, reason: String, cost: int, currency: int}.
## reason: "unlocked" | "insufficient_currency" | ("" when ok).
func can_unlock(entry: Dictionary, profile: Dictionary) -> Dictionary:
	var id := String(entry.get("id", ""))
	if _unlocked_ids(profile).has(id):
		return {"ok": true, "reason": "unlocked", "cost": 0, "currency": _currency(profile)}
	var cost := int(entry.get("unlock_cost", 0))
	var currency := _currency(profile)
	if currency < cost:
		return {"ok": false, "reason": "insufficient_currency", "cost": cost, "currency": currency}
	return {"ok": true, "reason": "", "cost": cost, "currency": currency}


## Dossier payload for the info panel (see docs/ROSTER_BROWSER.md for shape).
## Requires the fighter JSON; returns a minimal dossier when raw data is absent.
func dossier(entry: Dictionary) -> Dictionary:
	var id := String(entry.get("id", ""))
	var raw: Variant = _raw_by_id.get(id, {})
	if raw is not Dictionary:
		_warn_missing(id)
		raw = {}
	var fighter: Dictionary = raw
	var stats: Dictionary = fighter.get("stats", {}) if fighter.get("stats") is Dictionary else {}
	var normals: Array = []
	var specials: Array = []
	var ultimate: Dictionary = {}
	var moves: Variant = fighter.get("moves", [])
	if moves is Array:
		for move: Variant in moves:
			if move is not Dictionary:
				continue
			var m: Dictionary = move
			match String(m.get("kind", "")):
				"normal":
					normals.append({
						"id": String(m.get("id", "")),
						"name": String(m.get("name", "")),
						"startup": int(m.get("startup", 0)),
						"damage": int(m.get("damage", 0)),
					})
				"special":
					specials.append({
						"id": String(m.get("id", "")),
						"name": String(m.get("name", "")),
						"kind": String(m.get("kind", "special")),
						"cost": int(m.get("energyCost", 0)),
						"cooldown": int(m.get("cooldownTicks", 0)),
					})
				"ultimate":
					ultimate = {
						"id": String(m.get("id", "")),
						"name": String(m.get("name", "")),
						"damage": int(m.get("damage", 0)),
						"duration": int(m.get("duration", 0)),
					}
	var forms: Array = []
	var raw_forms: Variant = fighter.get("forms", [])
	if raw_forms is Array:
		for form: Variant in raw_forms:
			if form is not Dictionary:
				continue
			var f: Dictionary = form
			forms.append({
				"name": String(f.get("name", "")),
				"short_name": String(f.get("shortName", "")),
				"unlock_mastery": int(f.get("unlockMastery", 0)),
				"aura": String(f.get("aura", "#ffffff")),
				"upgraded_special": String(f.get("upgradedSpecial", "")),
			})
	return {
		"id": id,
		"name": String(entry.get("name", "")),
		"display_name": String(entry.get("display_name", "")),
		"universe": String(entry.get("universe", "")),
		"archetype": String(entry.get("archetype", "balanced")),
		"stat_bars": {
			"health": clampf(float(stats.get("maxHealth", 0.0)) / STAT_HEALTH_MAX, 0.0, 1.0),
			"damage": clampf(float(stats.get("damageMultiplier", 0.0)) / STAT_DAMAGE_MAX, 0.0, 1.0),
			"speed": clampf(float(stats.get("runSpeed", 0.0)) / STAT_SPEED_MAX, 0.0, 1.0),
			"weight": clampf(float(stats.get("weight", 0.0)) / STAT_WEIGHT_MAX, 0.0, 1.0),
		},
		"normals": normals,
		"specials": specials,
		"ultimate": ultimate,
		"forms": forms,
	}


## Portrait texture, or null when the PNG has not landed (W21). Callers fall
## back to fallback_color() card art — never crash on a missing portrait.
func portrait(entry: Dictionary) -> Texture2D:
	var path := String(entry.get("portrait_path", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var tex: Variant = ResourceLoader.load(path, "Texture2D")
	return tex if tex is Texture2D else null


## Deterministic card-art color derived from the fighter id (Rng.hash_text),
## so placeholder cards are stable across runs without Math.random-style calls.
static func fallback_color(id: String) -> Color:
	var h := Rng.hash_text(id)
	var hue := float(h % 360) / 360.0
	var sat := 0.55 + float((h / 360) % 30) / 100.0
	var val := 0.80 + float((h / 10800) % 15) / 100.0
	return Color.from_hsv(hue, sat, val)


## Grid metrics for the select grid on desktop (1280x720) and tall mobile
## (390x844). Returns {columns, rows, card_size: Vector2i, spacing, page_size}.
func grid_layout(count: int, viewport: Vector2i) -> Dictionary:
	var landscape := viewport.x >= viewport.y
	var columns := 6 if landscape else 3
	var card := Vector2i(150, 190) if landscape else Vector2i(110, 140)
	var spacing := 12 if landscape else 8
	var rows := int(ceili(float(maxi(count, 1)) / float(columns)))
	return {
		"columns": columns,
		"rows": rows,
		"card_size": card,
		"spacing": spacing,
		"page_size": columns * (3 if landscape else 4),
	}


# -- internals ---------------------------------------------------------------

## Unlocked fighter ids from a duck-typed profile. Value may be an Array of
## ids or a Dictionary keyed by id (both W12 shapes tolerated).
func _unlocked_ids(profile: Dictionary) -> Dictionary:
	var set_ids: Dictionary = {}
	var raw: Variant = profile.get("unlockedFighters", profile.get("unlocked_fighters", null))
	if raw is Array:
		for id: Variant in raw:
			set_ids[String(id)] = true
	elif raw is Dictionary:
		for id: Variant in (raw as Dictionary):
			set_ids[String(id)] = true
	return set_ids


## Currency from a duck-typed profile, tolerating W12 key spellings.
func _currency(profile: Dictionary) -> int:
	for key: String in ["currency", "zeni", "coins", "gold"]:
		if profile.has(key):
			return int(profile[key])
	return 0


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed


## Warn once per missing fighter file, never spam the log in a loop.
func _warn_missing(id: String) -> void:
	if _warned_missing.has(id):
		return
	_warned_missing[id] = true
	push_warning("RosterBrowser: missing fighter data for '%s' (skipped)" % id)
