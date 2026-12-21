class_name BattleHudDamageLayer
extends Control
## Floating damage number pool. Rise + fade, heavier hits draw larger and
## gold for criticals. Fixed ring buffer: no node churn during combat.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

const POOL_SIZE := 24

var _entries: Array[Dictionary] = []
var _seq := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func spawn(anchor: Vector2, amount: float, heavy: bool, critical: bool) -> void:
	if amount <= 0.0:
		return
	if _entries.size() >= POOL_SIZE:
		_entries.pop_front()
	var drift := Style.damage_drift(_seq)
	_seq += 1
	_entries.append({
		"pos": anchor + Vector2(drift, 0.0),
		"life": 0.62 if heavy else 0.5,
		"total": 0.62 if heavy else 0.5,
		"value": int(round(amount)),
		"heavy": heavy,
		"critical": critical,
	})
	queue_redraw()


func active_count() -> int:
	return _entries.size()


func clear() -> void:
	_entries.clear()
	queue_redraw()


func advance(delta: float) -> void:
	if _entries.is_empty():
		return
	for i in range(_entries.size() - 1, -1, -1):
		var entry := _entries[i]
		entry["life"] = float(entry["life"]) - delta
		if float(entry["life"]) <= 0.0:
			_entries.remove_at(i)
	queue_redraw()


func _draw() -> void:
	var f := Style.font()
	for entry in _entries:
		var life := float(entry.get("life", 0.0))
		var total := maxf(0.001, float(entry.get("total", 0.5)))
		var progress := clampf(1.0 - life / total, 0.0, 1.0)
		var alpha := clampf(life / 0.22, 0.0, 1.0)
		var pos: Vector2 = entry.get("pos", Vector2.ZERO)
		var rise := ease(progress, 0.35) * 46.0
		var y := pos.y - rise
		var value := int(entry.get("value", 0))
		var heavy := bool(entry.get("heavy", false))
		var critical := bool(entry.get("critical", false))
		var font_size := 30 if heavy else 22
		var color := Style.CREAM
		if critical:
			color = Style.SUN
		color.a = alpha
		var text := str(value)
		var box_w := 140.0
		var text_w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var left := pos.x - box_w * 0.5
		var baseline := y + f.get_ascent(font_size)
		Style.draw_text_outlined(
			self,
			Vector2(left, baseline),
			text,
			font_size,
			color,
			Color(0.043, 0.035, 0.051, 0.55 * alpha),
			3,
			HORIZONTAL_ALIGNMENT_CENTER,
			box_w
		)
		var dmg_size := 7
		Style.draw_text(
			self,
			Vector2(pos.x + text_w * 0.5 + 3.0, baseline - 5.0),
			"DMG",
			dmg_size,
			Color(Style.CREAM, 0.5 * alpha)
		)
