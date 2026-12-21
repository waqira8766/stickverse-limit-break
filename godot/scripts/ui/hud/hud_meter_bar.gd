class_name BattleHudMeterBar
extends Control
## Thin labelled gauge used for the KI (0-100) and EN (0-1) readouts.
## The full state pulses its frame; the readout is the authoritative label the
## HUD test asserts on.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

var label_text := "KI"
var value := 0.0
var readout := "0"
var accent := Style.SUN
var mirror := false
var full := false
var segments := 10
var compact := false

var _pulse := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func set_value(next_value: float, next_readout: String, is_full: bool) -> void:
	var clamped := clampf(next_value, 0.0, 1.0)
	if is_equal_approx(clamped, value) and next_readout == readout and is_full == full:
		return
	value = clamped
	readout = next_readout
	full = is_full
	queue_redraw()


func advance(delta: float) -> void:
	if full and value > 0.0:
		_pulse = fmod(_pulse + delta * 4.0, TAU)
		queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var font_size := 8 if compact else 9
	var f := Style.font()
	var label_size := f.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var read_size := f.get_string_size(readout, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pad := 2.0
	var bar_h := clampf(h * 0.4, 3.0, 7.0)
	var bar_y := (h - bar_h) * 0.5

	var label_x := pad
	var read_x := w - read_size.x - pad
	var bar_left := label_size.x + pad + 7.0
	var bar_right := w - read_size.x - pad - 7.0
	if mirror:
		label_x = w - label_size.x - pad
		read_x = pad
		bar_left = read_size.x + pad + 7.0
		bar_right = w - label_size.x - pad - 7.0
	var bar_w := maxf(6.0, bar_right - bar_left)

	var baseline_y := (h - f.get_height(font_size)) * 0.5 + f.get_ascent(font_size)
	Style.draw_text(self, Vector2(label_x, baseline_y), label_text, font_size, Style.CREAM_DIM)
	Style.draw_text(self, Vector2(read_x, baseline_y), readout, font_size, Color(Style.CREAM, 0.82 if not full else 1.0))

	draw_rect(Rect2(bar_left, bar_y, bar_w, bar_h), Style.TRACK)
	var fill_w := bar_w * clampf(value, 0.0, 1.0)
	if fill_w > 0.0:
		var fill_x := bar_left + bar_w - fill_w if mirror else bar_left
		draw_rect(Rect2(fill_x, bar_y, fill_w, bar_h), accent)
		draw_rect(Rect2(fill_x, bar_y, fill_w, maxf(1.0, bar_h * 0.4)), Color(1.0, 1.0, 1.0, 0.18))
	for i in range(1, segments):
		var x := bar_left + bar_w * (float(i) / float(segments))
		draw_line(Vector2(x, bar_y), Vector2(x, bar_y + bar_h), Color(0.04, 0.03, 0.05, 0.65), 1.0)

	if full:
		var pulse := 0.35 + 0.4 * (0.5 + 0.5 * sin(_pulse))
		draw_rect(Rect2(bar_left, bar_y, bar_w, bar_h), Color(accent, pulse), false, 1.0)
