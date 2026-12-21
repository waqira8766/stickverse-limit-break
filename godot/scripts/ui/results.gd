extends UiScreen
## Results — the match-settle screen.
##
## Pushed by UiService.show_results(winner, reward). The reward Dictionary is
## flattened locally (camelCase and snake_case keys both tolerated) and the
## XP / currency / mastery rows render from it, degrading to placeholders when
## the payload is empty. REMATCH calls `ui.rematch_now()`, TITLE calls
## `ui.leave_match()`; ESC behaves like TITLE so the flow never dead-ends.

var _winner: Dictionary = {}
var _reward_summary: Dictionary = {}
var _outcome_kicker: Label = null
var _winner_label: Label = null
var _match_info: Label = null
var _badges: HFlowContainer = null
var _reward_box: VBoxContainer = null


func custom_frame() -> bool:
	return false


func backdrop_color() -> Color:
	# Transparent: `_draw()` paints the ink backdrop + slash itself.
	return Color(0, 0, 0, 0)


func build() -> void:
	var frame := MarginContainer.new()
	frame.name = "Frame"
	UiKit.full_rect(frame)
	add_child(frame)
	_frame = frame

	body = UiKit.vbox(12)
	body.name = "Body"
	frame.add_child(body)

	var top := UiKit.hbox(12)
	top.add_child(UiKit.kicker("MATCH COMPLETE"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(spacer)
	_match_info = UiKit.mono("", 9, UiKit.MUTED)
	top.add_child(_match_info)
	body.add_child(top)

	var center := VBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 8)
	body.add_child(center)

	_outcome_kicker = UiKit.kicker("VICTORY")
	_outcome_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_outcome_kicker)
	_winner_label = UiKit.stroked("K.O.", 88, UiKit.CREAM)
	_winner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_winner_label)

	_badges = HFlowContainer.new()
	_badges.alignment = FlowContainer.ALIGNMENT_CENTER
	center.add_child(UiKit.gap(2))
	center.add_child(_badges)

	center.add_child(UiKit.gap(10))
	var reward_panel := UiKit.panel(18, UiKit.GOLD)
	reward_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_reward_box = UiKit.vbox(8)
	reward_panel.add_child(_reward_box)
	center.add_child(reward_panel)

	var footer := UiKit.hbox(10)
	var note := UiKit.mono("REMATCH RUNS THE SAME FIGHTERS AND STAGE.", 9, UiKit.MUTED)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer.add_child(note)
	var rematch_button := UiKit.button("REMATCH", true)
	rematch_button.custom_minimum_size = Vector2(180, 46)
	rematch_button.pressed.connect(_on_rematch)
	footer.add_child(rematch_button)
	var title_button := UiKit.button("TO TITLE")
	title_button.custom_minimum_size = Vector2(150, 46)
	title_button.pressed.connect(_on_to_title)
	footer.add_child(title_button)
	body.add_child(UiKit.hsep())
	body.add_child(footer)


func on_enter(enter_params: Dictionary) -> void:
	_winner = {}
	var winner_value: Variant = enter_params.get("winner", {})
	if winner_value is Dictionary:
		_winner = winner_value
	var reward: Dictionary = {}
	var reward_value: Variant = enter_params.get("reward", {})
	if reward_value is Dictionary:
		reward = reward_value
	_reward_summary = _flatten_reward(reward)
	_render()
	queue_redraw()


func on_screen_resized() -> void:
	# Long winner names (SUPREME KAMEHAMEHA, YAMAMOTO) must fit 390-wide.
	if _winner_label != null:
		var narrow := size.x < 780.0
		_winner_label.add_theme_font_size_override("font_size", 54 if narrow else 88)
		_winner_label.add_theme_constant_override("outline_size", 2 if narrow else 3)
	queue_redraw()


# --- rendering --------------------------------------------------------------

func _render() -> void:
	_winner_label.text = _winner_name()
	_outcome_kicker.text = _outcome_text()
	_match_info.text = _match_info_text()
	_render_badges()
	_render_rewards()


func _winner_name() -> String:
	var name_value := str(_winner.get("display_name", _winner.get("name", _winner.get("id", ""))))
	if name_value.length() == 0:
		return "DRAW"
	return name_value.to_upper()


func _outcome_text() -> String:
	var player_value: Variant = _winner.get("player_index", _winner.get("player", 0))
	var player_index := int(player_value)
	if player_index == 1:
		return "PLAYER 1 TAKES THE MATCH"
	if player_index == 2:
		return "PLAYER 2 TAKES THE MATCH"
	if str(_winner.get("id", "")).length() == 0:
		return "NO CONTEST"
	return "VICTORY"


func _match_info_text() -> String:
	var config := match_config()
	var stage_meta: Dictionary = UiKit.stage(str(config.get("stage", "celestial-torii")))
	return "%s · %s" % [str(config.get("mode", "cpu")).to_upper(), str(stage_meta.get("label", ""))]


func _render_badges() -> void:
	UiKit.clear(_badges)
	if bool(_reward_summary.get("first_win", false)):
		_badges.add_child(UiKit.badge("FIRST WIN", UiKit.EMBER))
	if bool(_reward_summary.get("challenge_complete", false)):
		_badges.add_child(UiKit.badge("CHALLENGE COMPLETE", UiKit.GOLD))
	var achievements: Array = _reward_summary.get("achievements", [])
	for achievement in achievements:
		_badges.add_child(UiKit.badge("ACHIEVEMENT — %s" % str(achievement), UiKit.LAVENDER))
	var forms_ready: Array = _reward_summary.get("forms_ready", [])
	for form in forms_ready:
		_badges.add_child(UiKit.badge("FORM READY — %s" % str(form).replace("_", " ").to_upper(), UiKit.GOLD))


func _render_rewards() -> void:
	UiKit.clear(_reward_box)
	_reward_box.add_child(UiKit.kicker("REWARDS"))
	var xp_total := int(_reward_summary.get("xp_total", 0))
	var currency_total := int(_reward_summary.get("currency_total", 0))
	_reward_box.add_child(_reward_row("XP EARNED", "+%s" % _format(xp_total), UiKit.GOLD))
	_reward_box.add_child(_reward_row("CREDITS EARNED", "+%s CR" % _format(currency_total), UiKit.GOLD))
	var before := int(_reward_summary.get("mastery_before", 0))
	var after := int(_reward_summary.get("mastery_after", 0))
	if after > 0 or before > 0:
		var mastery_text := "LV %d → LV %d" % [before, after]
		var levels := int(_reward_summary.get("levels_gained", 0))
		if levels > 0:
			mastery_text = "%s · +%d LEVEL" % [mastery_text, levels] if levels == 1 else "%s · +%d LEVELS" % [mastery_text, levels]
		_reward_box.add_child(_reward_row("MASTERY", mastery_text, UiKit.LAVENDER))
	if xp_total == 0 and currency_total == 0 and after == 0 and before == 0:
		_reward_box.add_child(UiKit.mono("NO REWARD DATA — PROGRESSION FEED PENDING.", 9, UiKit.MUTED))


func _reward_row(label_text: String, value_text: String, color: Color) -> Control:
	var row := UiKit.hbox(16)
	var name_label := UiKit.mono(label_text, 10, UiKit.MUTED)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value_label := UiKit.mono(value_text, 11, color)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row


# --- tolerant reward flattening ---------------------------------------------

func _flatten_reward(reward: Dictionary) -> Dictionary:
	return {
		"xp_total": _reward_int(reward, ["xp_total", "xpTotal"], _block_total(reward.get("xp", null))),
		"currency_total": _reward_int(reward, ["currency_total", "currencyTotal"], _block_total(reward.get("currency", null))),
		"mastery_before": _reward_int(reward, ["mastery_before", "masteryBefore"], 0),
		"mastery_after": _reward_int(reward, ["mastery_after", "masteryAfter"], 0),
		"levels_gained": _reward_int(reward, ["levels_gained", "levelsGained"], 0),
		"first_win": bool(reward.get("first_win_with_fighter", reward.get("firstWinWithFighter", false))),
		"challenge_complete": bool(reward.get("challenge_completed", reward.get("challengeCompleted", false))),
		"achievements": _as_str_array(reward.get("achievements_unlocked", reward.get("achievementsUnlocked", []))),
		"forms_ready": _as_str_array(reward.get("forms_ready", reward.get("formsReady", []))),
		"outcome": str(reward.get("outcome", "")),
	}


func _block_total(value: Variant) -> int:
	if value is Dictionary:
		var block: Dictionary = value
		return int(block.get("total", 0))
	if value is int or value is float:
		return int(value)
	return 0


func _reward_int(reward: Dictionary, keys: Array, fallback: int) -> int:
	for key in keys:
		var value: Variant = reward.get(key, null)
		if value is int or value is float:
			return int(value)
	return fallback


func _as_str_array(value: Variant) -> Array:
	var out: Array = []
	if value is Array:
		for entry in value:
			out.append(str(entry))
	return out


func _format(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	for index in range(digits.length() - 1, -1, -1):
		out = digits[index] + out
		var from_right := digits.length() - index
		if from_right % 3 == 0 and index > 0:
			out = "," + out
	return out


# --- actions ----------------------------------------------------------------

func _on_rematch() -> void:
	if ui == null:
		toast("UI SERVICE UNAVAILABLE")
		return
	ui.rematch_now()


func _on_to_title() -> void:
	if ui == null:
		toast("UI SERVICE UNAVAILABLE")
		return
	ui.leave_match()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		# Popping results would strand an empty stack; ESC returns to title.
		get_viewport().set_input_as_handled()
		_on_to_title()


# --- procedural backdrop ----------------------------------------------------

func _draw() -> void:
	var width := size.x
	var height := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.INK, true)
	# Ember slash band across the middle — the title motif, settled.
	var slash_height := clampf(height * 0.10, 30.0, 88.0)
	var y := height * 0.40
	var points := PackedVector2Array([
		Vector2(0.0, y - slash_height * 0.4),
		Vector2(width, y - slash_height * 0.9),
		Vector2(width, y - slash_height * 0.9 + slash_height),
		Vector2(0.0, y - slash_height * 0.4 + slash_height * 0.8),
	])
	draw_colored_polygon(points, UiKit.INK_RAISED)
	draw_line(points[0], points[1], Color(UiKit.EMBER, 0.55), 2.0, true)
	draw_line(points[3], points[2], Color(UiKit.GOLD, 0.25), 1.0, true)
	var dot_color := Color(UiKit.GOLD, 0.10)
	var step := 18.0
	for col in range(12):
		for row_index in range(8):
			var point := Vector2(width - 210.0 + col * step, height - 150.0 + row_index * step)
			if point.x < width - 20.0 and point.y < height - 20.0:
				draw_circle(point, 1.2, dot_color)
	draw_line(Vector2(0, 3.0), Vector2(width, 3.0), UiKit.EMBER, 2.0, true)
