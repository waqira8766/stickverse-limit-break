class_name BattleHudCallout
extends Control
## Short badge above the banner for parry / ultimate callouts. Slides up and
## fades over one second, matching the TS callout timing.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

var text := ""
var sub := ""
var tone := "parry"
var life := 0.0
var total := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0


func show_callout(next_text: String, next_sub: String, next_tone: String = "parry") -> void:
	text = next_text
	sub = next_sub
	tone = next_tone
	total = 1.0
	life = total
	modulate.a = 0.0
	queue_redraw()


func is_showing() -> bool:
	return life > 0.0 and not text.is_empty()


func dismiss() -> void:
	life = 0.0
	modulate.a = 0.0
	queue_redraw()


func advance(delta: float) -> void:
	if life <= 0.0:
		return
	life = maxf(0.0, life - delta)
	var elapsed := total - life
	var appear := clampf(elapsed / 0.1, 0.0, 1.0)
	var disappear := clampf(life / 0.24, 0.0, 1.0)
	modulate.a = appear * disappear
	queue_redraw()


func _draw() -> void:
	if text.is_empty() or life <= 0.0:
		return
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var accent := Style.SUN if tone == "parry" else Style.VERMILION
	var title_size := 19
	var sub_size := 7
	var text_w := Style.text_width(text, title_size)
	var sub_w := Style.text_width(sub, sub_size) if not sub.is_empty() else 0.0
	var badge_w := minf(w - 8.0, 26.0 + text_w + 12.0 + sub_w + 16.0)
	var badge_h := 36.0
	var x := (w - badge_w) * 0.5
	var y := (h - badge_h) * 0.5
	draw_colored_polygon(PackedVector2Array([
		Vector2(x, y),
		Vector2(x + badge_w, y),
		Vector2(x + badge_w - 9.0, y + badge_h),
		Vector2(x, y + badge_h),
	]), Color(0.043, 0.035, 0.051, 0.92))
	draw_rect(Rect2(x, y, badge_w, badge_h), Color(Style.CREAM, 0.4), false, 1.0)

	var diamond := Vector2(x + 15.0, y + badge_h * 0.5)
	draw_colored_polygon(PackedVector2Array([
		diamond + Vector2(0.0, -6.0),
		diamond + Vector2(6.0, 0.0),
		diamond + Vector2(0.0, 6.0),
		diamond + Vector2(-6.0, 0.0),
	]), accent)

	var title_x := x + 27.0
	Style.draw_text(
		self,
		Vector2(title_x, y + 6.0 + Style.font().get_ascent(title_size)),
		text,
		title_size,
		Style.CREAM
	)
	if not sub.is_empty():
		Style.draw_text(
			self,
			Vector2(title_x + text_w + 10.0, y + 9.0 + Style.font().get_ascent(sub_size)),
			sub,
			sub_size,
			Color(Style.CREAM, 0.58)
		)
