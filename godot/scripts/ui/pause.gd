extends UiScreen
## Pause overlay — resume, rematch, settings, quit.
##
## Lives above the battle as a child of `UiService` (not on the screen stack),
## so it can appear over any match state. It never pauses the sim itself: it
## emits intents and `UiService` forwards them to the host.

signal resume_requested
signal rematch_requested
signal settings_requested
signal quit_requested

var _panel: PanelContainer = null
var _round_label: Label = null
var _p1_name: Label = null
var _p2_name: Label = null
var _p1_wins: Label = null
var _p2_wins: Label = null
var _buttons: Array = []


func custom_frame() -> bool:
	return false


func backdrop_color() -> Color:
	return Color(0, 0, 0, 0)


func build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.04, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	UiKit.full_rect(dim)
	add_child(dim)

	var center := CenterContainer.new()
	UiKit.full_rect(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = UiKit.panel(26, UiKit.GOLD, UiKit.INK_RAISED)
	_panel.custom_minimum_size = Vector2(420, 0)
	center.add_child(_panel)

	var column := UiKit.vbox(10)
	_panel.add_child(column)

	column.add_child(UiKit.kicker("MATCH SUSPENDED", UiKit.GOLD))
	var title_row := UiKit.hbox(10)
	title_row.add_child(UiKit.display("PAUSED", 52))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(spacer)
	_round_label = UiKit.mono("ROUND 01", 10, UiKit.GOLD)
	_round_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(_round_label)
	column.add_child(title_row)
	column.add_child(UiKit.hsep())

	var score := UiKit.hbox(14)
	var p1_col := UiKit.vbox(2)
	p1_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_col.add_child(UiKit.mono("PLAYER ONE", 8, UiKit.MUTED))
	_p1_name = UiKit.display("—", 20)
	p1_col.add_child(_p1_name)
	_p1_wins = UiKit.mono("0", 12, UiKit.GOLD)
	p1_col.add_child(_p1_wins)
	score.add_child(p1_col)
	score.add_child(UiKit.vsep())
	var p2_col := UiKit.vbox(2)
	p2_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p2_header := UiKit.mono("RIVAL", 8, UiKit.MUTED)
	p2_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_col.add_child(p2_header)
	_p2_name = UiKit.display("—", 20)
	_p2_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_col.add_child(_p2_name)
	_p2_wins = UiKit.mono("0", 12, UiKit.GOLD)
	_p2_wins.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_col.add_child(_p2_wins)
	score.add_child(p2_col)
	column.add_child(score)
	column.add_child(UiKit.hsep())

	var menu := UiKit.vbox(6)
	for entry in [
		{ "label": "RESUME", "hint": "Back to the fight", "primary": true, "signal": "resume" },
		{ "label": "REMATCH", "hint": "Reset the score, keep the fire", "primary": false, "signal": "rematch" },
		{ "label": "SETTINGS", "hint": "Image, sound, touch, bindings", "primary": false, "signal": "settings" },
		{ "label": "QUIT TO TITLE", "hint": "Return to the main menu", "primary": false, "signal": "quit" },
	]:
		var row := UiKit.hbox(10)
		var button := UiKit.button(str(entry["label"]), bool(entry["primary"]))
		button.custom_minimum_size = Vector2(0, 44)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 12)
		button.pressed.connect(_on_menu_pressed.bind(str(entry["signal"])))
		row.add_child(button)
		var hint := UiKit.mono(str(entry["hint"]), 8, UiKit.MUTED)
		hint.custom_minimum_size = Vector2(150, 0)
		hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(hint)
		menu.add_child(row)
		_buttons.append(button)
	column.add_child(menu)

	var footer := UiKit.hbox(8)
	var hint_label := UiKit.mono("ESC RESUMES", 8, UiKit.alpha(UiKit.MUTED, 0.8))
	hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint_label)
	footer.add_child(UiKit.mono("RING OUTSIDE · ROUNDS BEST OF THREE", 8, UiKit.alpha(UiKit.MUTED, 0.6)))
	column.add_child(footer)

	UiNav.chain(_buttons)
	visible = false


func open(score_data: Dictionary = {}) -> void:
	visible = true
	_refresh_score(score_data)
	UiKit.fade_in(_panel, 0.0, 0.18)
	if not _buttons.is_empty():
		(_buttons[0] as Control).grab_focus()


func close() -> void:
	visible = false


func _refresh_score(score_data: Dictionary) -> void:
	if _round_label != null:
		_round_label.text = "ROUND %02d" % int(score_data.get("round", 1))
	if _p1_name != null:
		_p1_name.text = str(score_data.get("p1", "PLAYER ONE")).to_upper()
	if _p2_name != null:
		_p2_name.text = str(score_data.get("p2", "RIVAL")).to_upper()
	if _p1_wins != null:
		_p1_wins.text = "WINS %d" % int(score_data.get("wins1", 0))
	if _p2_wins != null:
		_p2_wins.text = "WINS %d" % int(score_data.get("wins2", 0))
	if _panel != null:
		var width := 420.0
		if size.x > 0.0 and size.x < 500.0:
			width = size.x - 48.0
		_panel.custom_minimum_size = Vector2(width, 0)


func _on_menu_pressed(action: String) -> void:
	match action:
		"resume":
			resume_requested.emit()
		"rematch":
			rematch_requested.emit()
		"settings":
			settings_requested.emit()
		"quit":
			quit_requested.emit()


func request_back() -> void:
	resume_requested.emit()


func on_screen_resized() -> void:
	if _panel != null:
		var width := 420.0
		if size.x > 0.0 and size.x < 500.0:
			width = size.x - 48.0
		_panel.custom_minimum_size = Vector2(width, 0)
