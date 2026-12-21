extends UiScreen
## Mode select — VS CPU, 2-Player local, Training, Progression, Settings.
##
## Format cards write into `ui.match_config` (mode + difficulty); the system
## cards push the progression / settings screens. Everything is one focus
## chain, so keyboard, gamepad and touch share the same order.

const FORMATS := [
	{
		"id": "cpu", "title": "VS CPU", "index": "01",
		"description": "An adaptive rival that reads your habits, punishes your greed and learns your jumps.",
		"meta": "SOLO · ADAPTIVE AI · FULL ROSTER",
	},
	{
		"id": "local", "title": "2-PLAYER LOCAL", "index": "02",
		"description": "Two players, one machine, no excuses. Keyboard and gamepad profiles stay split.",
		"meta": "2 PLAYERS · SHARED SCREEN · FULL ROSTER",
	},
	{
		"id": "training", "title": "TRAINING", "index": "03",
		"description": "No clock, no crowd. A practice ring for spacing, combos and form testing.",
		"meta": "SOLO · SANDBOX · INPUT READOUT",
	},
]

const SYSTEM_ENTRIES := [
	{
		"id": "progression", "title": "PROGRESSION", "index": "04",
		"description": "Mastery, forms, upgrade trees and challenges for all 25 fighters.",
		"meta": "PROFILE · FORMS · UPGRADES",
	},
	{
		"id": "settings", "title": "SETTINGS", "index": "05",
		"description": "Quality, volume, touch surface, fullscreen and input remapping.",
		"meta": "IMAGE · SOUND · CONTROLS",
	},
]

var _mode_cards: Dictionary = {}
var _system_cards: Dictionary = {}
var _difficulty_buttons: Dictionary = {}
var _difficulty_note: Label = null
var _format_row: HFlowContainer = null
var _continue_button: Button = null


func build() -> void:
	set_heading("MATCH MAKER / STEP 01", "CHOOSE THE FORMAT")
	var lede := UiKit.body("One screen, two intentions. Choose who shares the sky with you.", 14)
	content.add_child(lede)

	var format_title := UiKit.kicker("FORMAT", UiKit.GOLD)
	content.add_child(format_title)

	_format_row = HFlowContainer.new()
	_format_row.add_theme_constant_override("h_separation", 10)
	_format_row.add_theme_constant_override("v_separation", 10)
	content.add_child(_format_row)
	for entry in FORMATS:
		_format_row.add_child(_make_card(entry, _mode_cards))

	content.add_child(UiKit.hsep())

	var difficulty_header := UiKit.hbox(10)
	difficulty_header.add_child(UiKit.kicker("CPU LEVEL", UiKit.GOLD))
	var difficulty_spacer := Control.new()
	difficulty_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	difficulty_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	difficulty_header.add_child(difficulty_spacer)
	difficulty_header.add_child(UiKit.mono("APPLIES TO VS CPU ONLY", 9, UiKit.MUTED))
	content.add_child(difficulty_header)

	var difficulty_row := HFlowContainer.new()
	difficulty_row.add_theme_constant_override("h_separation", 8)
	difficulty_row.add_theme_constant_override("v_separation", 8)
	content.add_child(difficulty_row)
	for entry in UiKit.DIFFICULTIES:
		var button := UiKit.button(str(entry["label"]))
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(128, 38)
		button.pressed.connect(_on_difficulty_pressed.bind(str(entry["id"])))
		difficulty_row.add_child(button)
		_difficulty_buttons[str(entry["id"])] = button

	_difficulty_note = UiKit.body("", 11, UiKit.alpha(UiKit.CREAM, 0.6))
	content.add_child(_difficulty_note)

	content.add_child(UiKit.hsep())
	content.add_child(UiKit.kicker("SYSTEM", UiKit.GOLD))
	var system_row := HFlowContainer.new()
	system_row.add_theme_constant_override("h_separation", 10)
	system_row.add_theme_constant_override("v_separation", 10)
	content.add_child(system_row)
	for entry in SYSTEM_ENTRIES:
		system_row.add_child(_make_card(entry, _system_cards))

	content.add_child(UiKit.hsep())
	var rules := HFlowContainer.new()
	rules.add_theme_constant_override("h_separation", 14)
	rules.add_theme_constant_override("v_separation", 8)
	for rule_data in [
		["RULE 01", "BEST OF THREE", "Two rounds take the sky."],
		["RULE 02", "99 SECOND CLOCK", "Timeout goes to the larger health bar."],
		["RULE 03", "NO OUTSIDE HELP", "Only fists, space, and the sky."],
	]:
		var rule_box := UiKit.vbox(2)
		rule_box.custom_minimum_size = Vector2(210, 0)
		rule_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rule_box.add_child(UiKit.kicker(str(rule_data[0]), UiKit.EMBER))
		rule_box.add_child(UiKit.display(str(rule_data[1]), 18))
		rule_box.add_child(UiKit.body(str(rule_data[2]), 10, UiKit.MUTED))
		rules.add_child(rule_box)
	content.add_child(rules)

	set_footer_note("BEST OF THREE · 99 SECONDS · ALL 25 FIGHTERS OPEN")
	add_footer_button("BACK", false, request_back)
	_continue_button = add_footer_button("CHOOSE FIGHTERS  →", true, _on_continue)
	_chain_focus()


func _make_card(entry: Dictionary, registry: Dictionary) -> Button:
	var card := Button.new()
	card.custom_minimum_size = Vector2(268, 128)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.pressed.connect(_on_card_pressed.bind(str(entry.get("id", ""))))
	card.add_theme_stylebox_override("normal", UiKit.box(UiKit.INK_SOFT, UiKit.LINE, 1, 6, 14, 12))
	card.add_theme_stylebox_override("hover", UiKit.box(UiKit.INK_RAISED, UiKit.GOLD, 1, 6, 14, 12))
	card.add_theme_stylebox_override("pressed", UiKit.box(UiKit.INK_RAISED, UiKit.GOLD, 1, 6, 14, 12))
	card.add_theme_stylebox_override("focus", UiKit.box(Color(0, 0, 0, 0), UiKit.GOLD, 2, 6, 0, 0))

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full_rect(margin)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	card.add_child(margin)

	var column := UiKit.vbox(5)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	var top := UiKit.hbox(8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var index_label := UiKit.display(str(entry.get("index", "")), 24, UiKit.alpha(UiKit.GOLD, 0.55))
	index_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(index_label)
	var title_label := UiKit.display(str(entry.get("title", "")), 22, UiKit.CREAM)
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_label)
	column.add_child(top)

	var description := UiKit.body(str(entry.get("description", "")), 10, UiKit.alpha(UiKit.CREAM, 0.62))
	description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(description)

	var meta := UiKit.mono(str(entry.get("meta", "")), 8, UiKit.alpha(UiKit.GOLD, 0.75))
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(meta)

	var key := str(entry.get("id", ""))

	var bar := ColorRect.new()
	bar.color = UiKit.LINE
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(bar)
	bar.anchor_left = 0.0
	bar.anchor_right = 0.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 1.0
	bar.offset_left = 0.0
	bar.offset_right = 3.0
	bar.offset_top = 0.0
	bar.offset_bottom = 0.0

	registry[key] = {
		"button": card,
		"title": title_label,
		"bar": bar,
	}
	return card


func _on_card_pressed(entry_id: String) -> void:
	match entry_id:
		"progression":
			if ui != null:
				ui.push("progression")
		"settings":
			if ui != null:
				ui.push("settings")
		_:
			if ui != null:
				ui.match_config["mode"] = entry_id
			_refresh()
			toast("%s SELECTED" % entry_id.to_upper())


func _on_difficulty_pressed(difficulty_id: String) -> void:
	if ui != null:
		ui.match_config["difficulty"] = difficulty_id
	_refresh()


func _on_continue() -> void:
	if ui == null:
		return
	if str(ui.match_config.get("mode", "cpu")) == "cpu" and str(ui.match_config.get("difficulty", "standard")) == "":
		ui.match_config["difficulty"] = "standard"
	ui.push("select")


func on_enter(_enter_params: Dictionary) -> void:
	_refresh()


func on_revealed() -> void:
	visible = true
	_refresh()
	call_deferred("focus_default")


func _refresh() -> void:
	var mode := "cpu"
	var difficulty := "standard"
	if ui != null:
		mode = str(ui.match_config.get("mode", "cpu"))
		difficulty = str(ui.match_config.get("difficulty", "standard"))
	for entry in FORMATS:
		var entry_id := str(entry["id"])
		var refs: Dictionary = _mode_cards.get(entry_id, {})
		if refs.is_empty():
			continue
		var selected := entry_id == mode
		var button: Button = refs["button"]
		button.add_theme_stylebox_override(
			"normal",
			UiKit.box(UiKit.INK_RAISED if selected else UiKit.INK_SOFT, UiKit.GOLD if selected else UiKit.LINE, 1, 6, 14, 12)
		)
		var title_label: Label = refs["title"]
		title_label.add_theme_color_override("font_color", UiKit.GOLD if selected else UiKit.CREAM)
		var bar: ColorRect = refs["bar"]
		bar.color = UiKit.GOLD if selected else UiKit.LINE

	var cpu_active := mode == "cpu"
	for difficulty_id in _difficulty_buttons.keys():
		var button: Button = _difficulty_buttons[difficulty_id]
		button.disabled = not cpu_active
		button.button_pressed = cpu_active and str(difficulty_id) == difficulty

	if _difficulty_note != null:
		if mode == "cpu":
			_difficulty_note.text = str(UiKit.difficulty(difficulty).get("description", ""))
		elif mode == "training":
			_difficulty_note.text = "Training ignores the clock. The CPU level selector is disabled."
		else:
			_difficulty_note.text = "Local versus ignores CPU level. Both fighters stay open."
	set_header_info("%s · %s" % [mode.to_upper(), difficulty.to_upper()])


func _chain_focus() -> void:
	var controls: Array = []
	for entry in FORMATS:
		var refs: Dictionary = _mode_cards.get(str(entry["id"]), {})
		if not refs.is_empty():
			controls.append(refs["button"])
	for difficulty_id in _difficulty_buttons.keys():
		controls.append(_difficulty_buttons[difficulty_id])
	for entry in SYSTEM_ENTRIES:
		var system_refs: Dictionary = _system_cards.get(str(entry["id"]), {})
		if not system_refs.is_empty():
			controls.append(system_refs["button"])
	if footer_actions != null:
		for child in footer_actions.get_children():
			controls.append(child)
	UiNav.chain(controls)
