class_name DevPanel
extends Control
## Procedural text panels for DevOverlay (presentation only — never touches sim
## state). Two PackedStringArray columns are drawn with ThemeDB's fallback font;
## no labels, themes or textures are instantiated, so cost is one queue_redraw
## per pumped frame while the overlay is visible.
##
## Layout: wide viewports (>= 780 px, e.g. 1280x720) get two columns side by
## side; narrow/portrait ones (390x844) stack everything in a single column that
## starts below the frame-data timeline (NARROW_TOP, which the overlay reserves).

const COL_W := 386.0
const PAD := 8.0
const LINE_H := 15.0
const FONT_SIZE := 12
const WIDE_MIN := 780.0
const NARROW_TOP := 158.0

const BG := Color(0.02, 0.02, 0.05, 0.78)
const TEXT := Color(0.88, 0.92, 0.97)
const HEAD := Color(1.0, 0.82, 0.3)

var _lines_left: PackedStringArray = PackedStringArray()
var _lines_right: PackedStringArray = PackedStringArray()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Feed fresh text; called once per pumped frame by DevOverlay.
func set_columns(left: PackedStringArray, right: PackedStringArray) -> void:
	_lines_left = left
	_lines_right = right
	queue_redraw()


func is_wide() -> bool:
	return size.x >= WIDE_MIN


func _draw() -> void:
	if _lines_left.is_empty() and _lines_right.is_empty():
		return
	var font := ThemeDB.fallback_font
	if is_wide():
		_draw_column(Vector2(PAD, PAD), _lines_left, font)
		_draw_column(Vector2(PAD + COL_W + 10.0, PAD), _lines_right, font)
	else:
		_draw_column(Vector2(PAD, NARROW_TOP), _lines_left + _lines_right, font)


func _draw_column(origin: Vector2, lines: PackedStringArray, font: Font) -> void:
	var w := COL_W if is_wide() else size.x - PAD * 2.0
	var h := float(lines.size()) * LINE_H + PAD * 2.0
	draw_rect(Rect2(origin, Vector2(w, h)), BG)
	var y := origin.y + PAD
	for line in lines:
		var color := HEAD if line.begins_with("==") else TEXT
		draw_string(
			font, Vector2(origin.x + 6.0, y + LINE_H - 3.0), line,
			HORIZONTAL_ALIGNMENT_LEFT, w - 12.0, FONT_SIZE, color,
		)
		y += LINE_H
