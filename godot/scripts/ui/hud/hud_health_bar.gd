class_name BattleHudHealthBar
extends Control
## Player health bar with the TS delayed-damage trail: the cream "ghost" span
## holds the lost chunk for a 0.12 s hurt pause, then eases in behind the fill.
## Both spans are Control-drawn polygons; no textures.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

var ratio := 1.0
var ghost := 1.0
var mirror := false
var accent := Style.P1_TONE
var glow := Style.SUN
var low := false
var ko := false
var hit_flash := 0.0

var _pulse := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func set_values(fill: float, trail: float) -> void:
	var next_ratio := clampf(fill, 0.0, 1.0)
	var next_ghost := clampf(maxf(fill, trail), 0.0, 1.0)
	if is_equal_approx(next_ratio, ratio) and is_equal_approx(next_ghost, ghost):
		return
	ratio = next_ratio
	ghost = next_ghost
	queue_redraw()


func flash() -> void:
	hit_flash = 1.0
	queue_redraw()


func advance(delta: float) -> void:
	var dirty := false
	if hit_flash > 0.0:
		hit_flash = maxf(0.0, hit_flash - delta / 0.22)
		dirty = true
	if low and ratio > 0.0:
		_pulse = fmod(_pulse + delta * 5.2, TAU)
		dirty = true
	if dirty:
		queue_redraw()


func _span_points(value: float, slant: float, height_frac: float) -> PackedVector2Array:
	var w := size.x
	var h := size.y * height_frac
	var span := w * clampf(value, 0.0, 1.0)
	# Sub-pixel spans triangulate as degenerate (collinear) polygons and spam
	# "Invalid polygon data" errors; skip them instead of drawing a sliver.
	if span < 0.75:
		return PackedVector2Array()
	# A slant wider than the span folds the quad over itself (duplicate /
	# crossed corners → triangulation failure); keep the bevel inside the span.
	var bevel := minf(slant, span * 0.5)
	if mirror:
		var left := w - span
		return PackedVector2Array([
			Vector2(left + bevel, 0.0),
			Vector2(w, 0.0),
			Vector2(w, h),
			Vector2(left, h),
		])
	return PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(span, 0.0),
		Vector2(maxf(0.0, span - bevel), h),
		Vector2(0.0, h),
	])


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var slant := minf(8.0, h * 0.5)

	draw_rect(Rect2(0.0, 0.0, w, h), Color(Style.PANEL, 0.78))

	# Ghost first: it is always >= fill, so the lost chunk reads as a sliver.
	if ghost > 0.0:
		var ghost_pts := _span_points(ghost, slant, 1.0)
		if ghost_pts.size() == 4:
			draw_colored_polygon(ghost_pts, Style.GHOST)

	if ratio > 0.0:
		var fill_pts := _span_points(ratio, slant, 1.0)
		if fill_pts.size() == 4:
			var fill_color := accent
			if ko:
				fill_color = Color(Style.CREAM, 0.22)
			draw_colored_polygon(fill_pts, fill_color)
			var gloss := _span_points(ratio, slant * 0.6, 0.46)
			if gloss.size() == 4:
				draw_colored_polygon(gloss, Color(1.0, 1.0, 1.0, 0.16))

	# Ten-percent notches match the TS tick marks.
	for i in range(1, 10):
		var x := w * (float(i) / 10.0)
		draw_line(Vector2(x, 0.0), Vector2(x, h), Color(0.04, 0.03, 0.05, 0.55), 1.0)

	# Diagonal glint.
	draw_colored_polygon(PackedVector2Array([
		Vector2(w * 0.62, 0.0),
		Vector2(w * 0.78, 0.0),
		Vector2(w * 0.66, h),
		Vector2(w * 0.5, h),
	]), Color(1.0, 1.0, 1.0, 0.08))

	if low and ratio > 0.0:
		var pulse_alpha := 0.08 + 0.1 * (0.5 + 0.5 * sin(_pulse))
		draw_rect(Rect2(0.0, 0.0, w, h), Color(Style.LOW_HEALTH, pulse_alpha))

	draw_rect(Rect2(0.0, 0.0, w, h), Color(Style.CREAM, 0.2), false, 1.0)
	if low:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(Style.LOW_HEALTH, 0.25 + 0.25 * (0.5 + 0.5 * sin(_pulse))), false, 1.0)

	if hit_flash > 0.0:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(1.0, 1.0, 1.0, 0.65 * hit_flash))
