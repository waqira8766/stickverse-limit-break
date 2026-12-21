class_name BattleHudAnnounce
extends Control
## Center broadcast banner ("ROUND 1", "FIGHT!", "K.O."). Character-wide band,
## big outlined display type, tone-colored, auto-fades from the payload ticks.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

const MAX_SECONDS := 3.2
const MIN_SECONDS := 0.95

var text := ""
var sub := ""
var tone := "neutral"
var life := 0.0
var total := 0.0

var _fade_in := 0.12


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0


func say(next_text: String, next_sub: String, next_tone: String, ticks: int) -> void:
	text = next_text
	sub = next_sub
	tone = next_tone if next_tone != "" else "neutral"
	var seconds := float(maxi(1, ticks)) / float(SimConst.FIXED_HZ)
	total = clampf(seconds, MIN_SECONDS, MAX_SECONDS)
	life = total
	modulate.a = 0.0
	queue_redraw()


func is_showing() -> bool:
	return life > 0.0 and not text.is_empty()


func advance(delta: float) -> void:
	if life <= 0.0:
		return
	life = maxf(0.0, life - delta)
	var elapsed := total - life
	var appear := clampf(elapsed / _fade_in, 0.0, 1.0)
	var disappear := clampf(life / 0.28, 0.0, 1.0)
	modulate.a = appear * disappear
	queue_redraw()


func _draw() -> void:
	if text.is_empty() or life <= 0.0:
		return
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var color := Style.tone_color(tone)
	var band_h := minf(h * 0.52, 108.0)
	draw_colored_polygon(PackedVector2Array([
		Vector2(w * 0.04, (h - band_h) * 0.5),
		Vector2(w * 0.96, (h - band_h) * 0.5 + 14.0),
		Vector2(w * 0.96, (h + band_h) * 0.5 + 14.0),
		Vector2(w * 0.04, (h + band_h) * 0.5),
	]), Color(color, 0.13))

	var font_size := int(clampf(minf(h * 0.62, w * 0.17), 28.0, 132.0))
	var f := Style.font()
	var baseline_y := h * 0.52 + (f.get_ascent(font_size) - f.get_descent(font_size)) * 0.5 - 8.0
	Style.draw_text_outlined(
		self,
		Vector2(0.0, baseline_y),
		text.to_upper(),
		font_size,
		Color(Style.CREAM, 1.0),
		Color(0.043, 0.035, 0.051, 0.55),
		5,
		HORIZONTAL_ALIGNMENT_CENTER,
		w
	)
	if sub.is_empty():
		return
	var sub_size := 9
	var sub_text := sub.to_upper()
	var sub_w := Style.text_width(sub_text, sub_size) + 20.0
	var sub_h := 17.0
	var sub_x := (w - sub_w) * 0.5
	var sub_y := baseline_y + 9.0
	draw_rect(Rect2(sub_x, sub_y, sub_w, sub_h), Color(Style.INK, 0.94))
	Style.draw_text(
		self,
		Vector2(0.0, sub_y + 4.0 + Style.font().get_ascent(sub_size)),
		sub_text,
		sub_size,
		Color(Style.CREAM, 0.86),
		HORIZONTAL_ALIGNMENT_CENTER,
		w
	)
