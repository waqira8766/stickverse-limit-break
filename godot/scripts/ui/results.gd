extends UiScreen
## Results — winner banner, reward breakdown, rematch / title.
##
## `UiService.show_results(winner, reward)` pushes this screen with two plain
## Dictionaries. The screen reads TS- and Godot-shaped keys so the host can pass
## either the ported `MatchReward` object or a hand-built summary:
##
## winner = { "name": "GOKU", "slot": 0, "title": "...", "quote": "...",
##            "rounds": [2, 0], "p1_name": ..., "p2_name": ..., "mode": "cpu",
##            "stats": { "best_combo": 6, "vitality": 0.42, "ki": 71 } }
## reward = { "xpTotal": 140, "currencyTotal": 90, "masteryBefore": 2,
##            "masteryAfter": 3, "levelsGained": 1, "formsReady": [...],
##            "challengeCompleted": false, "achievementsUnlocked": [...],
##            "xp": { "outcome": 60, ... }, "currency": { "outcome": 40, ... } }
##
## Missing keys render an explicit "NO REWARD DATA" state instead of failing.

var _winner: Dictionary = {}
var _reward: Dictionary = {}
var _body: VBoxContainer = null


func build() -> void:
	set_heading("MATCH COMPLETE", "RESULTS")
	_body = UiKit.vbox(14)
	content.add_child(_body)
	set_footer_note("ENTER RUNS IT BACK · ESC RETURNS TO TITLE")
	add_footer_button("TITLE", false, _on_title)
	add_footer_button("RUN IT BACK", true, _on_rematch)


func on_enter(enter_params: Dictionary) -> void:
	var winner_value: Variant = enter_params.get("winner", {})
	var reward_value: Variant = enter_params.get("reward", {})
	if winner_value is Dictionary:
		_winner = winner_value
	elif winner_value is int:
		_winner = { "slot": int(winner_value), "name": "PLAYER %d" % (int(winner_value) + 1) }
	else:
		_winner = {}
	if reward_value is Dictionary:
		_reward = reward_value
	else:
		_reward = {}
	_render()


func request_back() -> void:
	_on_title()


func _on_title() -> void:
	if ui != null:
		ui.leave_match()
	else:
		back_requested.emit()


func _on_rematch() -> void:
	if ui != null:
		ui.rematch_now()
	else:
		navigate_requested.emit("start_match", {})


func _render() -> void:
	if _body == null:
		return
	UiKit.clear(_body)
	var slot := int(_winner.get("slot", -1))
	var mode := str(_winner.get("mode", "cpu"))
	var drawn := slot < 0 and _winner.is_empty()
	var winner_name := str(_winner.get("name", "NO VICTOR"))
	var eyebrow := "THE SKY HOLDS ITS BREATH"
	if not drawn:
		if slot == 0:
			eyebrow = "PLAYER ONE VICTORY"
		elif mode == "cpu":
			eyebrow = "CPU VICTORY"
		elif slot == 1:
			eyebrow = "PLAYER TWO VICTORY"
		else:
			eyebrow = "VICTORY"
	var accent := UiKit.GOLD
	if _winner.has("color"):
		accent = UiKit.hex(str(_winner.get("color", "#ffcf5c")), UiKit.GOLD)

	var banner := UiKit.panel(20, accent, UiKit.INK_RAISED)
	var banner_row := UiKit.hbox(18)
	var sigil := UiKit.panel(0, accent, Color(accent, 0.12))
	sigil.custom_minimum_size = Vector2(96, 96)
	var initial := UiKit.display(winner_name.left(1), 48, accent)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sigil.add_child(initial)
	banner_row.add_child(sigil)

	var copy := UiKit.vbox(4)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_child(UiKit.kicker(eyebrow, accent))
	copy.add_child(UiKit.display(winner_name if not drawn else "DRAW", 48, UiKit.CREAM))
	var subtitle := str(_winner.get("title", _winner.get("epithet", "THE SKY REMEMBERS EVERY ROUND")))
	copy.add_child(UiKit.mono(subtitle.to_upper(), 9, UiKit.alpha(accent, 0.9)))
	var quote := str(_winner.get("quote", ""))
	if quote != "":
		copy.add_child(UiKit.body(quote, 11, UiKit.alpha(UiKit.CREAM, 0.6)))
	banner_row.add_child(copy)

	var score_column := UiKit.vbox(2)
	score_column.custom_minimum_size = Vector2(150, 0)
	var rounds: Array = _winner.get("rounds", [])
	var score_text := "—"
	if rounds.size() >= 2:
		score_text = "%d — %d" % [int(rounds[0]), int(rounds[1])]
	score_column.add_child(UiKit.kicker("ROUNDS", UiKit.MUTED))
	var score_label := UiKit.display(score_text, 28, UiKit.GOLD)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_column.add_child(score_label)
	var names := "%s / %s" % [str(_winner.get("p1_name", "P1")), str(_winner.get("p2_name", "P2"))]
	var names_label := UiKit.mono(names, 8, UiKit.MUTED)
	names_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_column.add_child(names_label)
	banner_row.add_child(score_column)
	banner.add_child(banner_row)
	_body.add_child(banner)

	var reward_panel := UiKit.panel(16, UiKit.LINE_STRONG)
	var reward_column := UiKit.vbox(8)
	reward_column.add_child(UiKit.kicker("REWARD SUMMARY", UiKit.GOLD))
	if _reward.is_empty():
		reward_column.add_child(UiKit.body("NO REWARD DATA — the progression provider is not wired yet.", 11, UiKit.MUTED))
	else:
		var xp_total := int(_pick(_reward, ["xpTotal", "xp_total", "xp"], 0))
		var currency_total := int(_pick(_reward, ["currencyTotal", "currency_total", "currency"], 0))
		var mastery_before := int(_pick(_reward, ["masteryBefore", "mastery_before"], 0))
		var mastery_after := int(_pick(_reward, ["masteryAfter", "mastery_after"], 0))
		var levels := int(_pick(_reward, ["levelsGained", "levels_gained"], mastery_after - mastery_before))
		reward_column.add_child(_reward_row("XP", "+%d" % xp_total, UiKit.GOLD, _breakdown_text(_reward.get("xp", {}), ["outcome", "performance", "combo", "firstWin", "challenge", "achievement"])))
		reward_column.add_child(_reward_row("CURRENCY", "+%d CR" % currency_total, UiKit.GOLD, _breakdown_text(_reward.get("currency", {}), ["outcome", "performance", "firstWin", "challenge", "achievement"])))
		var mastery_text := "%d → %d" % [mastery_before, mastery_after]
		if levels > 0:
			mastery_text += "  (+%d)" % levels
		reward_column.add_child(_reward_row("MASTERY", mastery_text, UiKit.CREAM, ""))

		var forms_ready := _pick(_reward, ["formsReady", "forms_ready"], [])
		if forms_ready is Array and not (forms_ready as Array).is_empty():
			var form_names: Array = []
			for form in forms_ready:
				form_names.append(str(form).to_upper())
			reward_column.add_child(_reward_row("FORMS READY", " · ".join(form_names), UiKit.EMBER, "Purchase them in PROGRESSION"))
		if bool(_pick(_reward, ["challengeCompleted", "challenge_completed"], false)):
			reward_column.add_child(_reward_row("CHALLENGE", "COMPLETE", UiKit.GOLD, "Claim the bonus in PROGRESSION"))
		var achievements := _pick(_reward, ["achievementsUnlocked", "achievements_unlocked"], [])
		if achievements is Array and not (achievements as Array).is_empty():
			var achievement_names: Array = []
			for achievement in achievements:
				achievement_names.append(str(achievement).to_upper())
			reward_column.add_child(_reward_row("ACHIEVEMENTS", " · ".join(achievement_names), UiKit.LAVENDER, ""))
	reward_panel.add_child(reward_column)
	_body.add_child(reward_panel)

	var stats: Dictionary = {}
	var stats_value: Variant = _winner.get("stats", {})
	if stats_value is Dictionary:
		stats = stats_value
	if not stats.is_empty():
		var stats_row := HFlowContainer.new()
		stats_row.add_theme_constant_override("h_separation", 10)
		stats_row.add_theme_constant_override("v_separation", 6)
		if stats.has("best_combo"):
			stats_row.add_child(_stat_card("BEST COMBO", str(int(stats["best_combo"]))))
		if stats.has("vitality"):
			stats_row.add_child(_stat_card("VITALITY", "%d%%" % int(round(float(stats["vitality"]) * 100.0))))
		if stats.has("ki"):
			stats_row.add_child(_stat_card("KI LEFT", str(int(stats["ki"]))))
		if stats.has("damage"):
			stats_row.add_child(_stat_card("DAMAGE", str(int(stats["damage"]))))
		if stats_row.get_child_count() > 0:
			_body.add_child(stats_row)

	var hint := UiKit.mono("RUN IT BACK KEEPS YOUR PICKS · TITLE RETURNS TO THE MAIN MENU", 9, UiKit.MUTED)
	_body.add_child(hint)
	UiKit.fade_in(banner, 0.0, 0.24)


func _reward_row(label: String, value: String, color: Color, detail: String) -> VBoxContainer:
	var column := UiKit.vbox(1)
	var top := UiKit.hbox(10)
	var label_node := UiKit.mono(label, 9, UiKit.MUTED)
	label_node.custom_minimum_size = Vector2(120, 0)
	label_node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(label_node)
	var value_node := UiKit.display(value, 18, color)
	value_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(value_node)
	column.add_child(top)
	if detail != "":
		var detail_node := UiKit.mono(detail, 8, UiKit.alpha(UiKit.MUTED, 0.85))
		detail_node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(detail_node)
	return column


func _stat_card(label: String, value: String) -> PanelContainer:
	var node := UiKit.panel(10, UiKit.LINE, UiKit.INK_SOFT)
	node.custom_minimum_size = Vector2(126, 0)
	var column := UiKit.vbox(1)
	column.add_child(UiKit.mono(label, 8, UiKit.MUTED))
	column.add_child(UiKit.display(value, 20))
	node.add_child(column)
	return node


func _breakdown_text(source: Variant, keys: Array) -> String:
	if not (source is Dictionary):
		return ""
	var dict: Dictionary = source
	var parts: Array = []
	for key in keys:
		if dict.has(key) and int(dict[key]) != 0:
			parts.append("%s %d" % [str(key).to_upper(), int(dict[key])])
	return " · ".join(parts)


func _pick(source: Dictionary, keys: Array, fallback: Variant) -> Variant:
	for key in keys:
		if source.has(key):
			return source[key]
	return fallback
