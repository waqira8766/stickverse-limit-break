extends Control
## W36 UI worker: "ROUND N" → "FIGHT!" overlay banner sequence.
## Presentation only: transparent full-rect overlay, never hides fighters,
## never mutates combat state. Timing is tick-based (fixed-step presentation).

signal finished

const ROUND_TICKS := 75   # 1.25 s showing "ROUND N"
const FIGHT_TICKS := 30   # 0.5 s showing "FIGHT!"
const GOLD := Color("ffcf5c")
const EMBER := Color("e8541e")
const INK := Color("0d0c14")

var _phase := 0        # 0 = idle, 1 = round banner, 2 = fight banner
var _ticks := 0
var _round_label: Label
var _fight_label: Label
var _bar_top: ColorRect
var _bar_bot: ColorRect


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_round_label = _make_banner_label(110)
	_fight_label = _make_banner_label(120)
	_bar_top = ColorRect.new()
	_bar_top.color = INK
	_bar_top.position = Vector2.ZERO
	_bar_top.size = Vector2(size.x, 60.0) if size.x > 0 else Vector2(0, 60.0)
	_bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_bot = ColorRect.new()
	_bar_bot.color = INK
	_bar_bot.position = Vector2(0, size.y - 60.0) if size.y > 0 else Vector2.ZERO
	_bar_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar_top)
	add_child(_bar_bot)


func _make_banner_label(font_px: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_px)
	l.add_theme_color_override("font_color", GOLD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


## Start (or restart) the banner sequence: "ROUND N" for ROUND_TICKS,
## then "FIGHT!" for FIGHT_TICKS, then `finished`.
func play(round: int) -> void:
	_phase = 1
	_ticks = 0
	visible = true
	_round_label.text = "ROUND %d" % round
	_round_label.visible = true
	_fight_label.visible = false
	_bar_top.size.y = 60.0
	_bar_bot.position.y = size.y - 60.0


func _process(_delta: float) -> void:
	if _phase == 0:
		return
	_ticks += 1
	if _phase == 1 and _ticks >= ROUND_TICKS:
		_phase = 2
		_ticks = 0
		_round_label.visible = false
		_fight_label.text = "FIGHT!"
		_fight_label.visible = true
	elif _phase == 2 and _ticks >= FIGHT_TICKS:
		_phase = 0
		visible = false
		finished.emit()


func _draw() -> void:
	# Procedural ink-splatter banners: jagged polygon slabs top and bottom,
	# ember accent lines marking the letterbox edges.
	var w := size.x
	var h := size.y
	var top_pts := PackedVector2Array([
		Vector2(0, 0), Vector2(w, 0),
		Vector2(w, 54), Vector2(w * 0.7, 62), Vector2(w * 0.35, 50),
		Vector2(w * 0.15, 66), Vector2(0, 56),
	])
	var bot_pts := PackedVector2Array([
		Vector2(0, h), Vector2(w, h),
		Vector2(w, h - 54), Vector2(w * 0.7, h - 62),
		Vector2(w * 0.35, h - 50), Vector2(w * 0.15, h - 56),
	])
	var cols := PackedColorArray()
	for i in top_pts.size():
		cols.append(INK)
	draw_polygon(top_pts, cols)
	draw_polygon(bot_pts, cols)
	draw_line(Vector2(0, 58), Vector2(w, 58), EMBER, 2.0)
	draw_line(Vector2(0, h - 58), Vector2(w, h - 58), EMBER, 2.0)
