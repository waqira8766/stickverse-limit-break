extends UiScreen
## Character select — 25-card roster, universe filters, dossier, P1/P2 lock flow.
##
## Roster data comes from `UiRosterRepository` (roster_manifest.json +
## data/fighters/<id>.json) and always has 25 entries: the repository fills
## placeholders when the export worker has not landed yet.
##
## Confirm flow: pick a card for the active side (P1 → P2 auto-advance), press
## LOCK to confirm that side, then ENTER ARENA. Tab swaps sides, Esc clears the
## locks before it leaves the screen.

const FILTER_ALL := "all"

var _p1 := "goku"
var _p2 := "naruto"
var _active_slot := 0
var _p1_confirmed := false
var _p2_confirmed := false
var _focus_id := "goku"
var _universe_filter := FILTER_ALL

var _tabs: HFlowContainer = null
var _grid: GridContainer = null
var _dossier: VBoxContainer = null
var _filter_buttons: Dictionary = {}
var _cards: Dictionary = {}
var _slot_label: Label = null
var _stage_button: Button = null
var _lock_button: Button = null
var _start_button: Button = null


func build() -> void:
	set_heading("ROSTER / STEP 02", "CHOOSE YOUR FIST")
	if ui != null:
		_p1 = str(ui.match_config.get("p1", "goku"))
		_p2 = str(ui.match_config.get("p2", "naruto"))
	_focus_id = _p1

	var top_row := HFlowContainer.new()
	top_row.add_theme_constant_override("h_separation", 8)
	top_row.add_theme_constant_override("v_separation", 8)
	var mode_chip := UiKit.badge("CPU · STANDARD", UiKit.GOLD)
	top_row.add_child(mode_chip)
	_slot_label = UiKit.mono("", 9, UiKit.GOLD)
	_slot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_slot_label)
	_stage_button = UiKit.button("STAGE · CELESTIAL TORII")
	_stage_button.custom_minimum_size = Vector2(0, 34)
	_stage_button.pressed.connect(_on_stage_pressed)
	top_row.add_child(_stage_button)
	var change_button := UiKit.button("FORMAT")
	change_button.custom_minimum_size = Vector2(0, 34)
	change_button.pressed.connect(_on_format_pressed)
	top_row.add_child(change_button)
	content.add_child(top_row)

	_tabs = HFlowContainer.new()
	_tabs.add_theme_constant_override("h_separation", 6)
	_tabs.add_theme_constant_override("v_separation", 6)
	content.add_child(_tabs)
	_build_tabs()

	_grid = GridContainer.new()
	_grid.name = "RosterGrid"
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	content.add_child(_grid)
	_build_cards()

	content.add_child(UiKit.hsep())

	var dossier_panel := UiKit.panel(16, UiKit.LINE_STRONG, UiKit.INK_RAISED)
	dossier_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(dossier_panel)
	_dossier = UiKit.vbox(10)
	dossier_panel.add_child(_dossier)

	set_footer_note("TAB SWITCHES SIDE · ENTER LOCKS · ESC CLEARS LOCKS")
	add_footer_button("BACK", false, request_back)
	_lock_button = add_footer_button("LOCK P1", true, _on_lock_pressed)
	_start_button = add_footer_button("ENTER ARENA →", false, _on_start_pressed)


func _build_tabs() -> void:
	UiKit.clear(_tabs)
	_filter_buttons.clear()
	var entries: Array = [{ "id": FILTER_ALL, "short": "ALL", "label": "ALL UNIVERSES", "color": "#ffcf5c" }]
	entries.append_array(UiKit.UNIVERSES)
	for entry in entries:
		var filter_id := str(entry.get("id", FILTER_ALL))
		var count_text := ""
		if filter_id == FILTER_ALL:
			count_text = str(repo().count())
		else:
			count_text = str(repo().by_universe(filter_id).size())
		var button := UiKit.button("%s  %s" % [str(entry.get("short", filter_id.to_upper())), count_text])
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(0, 32)
		button.add_theme_font_size_override("font_size", 10)
		if filter_id != FILTER_ALL:
			var accent := UiKit.hex(str(entry.get("color", "#ffcf5c")), UiKit.GOLD)
			button.add_theme_color_override("font_pressed_color", UiKit.INK)
			button.add_theme_stylebox_override("pressed", UiKit.box(accent, accent, 1, 4, 14, 7))
		button.pressed.connect(_on_filter_pressed.bind(filter_id))
		_tabs.add_child(button)
		_filter_buttons[filter_id] = button


func _build_cards() -> void:
	UiKit.clear(_grid)
	_cards.clear()
	var index := 0
	for entry in repo().all():
		index += 1
		var card := _make_card(entry, index)
		_grid.add_child(card)
	_on_screen_resized()


func _make_card(entry: UiRosterRepository.FighterEntry, index: int) -> Button:
	var card := Button.new()
	card.custom_minimum_size = Vector2(158, 74)
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.add_theme_stylebox_override("normal", UiKit.box(UiKit.INK_SOFT, UiKit.LINE, 1, 5, 10, 8))
	card.add_theme_stylebox_override("hover", UiKit.box(UiKit.INK_RAISED, UiKit.GOLD, 1, 5, 10, 8))
	card.add_theme_stylebox_override("pressed", UiKit.box(UiKit.INK_RAISED, UiKit.GOLD, 1, 5, 10, 8))
	card.add_theme_stylebox_override("focus", UiKit.box(Color(0, 0, 0, 0), UiKit.GOLD, 2, 5, 0, 0))
	card.pressed.connect(_on_card_pressed.bind(entry.id))
	card.focus_entered.connect(_on_card_focused.bind(entry.id))
	card.mouse_entered.connect(_on_card_focused.bind(entry.id))

	var column := UiKit.vbox(1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 12.0
	column.offset_right = -8.0
	column.offset_top = 7.0
	column.offset_bottom = -7.0
	card.add_child(column)

	var name_label := UiKit.display(entry.display_name, 17, UiKit.CREAM)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(name_label)

	var meta_label := UiKit.mono("%s · %s" % [entry.universe().get("short", ""), entry.archetype.to_upper()], 8, UiKit.MUTED)
	meta_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meta_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(meta_label)

	var flag_label := UiKit.mono(entry.unlock_text(), 7, UiKit.MUTED)
	flag_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(flag_label)

	var bar := ColorRect.new()
	bar.color = entry.primary
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar.anchor_right = 0.0
	bar.anchor_bottom = 1.0
	bar.offset_right = 3.0
	card.add_child(bar)

	_cards[entry.id] = {
		"button": card,
		"title": name_label,
		"meta": meta_label,
		"flag": flag_label,
		"bar": bar,
	}
	card.set_meta("fighter_id", entry.id)
	return card


# --- selection -------------------------------------------------------------

func _on_card_focused(fighter_id: String) -> void:
	if _focus_id == fighter_id:
		return
	_focus_id = fighter_id
	_refresh_dossier()


func _on_card_pressed(fighter_id: String) -> void:
	var entry := repo().by_id(fighter_id)
	if entry == null:
		return
	if not _ensure_unlocked(entry):
		return
	_focus_id = fighter_id
	if _active_slot == 0:
		if _p1 != fighter_id:
			_p1 = fighter_id
			_p1_confirmed = false
		_active_slot = 1
	else:
		if _p2 != fighter_id:
			_p2 = fighter_id
			_p2_confirmed = false
	_refresh_all()


func _ensure_unlocked(entry: UiRosterRepository.FighterEntry) -> bool:
	if ui == null:
		return true
	if ui.is_fighter_unlocked(entry.id):
		return true
	if ui.try_unlock(entry.id):
		toast("%s UNLOCKED" % entry.display_name)
		_refresh_all()
		return true
	if ui.currency() < entry.unlock_cost:
		toast("NEED %d CR — EARN IT IN BATTLE" % entry.unlock_cost)
	else:
		toast("UNLOCK UNAVAILABLE · %d CR REQUIRED" % entry.unlock_cost)
	return false


func _on_filter_pressed(filter_id: String) -> void:
	_universe_filter = filter_id
	_refresh_filters()
	_refresh_visibility()
	_refresh_dossier()


func _on_stage_pressed() -> void:
	if ui != null:
		ui.push("stage")


func _on_format_pressed() -> void:
	if ui == null:
		return
	if ui.stack_depth() > 1:
		ui.pop()
	else:
		ui.push("mode")


func _on_lock_pressed() -> void:
	if ui == null:
		return
	var fighter_id := _p1 if _active_slot == 0 else _p2
	if not ui.is_fighter_unlocked(fighter_id):
		toast("THAT FIGHTER IS STILL LOCKED")
		return
	if _active_slot == 0:
		_p1_confirmed = true
		_active_slot = 1
		toast("PLAYER ONE LOCKED")
	else:
		_p2_confirmed = true
		toast("RIVAL LOCKED")
	_refresh_all()


func _on_start_pressed() -> void:
	if ui == null:
		return
	if not (_p1_confirmed and _p2_confirmed):
		toast("LOCK BOTH FIGHTERS FIRST")
		return
	var config := ui.match_config.duplicate(true)
	config["p1"] = _p1
	config["p2"] = _p2
	ui.start_match(config)


func _switch_slot(slot: int) -> void:
	if _active_slot == slot:
		return
	_active_slot = clampi(slot, 0, 1)
	_focus_id = _p1 if _active_slot == 0 else _p2
	_refresh_all()


func request_back() -> void:
	if _p1_confirmed or _p2_confirmed:
		_p1_confirmed = false
		_p2_confirmed = false
		_active_slot = 0
		_refresh_all()
		toast("LOCKS CLEARED")
		return
	back_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_focus_next"):
		_switch_slot(1 - _active_slot)
		get_viewport().set_input_as_handled()


# --- refresh ---------------------------------------------------------------

func on_enter(_enter_params: Dictionary) -> void:
	_refresh_all()


func on_revealed() -> void:
	visible = true
	_refresh_all()
	call_deferred("focus_default")


func _refresh_all() -> void:
	_refresh_filters()
	_refresh_visibility()
	_refresh_cards()
	_refresh_dossier()
	_refresh_footer()
	_refresh_header()


func _refresh_header() -> void:
	if ui == null:
		return
	var mode := str(ui.match_config.get("mode", "cpu")).to_upper()
	var difficulty := str(UiKit.difficulty(str(ui.match_config.get("difficulty", "standard"))).get("short", "STD"))
	set_header_info("%s · %s   |   %d CR" % [mode, difficulty, ui.currency()])


func _refresh_filters() -> void:
	for filter_id in _filter_buttons.keys():
		var button: Button = _filter_buttons[filter_id]
		button.button_pressed = str(filter_id) == _universe_filter


func _refresh_visibility() -> void:
	var fallback_id := ""
	for entry in repo().all():
		var refs: Dictionary = _cards.get(entry.id, {})
		if refs.is_empty():
			continue
		var show := _universe_filter == FILTER_ALL or entry.universe_id == _universe_filter
		(refs["button"] as Button).visible = show
		if show and fallback_id == "":
			fallback_id = entry.id
	var focused_entry := repo().by_id(_focus_id)
	var focus_hidden := focused_entry == null or (_universe_filter != FILTER_ALL and focused_entry.universe_id != _universe_filter)
	if focus_hidden and fallback_id != "":
		_focus_id = fallback_id
	_on_screen_resized()


func _refresh_cards() -> void:
	for entry in repo().all():
		var refs: Dictionary = _cards.get(entry.id, {})
		if refs.is_empty():
			continue
		var button: Button = refs["button"]
		var title_label: Label = refs["title"]
		var meta_label: Label = refs["meta"]
		var flag_label: Label = refs["flag"]
		var bar: ColorRect = refs["bar"]
		var unlocked := ui == null or ui.is_fighter_unlocked(entry.id)
		var is_p1 := entry.id == _p1
		var is_p2 := entry.id == _p2
		var selected := is_p1 or is_p2
		var accent := UiKit.GOLD if selected else (entry.primary if unlocked else UiKit.LINE_STRONG)

		button.add_theme_stylebox_override(
			"normal",
			UiKit.box(UiKit.INK_RAISED if selected else UiKit.INK_SOFT, accent, 1, 5, 10, 8)
		)
		title_label.add_theme_color_override("font_color", UiKit.GOLD if selected else (UiKit.CREAM if unlocked else UiKit.MUTED))
		meta_label.add_theme_color_override("font_color", UiKit.alpha(entry.primary, 0.9) if unlocked else UiKit.MUTED)
		bar.color = UiKit.GOLD if selected else (entry.primary if unlocked else UiKit.LINE_STRONG)

		var tags: Array = []
		if is_p1:
			tags.append("P1")
		if is_p2:
			tags.append("CPU" if _is_cpu_mode() else "P2")
		if selected:
			flag_label.text = " · ".join(tags)
			flag_label.add_theme_color_override("font_color", UiKit.GOLD)
		elif not unlocked:
			flag_label.text = entry.unlock_text()
			flag_label.add_theme_color_override("font_color", UiKit.EMBER)
		else:
			flag_label.text = entry.archetype.to_upper()
			flag_label.add_theme_color_override("font_color", UiKit.alpha(UiKit.MUTED, 0.8))


func _is_cpu_mode() -> bool:
	return ui == null or str(ui.match_config.get("mode", "cpu")) == "cpu"


func _refresh_footer() -> void:
	var slot_name := "P1" if _active_slot == 0 else ("CPU" if _is_cpu_mode() else "P2")
	if _lock_button != null:
		_lock_button.text = "LOCK %s" % slot_name
	var both_locked := _p1_confirmed and _p2_confirmed
	if _start_button != null:
		_start_button.disabled = not both_locked
		_start_button.modulate.a = 1.0 if both_locked else 0.5
	if _slot_label != null:
		_slot_label.text = "SELECTING %s · %s" % [slot_name, "LOCKED" if (_p1_confirmed if _active_slot == 0 else _p2_confirmed) else "OPEN"]
	if _stage_button != null and ui != null:
		var stage_entry := UiKit.stage(str(ui.match_config.get("stage", "celestial-torii")))
		_stage_button.text = "STAGE · %s" % str(stage_entry.get("label", "CELESTIAL TORII"))


func _refresh_dossier() -> void:
	if _dossier == null:
		return
	UiKit.clear(_dossier)
	var entry := repo().by_id(_focus_id)
	if entry == null:
		entry = repo().first()
	if entry == null:
		_dossier.add_child(UiKit.body("Roster data unavailable.", 13, UiKit.MUTED))
		return
	var accent := entry.primary

	var head := UiKit.hbox(14)
	var portrait := UiKit.panel(0, accent, Color(accent, 0.14))
	portrait.custom_minimum_size = Vector2(74, 74)
	var initial := UiKit.display(entry.display_name.left(1), 38, accent)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	portrait.add_child(initial)
	head.add_child(portrait)

	var name_column := UiKit.vbox(2)
	name_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_column.add_child(UiKit.display(entry.display_name, 32))
	name_column.add_child(UiKit.mono("%s · %s · %s" % [entry.universe_label(), entry.archetype.to_upper(), entry.title], 9, UiKit.alpha(accent, 0.9)))
	name_column.add_child(UiKit.body(entry.quote, 11, UiKit.alpha(UiKit.CREAM, 0.62)))
	head.add_child(name_column)

	var unlock_text := "UNLOCKED"
	if ui != null and not ui.is_fighter_unlocked(entry.id):
		unlock_text = entry.unlock_text()
	elif entry.starting:
		unlock_text = "STARTING FIGHTER"
	var unlock_label := UiKit.mono(unlock_text, 9, UiKit.GOLD if unlock_text != "UNLOCKED" else UiKit.MUTED)
	unlock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(unlock_label)
	_dossier.add_child(head)

	var stats_row := HFlowContainer.new()
	stats_row.add_theme_constant_override("h_separation", 18)
	stats_row.add_theme_constant_override("v_separation", 6)
	for bar_data in entry.stat_bars():
		var stat_box := UiKit.stat_bar(
			str(bar_data["label"]),
			float(bar_data["value"]),
			accent,
			str(bar_data["display"])
		)
		stat_box.custom_minimum_size = Vector2(150, 0)
		stats_row.add_child(stat_box)
	_dossier.add_child(stats_row)

	_dossier.add_child(UiKit.hsep())

	var normals_header := UiKit.hbox(8)
	normals_header.add_child(UiKit.kicker("NORMALS · 8", UiKit.GOLD))
	var normals_spacer := Control.new()
	normals_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	normals_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	normals_header.add_child(normals_spacer)
	normals_header.add_child(UiKit.mono("FRAME DATA · DAMAGE", 8, UiKit.MUTED))
	_dossier.add_child(normals_header)

	var normal_grid := GridContainer.new()
	normal_grid.columns = 2
	normal_grid.add_theme_constant_override("h_separation", 16)
	normal_grid.add_theme_constant_override("v_separation", 3)
	for move in entry.normals:
		normal_grid.add_child(_move_line(move, accent))
	_dossier.add_child(normal_grid)

	var specials_header := UiKit.hbox(8)
	specials_header.add_child(UiKit.kicker("SPECIALS · 4", UiKit.GOLD))
	_dossier.add_child(specials_header)
	var special_grid := GridContainer.new()
	special_grid.columns = 2
	special_grid.add_theme_constant_override("h_separation", 16)
	special_grid.add_theme_constant_override("v_separation", 3)
	for move in entry.specials:
		special_grid.add_child(_move_line(move, accent))
	_dossier.add_child(special_grid)

	var ultimate := entry.ultimate
	var ultimate_panel := UiKit.panel(10, UiKit.GOLD, Color(UiKit.GOLD, 0.08))
	var ultimate_row := UiKit.hbox(10)
	ultimate_row.add_child(UiKit.kicker("ULTIMATE", UiKit.EMBER))
	var ultimate_name := UiKit.display(str(ultimate.get("name", "LIMIT BREAK")), 18, UiKit.GOLD)
	ultimate_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ultimate_row.add_child(ultimate_name)
	var ultimate_meta := "LIMIT BREAK"
	if int(ultimate.get("damage", 0)) > 0:
		ultimate_meta = "%d DMG · %dF STARTUP · %d KI" % [
			int(ultimate["damage"]), int(ultimate.get("startup", 0)), int(ultimate.get("cost", 0))
		]
	elif not bool(ultimate.get("has_data", false)):
		ultimate_meta = "AWAITING MOVE DATA"
	ultimate_row.add_child(UiKit.mono(ultimate_meta, 8, UiKit.MUTED))
	ultimate_panel.add_child(ultimate_row)
	_dossier.add_child(ultimate_panel)

	if not entry.forms.is_empty():
		var forms_row := HFlowContainer.new()
		forms_row.add_theme_constant_override("h_separation", 6)
		forms_row.add_theme_constant_override("v_separation", 6)
		forms_row.add_child(UiKit.kicker("FORMS", UiKit.MUTED))
		for form in entry.forms:
			if not (form is Dictionary):
				continue
			var form_dict: Dictionary = form
			var aura := UiKit.hex(str(form_dict.get("aura", "#ffcf5c")), UiKit.GOLD)
			forms_row.add_child(UiKit.badge(str(form_dict.get("shortName", form_dict.get("name", "FORM"))), aura))
		_dossier.add_child(forms_row)


func _move_line(move: Dictionary, accent: Color) -> HBoxContainer:
	var row := UiKit.hbox(6)
	var slot := UiKit.mono(str(move.get("slot", "")), 7, UiKit.alpha(UiKit.MUTED, 0.8))
	slot.custom_minimum_size = Vector2(70, 0)
	row.add_child(slot)
	var name_label := UiKit.label(str(move.get("name", "—")), 10, accent if bool(move.get("has_data", false)) else UiKit.MUTED)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name_label)
	var detail := "—"
	if bool(move.get("has_data", false)):
		detail = "%d DMG · %dF" % [int(move.get("damage", 0)), int(move.get("startup", 0))]
	row.add_child(UiKit.mono(detail, 8, UiKit.MUTED))
	return row


func on_screen_resized() -> void:
	if _grid == null:
		return
	var available := size.x - (120.0 if size.x > 780.0 else 40.0)
	var columns := clampi(int(available / 172.0), 2, 7)
	_grid.columns = columns
	var visible_cards: Array = []
	for entry in repo().all():
		var refs: Dictionary = _cards.get(entry.id, {})
		if refs.is_empty():
			continue
		var button: Button = refs["button"]
		if button.visible:
			visible_cards.append(button)
	UiNav.grid(visible_cards, columns)
	if not visible_cards.is_empty() and not _has_focus_in(visible_cards):
		(visible_cards[0] as Control).grab_focus()


func _has_focus_in(controls: Array) -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null:
		return false
	return controls.has(focused)
