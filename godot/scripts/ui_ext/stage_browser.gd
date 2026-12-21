extends RefCounted
class_name StageBrowser

## Data-wiring helper for the stage select screen (Godot 4.8, typed GDScript).
##
## Owns the stage catalogue contract for W13/StageManager:
##   [{id, name, universe, description, palette:{...}, music, theme_card_color}]
## The five theme ids mirror ArenaThemeId exactly; the core stage id
## "celestial-torii" matches src/arenas/StageManager.ts CORE_STAGE_ID.

const STAGE_IDS: Array[String] = [
	"celestial-torii", "dragonball", "onepiece", "naruto", "jojo", "bleach",
]
const THEME_IDS: Array[String] = ["dragonball", "onepiece", "naruto", "jojo", "bleach"]
const DEFAULT_STAGE_ID: String = "celestial-torii"

## Universe id -> recommended stage id (identity for all shipped universes).
const UNIVERSE_RECOMMENDATION: Dictionary = {
	"celestial": "celestial-torii",
	"dragonball": "dragonball",
	"onepiece": "onepiece",
	"naruto": "naruto",
	"jojo": "jojo",
	"bleach": "bleach",
}


static func load_stages() -> Array[Dictionary]:
	var text := FileAccess.get_file_as_string("res://godot/data/stages.json")
	if text.is_empty():
		push_warning("[StageBrowser] stages.json missing or empty")
		return []
	var parsed: Variant = JSON.parse_string(text)
	var out: Array[Dictionary] = []
	if parsed is Array:
		for entry: Variant in parsed:
			if entry is Dictionary:
				out.append(entry)
	return out


static func by_id(id: String) -> Dictionary:
	for stage: Dictionary in load_stages():
		if stage.get("id", "") == id:
			return stage
	return {}


## Deterministic stage recommendation for a fighter universe.
## Unknown universes fall back to the core stage.
static func recommend_for_fighter(universe: String) -> String:
	return UNIVERSE_RECOMMENDATION.get(universe, DEFAULT_STAGE_ID)


## Card grid layout for the given viewport size. Pure function: same inputs,
## same outputs, no render state.
static func card_layout(count: int, viewport: Vector2) -> Dictionary:
	var columns: int
	var rows: int
	if viewport.x > viewport.y:
		# Landscape: 1280x720 gets 3 columns; wider scales up.
		columns = 3 if viewport.x <= 1600 else 4
		rows = int(ceil(float(count) / float(columns)))
	else:
		# Portrait (390x844): single column stack.
		columns = 1
		rows = count
	var card_size := Vector2(
		viewport.x / float(columns) - 16.0,
		viewport.y / float(maxi(rows, 1)) - 12.0
	)
	return {"columns": columns, "rows": rows, "card_size": card_size}


## Colors for a stage's card art: one hex per palette role.
static func preview_palette(id: String) -> Dictionary:
	for stage: Dictionary in load_stages():
		if stage.get("id", "") == id:
			return stage.get("palette", {})
	return {}


## Catalogue health check. Returns a list of problems (empty = healthy).
static func validate() -> Array[String]:
	var problems: Array[String] = []
	var stages: Array[Dictionary] = load_stages()
	if stages.is_empty():
		problems.append("stages.json missing, empty, or not a JSON array")
		return problems
	var seen := {}
	for stage: Dictionary in stages:
		var id := str(stage.get("id", ""))
		if id.is_empty():
			problems.append("stage entry missing id")
		elif seen.has(id):
			problems.append("duplicate stage id: %s" % id)
		seen[id] = true
		if not THEME_IDS.has(id) and id != DEFAULT_STAGE_ID:
			problems.append("unknown stage id: %s" % id)
		var palette: Dictionary = stage.get("palette", {})
		if palette.is_empty():
			problems.append("stage %s missing palette" % id)
			continue
		for role: String in palette:
			var color := str(palette[role])
			if not color.begins_with("#") or color.length() != 7:
				problems.append("invalid hex in %s palette: %s" % [id, color])
			elif Color.html(color) == Color.BLACK and color.to_lower() != "#000000":
				problems.append("unparseable hex in %s palette: %s" % [id, color])
	return problems
