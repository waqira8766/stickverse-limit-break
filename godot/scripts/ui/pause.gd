extends UiScreen
## Pause overlay — resume / rematch / settings / quit.
##
## Instantiated once by UiService.show_pause(score) and shown/hidden without
## entering the screen stack, so it never displaces the battle HUD. Signals
## mirror the UiService seams exactly: resume_requested → hide_pause,
## rematch_requested → rematch_now, settings_requested → push("settings"),
## quit_requested → leave_match. ESC resumes (unless a screen such as
## settings is stacked above this overlay).

signal resume_requested
signal rematch_requested
signal settings_requested
signal quit_requested

var _score: Dictionary = {}
var _score_label: Label = null
var _match_label: Label = null
var _resume_button: Button = null


func custom_frame() -> bool:
	return false


func backdrop_color() -> Color:
	# Translucent ink veil: the battle stays visible behind the overlay.
	return Color(UiKit.INK, 0.82)


func build() -> void:
	var center := CenterContainer.new()
	center.name = "Center"
	UiKit.full_rect(center)
	add_child(center)
	var panel := UiKit.panel(26, UiKit.GOLD)
	panel.custom_minimum_size = Vector2(360, 0)
	center.add_child(panel)
	var column := UiKit.vbox(10)
	panel.add_child(column)
	column.add_child(UiKit.kicker("MATCH PAUSED"))
	column.add_child(UiKit.display("PAUSED", 40))
	_match_label = UiKit.mono("", 9, UiKit.MUTED)
	_match_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_match_label)
	_score_label = UiKit.mono("", 13, UiKit.CREAM)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_score_label)
	column.add_child(UiKit.hsep())
	_resume_button = UiKit.button("RESUME", true)
	_resume_button.custom_minimum_size = Vector2(0, 46)
	_resume_button.pressed.connect(_on_resume)
	column.add_child(_resume_button)
	var rematch_button := UiKit.button("REMATCH")
	rematch_button.custom_minimum_size = Vector2(0, 40)
	rematch_button.pressed.connect(_on_rematch)
	column.add_child(rematch_button)
	var settings_button := UiKit.button("SETTINGS")
	settings_button.custom_minimum_size = Vector2(0, 40)
	settings_button.pressed.connect(_on_settings)
	column.add_child(settings_button)
	var quit_button := UiKit.button("QUIT TO TITLE")
	quit_button.custom_minimum_size = Vector2(0, 40)
	quit_button.pressed.connect(_on_quit)
	column.add_child(quit_button)
	column.add_child(UiKit.gap(4))
	var hint := UiKit.mono("ESC RESUMES · ARROWS + ENTER NAVIGATE", 8, UiKit.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)
	UiNav.chain([_resume_button, rematch_button, settings_button, quit_button])
	visible = false


## Called by UiService.show_pause(score) — never through push()/enter().
func open(score: Dictionary) -> void:
	_score = score
	visible = true
	_refresh_labels()
	_resume_button.grab_focus()


## Called by UiService.hide_pause().
func close() -> void:
	visible = false


func _refresh_labels() -> void:
	if _match_label == null or _score_label == null:
		return
	_match_label.text = "%s  VS  %s" % [_fighter_name(0), _fighter_name(1)]
	_score_label.text = _score_text()


func _fighter_name(player_index: int) -> String:
	var config := match_config()
	var id := str(config.get("p1" if player_index == 0 else "p2", ""))
	if id.is_empty():
		return "P%d" % (player_index + 1)
	var entry := repo().by_id(id)
	if entry != null and entry.display_name.length() > 0:
		return entry.display_name
	return id.to_upper()


func _score_text() -> String:
	var p1_rounds := int(_score.get("p1_rounds", _score.get("p1Rounds", -1)))
	var p2_rounds := int(_score.get("p2_rounds", _score.get("p2Rounds", -1)))
	if p1_rounds < 0 or p2_rounds < 0:
		var rounds_value: Variant = _score.get("rounds", null)
		if rounds_value is Dictionary:
			var rounds: Dictionary = rounds_value
			p1_rounds = int(rounds.get("p1", -1))
			p2_rounds = int(rounds.get("p2", -1))
	if p1_rounds >= 0 and p2_rounds >= 0:
		return "%d — %d" % [p1_rounds, p2_rounds]
	return "HOLD THE LINE"


func _on_resume() -> void:
	resume_requested.emit()


func _on_rematch() -> void:
	rematch_requested.emit()


func _on_settings() -> void:
	settings_requested.emit()


func _on_quit() -> void:
	quit_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if ui != null and ui.current_screen() != null:
		# A stacked screen (settings) owns ESC while it is open.
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		resume_requested.emit()
