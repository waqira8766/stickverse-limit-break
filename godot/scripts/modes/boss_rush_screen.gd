extends Control
## Boss Rush / Arcade ladder screen — presentational only.
##
## Owns no combat state: it renders a RunState's ladder as a vertical,
## procedurally-drawn list (ink/gold palette) and EMITS signals the host
## (main / orchestrator) wires to the fight scene and results screen.
## Degrades gracefully: with no RunState it shows an empty-ladder notice.
##
## Host wiring (see godot/docs/MODES.md):
##   screen.setup(run)
##   screen.next_fight_requested.connect(_host_start_fight)   # config Dict
##   screen.run_abandoned.connect(_host_back_to_menu)
##   screen.run_completed.connect(_host_show_results)

signal next_fight_requested(config: Dictionary)
signal run_abandoned()
signal run_completed(summary: Dictionary)

const INK := Color(0.050980, 0.047059, 0.078431)       # match ui_kit.gd
const INK_SOFT := Color(0.105882, 0.098039, 0.160784)
const GOLD := Color(1.0, 0.811765, 0.360784)
const EMBER := Color(0.909804, 0.329412, 0.117647)
const CREAM := Color(0.968627, 0.941176, 0.874510)
const MUTED := Color(0.552941, 0.541176, 0.600000)
const LINE := Color(0.164706, 0.152941, 0.250980)
const DONE := Color(0.42, 0.78, 0.45)
const ROW_H := 34.0

var run: RunState = null
var _list: Control = null
var _progress_label: Label = null
var _next_label: Label = null
var _continue_button: Button = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()
	if run != null:
		refresh()


## Attach a run (or restore one from disk) and rebuild the display.
func setup(p_run: RunState) -> void:
	run = p_run
	refresh()


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = INK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	var title := Label.new()
	title.text = "LIMIT BREAK / LADDER"
	title.add_theme_color_override("font_color", GOLD)
	title.add_theme_font_size_override("font_size", 24)
	column.add_child(title)

	_progress_label = Label.new()
	_progress_label.add_theme_color_override("font_color", CREAM)
	_progress_label.add_theme_font_size_override("font_size", 14)
	column.add_child(_progress_label)

	_next_label = Label.new()
	_next_label.add_theme_color_override("font_color", GOLD)
	_next_label.add_theme_font_size_override("font_size", 14)
	column.add_child(_next_label)

	_list = Control.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.clip_contents = true
	column.add_child(_list)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)

	_continue_button = Button.new()
	_continue_button.text = "CONTINUE"
	_continue_button.custom_minimum_size = Vector2(180, 42)
	_continue_button.pressed.connect(_on_continue)
	buttons.add_child(_continue_button)

	var abandon := Button.new()
	abandon.text = "ABANDON RUN"
	abandon.custom_minimum_size = Vector2(180, 42)
	abandon.pressed.connect(_on_abandon)
	buttons.add_child(abandon)


func refresh() -> void:
	if run == null or run.ladder == null:
		_progress_label.text = "NO ACTIVE RUN"
		_next_label.text = "Start an Arcade or Boss Rush run from the mode select."
		_continue_button.disabled = true
		_draw_rows([])
		return
	var total := run.ladder.total()
	var position_text := "%d / %d" % [run.index + 1, total] if total > 0 else "DEPTH %d" % (run.index + 1)
	_progress_label.text = "%s  ·  %s  ·  SCORE %d  ·  LIVES %d" % [
		run.cfg.mode_id.to_upper(), position_text, run.score, maxi(run.lives, 0)]
	var upcoming := run.ladder.next_opponent(run.index)
	if upcoming.is_empty():
		_next_label.text = "RUN COMPLETE — SEE RESULTS"
		_continue_button.disabled = true
	else:
		var boss_tag := "  ·  BOSS" if run.ladder.is_boss(run.index, str(upcoming.get("id", ""))) else ""
		_next_label.text = "NEXT: %s (%s)%s" % [
			str(upcoming.get("name", "")), str(upcoming.get("universe", "")).to_upper(), boss_tag]
		_continue_button.disabled = run.is_over()
	_draw_rows(run.ladder.entries)


func _draw_rows(entries: Array[Dictionary]) -> void:
	for child in _list.get_children():
		child.queue_free()
	var font := ThemeDB.fallback_font
	var y := 0.0
	var width := maxf(_list.size.x, 320.0)
	for i in entries.size():
		var row := LadderRow.new()
		row.index = i
		row.entry = entries[i]
		row.font = font
		row.current = run != null and i == run.index and not run.is_over()
		row.position = Vector2(0, y)
		row.size = Vector2(width, ROW_H)
		_list.add_child(row)
		y += ROW_H + 4.0


func _on_continue() -> void:
	if run == null or run.is_over():
		return
	next_fight_requested.emit(run.fight_config())


func _on_abandon() -> void:
	run_abandoned.emit()


## Host calls this when the results screen confirms a finished run.
func finish_run() -> void:
	if run == null:
		return
	run_completed.emit(Scoring.results_summary(run.cfg, run))


class LadderRow:
	extends Control
	## One procedurally-drawn ladder row: index, name, universe, boss mark.
	var index: int = 0
	var entry: Dictionary = {}
	var font: Font = null
	var current: bool = false

	func _draw() -> void:
		var h := size.y
		var bg := Color(0.078431, 0.074510, 0.129412) # ink raised
		if current:
			bg = Color(0.164706, 0.152941, 0.250980)
		draw_rect(Rect2(Vector2.ZERO, size), bg)
		if current:
			draw_rect(Rect2(Vector2.ZERO, Vector2(3, h)), GOLD)
		var boss := bool(entry.get("boss", false))
		var text_color := MUTED
		if current or boss:
			text_color = GOLD
		var label := "%02d  %s" % [index + 1, str(entry.get("name", "?"))]
		var uni := str(entry.get("universe", "")).to_upper()
		draw_string(font, Vector2(14, h * 0.68), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, text_color)
		draw_string(font, Vector2(size.x * 0.55, h * 0.68), uni, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, MUTED)
		if boss:
			draw_string(font, Vector2(size.x - 70, h * 0.68), "BOSS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, EMBER)
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, 1)), LINE, false)
