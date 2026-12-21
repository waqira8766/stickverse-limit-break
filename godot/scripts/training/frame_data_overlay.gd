class_name FrameDataOverlay
extends Control
## Frame-data readout (W28, presentation only). Two responsibilities:
##   1. Given a move Dictionary (startup/active/recovery/damage/hitstun/
##      hitstop/guardDamage/reach/hitLevel) draw a frame-timeline bar:
##      yellow = startup, red = active, blue = recovery, with tick marks.
##   2. Given two FighterSim state Dictionaries (attacker + dummy) draw a live
##      "state / move / frame" numeric block.
## Reads plain Dictionaries only, so it works before/without FighterSim and
## never mutates sim state.

const BAR_HEIGHT := 18.0
const BAR_WIDTH := 320.0
const PAD := 12.0
const COLOR_STARTUP := Color(1.0, 0.85, 0.2)
const COLOR_ACTIVE := Color(0.95, 0.2, 0.2)
const COLOR_RECOVERY := Color(0.3, 0.55, 1.0)
const COLOR_TICK := Color(0, 0, 0, 0.55)
const COLOR_TEXT := Color(0.92, 0.92, 0.95)
const PANEL_BG := Color(0.03, 0.03, 0.06, 0.72)

var _move: Dictionary = {}
var _attacker_state: Dictionary = {}
var _dummy_state: Dictionary = {}


func _init() -> void:
	custom_minimum_size = Vector2(BAR_WIDTH + PAD * 2.0, 150.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Accepts a move Dictionary using the fighter-JSON field names
## (see godot/CONTRACTS.md schema): startup, active, recovery, damage,
## hitstun, hitstop, guardDamage, reach, hitLevel. Missing keys degrade to 0.
func set_move(move: Dictionary) -> void:
	_move = move
	queue_redraw()


## Live readout from FighterSim state Dictionaries (keys per CONTRACTS.md:
## state, move_id, move_tick, state_age, ...). Either may be empty.
func set_live_state(attacker_state: Dictionary, dummy_state: Dictionary) -> void:
	_attacker_state = attacker_state
	_dummy_state = dummy_state
	queue_redraw()


func _draw() -> void:
	var origin := Vector2(PAD, PAD)
	draw_rect(Rect2(Vector2.ZERO, size), PANEL_BG)
	var y := origin.y
	# --- Timeline bar -------------------------------------------------
	var startup := _positive(_move, "startup")
	var active := _positive(_move, "active")
	var recovery := _positive(_move, "recovery")
	var total := startup + active + recovery
	var scale_x := (size.x - PAD * 2.0) / float(maxi(total, 1))
	var bar := Rect2(origin, Vector2(size.x - PAD * 2.0, BAR_HEIGHT))
	draw_rect(bar, Color(0.1, 0.1, 0.14, 0.9))
	if total > 0:
		draw_rect(Rect2(origin, Vector2(startup * scale_x, BAR_HEIGHT)), COLOR_STARTUP)
		draw_rect(Rect2(origin + Vector2(startup * scale_x, 0.0), Vector2(active * scale_x, BAR_HEIGHT)), COLOR_ACTIVE)
		draw_rect(Rect2(origin + Vector2((startup + active) * scale_x, 0.0), Vector2(recovery * scale_x, BAR_HEIGHT)), COLOR_RECOVERY)
	# Tick marks every frame, taller every 5.
	for t in range(total + 1):
		var tx := origin.x + t * scale_x
		var tall := t % 5 == 0
		draw_line(Vector2(tx, origin.y + BAR_HEIGHT - (BAR_HEIGHT if tall else BAR_HEIGHT * 0.4)), Vector2(tx, origin.y + BAR_HEIGHT), COLOR_TICK, 1.0)
	y += BAR_HEIGHT + 6.0
	draw_string(_font(), Vector2(origin.x, y + 12.0), _timeline_text(startup, active, recovery), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, COLOR_TEXT)
	y += 26.0
	# --- Numeric block --------------------------------------------------
	var numbers := _numbers_text()
	draw_string(_font(), Vector2(origin.x, y + 12.0), numbers, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, COLOR_TEXT)
	y += 26.0
	# --- Live state readout ---------------------------------------------
	draw_string(_font(), Vector2(origin.x, y + 12.0), _live_text("P1", _attacker_state), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, COLOR_TEXT)
	y += 18.0
	draw_string(_font(), Vector2(origin.x, y + 12.0), _live_text("DUMMY", _dummy_state), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, COLOR_TEXT)


func _timeline_text(startup: int, active: int, recovery: int) -> String:
	if _move.is_empty():
		return "move: —"
	return "startup %d | active %d | recovery %d  (total %d)" % [startup, active, recovery, startup + active + recovery]


func _numbers_text() -> String:
	if _move.is_empty():
		return "dmg — hitstun — hitstop — guard —"
	return "dmg %s  hitstun %s  hitstop %s  guardDmg %s  reach %.2f  level %s" % [
		str(int(_move.get("damage", 0))),
		str(int(_move.get("hitstun", 0))),
		str(int(_move.get("hitstop", 0))),
		str(int(_move.get("guardDamage", 0))),
		float(_move.get("reach", 0.0)),
		str(_move.get("hitLevel", "—")),
	]


func _live_text(tag: String, state: Dictionary) -> String:
	if state.is_empty():
		return "%s: — / — / —" % tag
	var state_name := str(state.get("state", "—"))
	var move_id := str(state.get("move_id", "—"))
	var frame := int(state.get("move_tick", state.get("state_age", 0)))
	return "%s: %s / %s / f%d" % [tag, state_name, move_id, frame]


static func _positive(move: Dictionary, key: String) -> int:
	return maxi(int(move.get(key, 0)), 0)


static func _font() -> Font:
	return ThemeDB.fallback_font
