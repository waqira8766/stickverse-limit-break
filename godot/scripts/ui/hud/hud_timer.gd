class_name BattleHudTimer
extends Control
## Center round clock: 99 -> 0, red pulse under 10 seconds, round + phase labels.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

var seconds := 99
var round := 1
var phase := "GET READY"
var low := false

var _pulse := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func set_state(next_seconds: int, next_round: int, next_phase: String, is_low: bool) -> void:
	var clamped := clampi(next_seconds, 0, 99)
	if clamped == seconds and next_round == round and next_phase == phase and is_low == low:
		return
	seconds = clamped
	round = next_round
	phase = next_phase
	low = is_low
	queue_redraw()


func seconds_text() -> String:
	return "%02d" % seconds


func advance(delta: float) -> void:
	_pulse = fmod(_pulse + delta * (5.0 if low else 1.8), TAU)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var cut := minf(12.0, w * 0.14)
	var body := PackedVector2Array([
		Vector2(cut, 0.0),
		Vector2(w - cut, 0.0),
		Vector2(w, h * 0.18),
		Vector2(w * 0.94, h),
		Vector2(w * 0.06, h),
		Vector2(0.0, h * 0.18),
	])
	draw_colored_polygon(body, Color(0.071, 0.059, 0.086, 0.96))
	draw_rect(Rect2(cut, 0.0, w - cut * 2.0, 3.0), Style.VERMILION)

	var label_size := 7
	Style.draw_text(
		self,
		Vector2(0.0, 6.0 + Style.font().get_ascent(label_size)),
		"TIME",
		label_size,
		Color(Style.CREAM, 0.42),
		HORIZONTAL_ALIGNMENT_CENTER,
		w
	)

	var digit_size := int(clampf(h * 0.4, 24.0, 58.0))
	var f := Style.font()
	var digits := seconds_text()
	var baseline_y := h * 0.53 + (f.get_ascent(digit_size) - f.get_descent(digit_size)) * 0.5
	var digit_color := Style.CREAM
	if low:
		var blink := 0.55 + 0.45 * (0.5 + 0.5 * sin(_pulse))
		digit_color = Color(Style.LOW_HEALTH, blink)
	Style.draw_text_outlined(
		self,
		Vector2(0.0, baseline_y),
		digits,
		digit_size,
		digit_color,
		Color(0.043, 0.035, 0.051, 0.55),
		3,
		HORIZONTAL_ALIGNMENT_CENTER,
		w
	)

	var round_size := 7
	Style.draw_text(
		self,
		Vector2(0.0, h - 22.0 + Style.font().get_ascent(round_size)),
		"ROUND %d" % round,
		round_size,
		Style.SUN,
		HORIZONTAL_ALIGNMENT_CENTER,
		w
	)
	var phase_size := 6
	Style.draw_text(
		self,
		Vector2(0.0, h - 9.0 + Style.font().get_ascent(phase_size)),
		phase,
		phase_size,
		Color(Style.CREAM, 0.4),
		HORIZONTAL_ALIGNMENT_CENTER,
		w
	)
