class_name BattleHudCombo
extends Control
## Per-side combo readout. Mirrors the TS display: 2+ hits only, big count,
## accent "HIT COMBO" chip, accumulated damage, pop on every new hit.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

var hits := 0
var damage := 0.0
var mirror := false
var compact := false
var accent := Style.VERMILION
var live := 0.0

var _target_live := 0.0
var _display := 0.0
var _pop := 0.0
var _last_hits := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = true


func arm(next_hits: int, next_damage: float) -> void:
	if next_hits < 2:
		release()
		return
	if next_hits != _last_hits:
		_pop = 1.0
		_last_hits = next_hits
	hits = next_hits
	damage = next_damage
	_target_live = 1.0
	_display = 1.5
	queue_redraw()


func release() -> void:
	_target_live = 0.0
	_display = 0.0
	_last_hits = 0
	queue_redraw()


func is_live() -> bool:
	return live > 0.01


func active_hits() -> int:
	return hits if is_live() else 0


func active_damage() -> float:
	return damage if is_live() else 0.0


func advance(delta: float) -> void:
	live = move_toward(live, _target_live, delta * 8.0)
	if _display > 0.0:
		_display = maxf(0.0, _display - delta)
		if _display <= 0.0 and _target_live > 0.0:
			_target_live = 0.0
	if _pop > 0.0:
		_pop = maxf(0.0, _pop - delta * 4.2)
	if live > 0.001 or _pop > 0.001:
		queue_redraw()


func _draw() -> void:
	if live <= 0.01:
		return
	var w := size.x
	var h := size.y
	var alpha := clampf(live, 0.0, 1.0)
	var slide := (1.0 - alpha) * 14.0
	var align := HORIZONTAL_ALIGNMENT_RIGHT if mirror else HORIZONTAL_ALIGNMENT_LEFT
	var origin_x := slide if mirror else -slide

	var count_size := int(clampf(h * 0.46, 30.0, 66.0))
	count_size += int(round(8.0 * _pop))
	var count_color := Color(Style.CREAM, alpha)
	var count_text := "%02d" % hits
	var count_y := Style.font().get_ascent(count_size)
	Style.draw_text_outlined(self, Vector2(origin_x, count_y), count_text, count_size, count_color, Color(0.043, 0.035, 0.051, 0.55 * alpha), 4, align, w)

	var chip_size := 8 if not compact else 7
	var chip_text := "HIT COMBO"
	var chip_w := Style.text_width(chip_text, chip_size) + 10.0
	var chip_x := origin_x
	if mirror:
		chip_x = w + origin_x - chip_w
	var chip_y := count_y + 3.0
	draw_rect(Rect2(chip_x, chip_y, chip_w, chip_size + 6.0), Color(accent, 0.94 * alpha))
	Style.draw_text(
		self,
		Vector2(chip_x + 5.0, chip_y + 3.0 + Style.font().get_ascent(chip_size)),
		chip_text,
		chip_size,
		Color(Style.CREAM, alpha)
	)

	var dmg_size := 8 if not compact else 7
	var dmg_text := "%d DMG" % int(round(damage))
	var dmg_x := origin_x
	if mirror:
		dmg_x = w + origin_x - Style.text_width(dmg_text, dmg_size)
	var dmg_y := chip_y + chip_size + 10.0
	Style.draw_text(self, Vector2(dmg_x, dmg_y), dmg_text, dmg_size, Color(Style.CREAM, 0.58 * alpha))
