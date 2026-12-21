extends UiScreen
## Stage select — Celestial Torii plus the five universe themes.
##
## Cards write straight into `ui.match_config["stage"]` (live preview seam:
## `UiService.stage_changed`), so the host can re-skin the arena before the
## player even confirms. Layout is a wrapping card flow that degrades to one
## column on a 390-wide phone.

var _cards: Dictionary = {}
var _selected_id := "celestial-torii"
var _row: HFlowContainer = null
var _current_label: Label = null


func build() -> void:
	set_heading("ARENA / STEP 03", "CHOOSE THE STAGE")
	content.add_child(UiKit.body("Six arenas. One sky. The stage sets the light, the debris and the crowd noise.", 14))

	_row = HFlowContainer.new()
	_row.add_theme_constant_override("h_separation", 10)
	_row.add_theme_constant_override("v_separation", 10)
	content.add_child(_row)

	for stage_data in UiKit.STAGES:
		_row.add_child(_make_card(stage_data))

	content.add_child(UiKit.hsep())
	_current_label = UiKit.mono("", 10, UiKit.GOLD)
	content.add_child(_current_label)

	set_footer_note("SELECTION IS LIVE · THE ARENA RELOADS WHEN YOU CONFIRM")
	add_footer_button("BACK", false, request_back)
	add_footer_button("CONFIRM & RETURN", true, _on_confirm)
	_chain()


func _make_card(stage_data: Dictionary) -> Button:
	var stage_id := str(stage_data.get("id", ""))
	var accent := UiKit.hex(str(stage_data.get("accent", "#e8541e")), UiKit.EMBER)
	var accent2 := UiKit.hex(str(stage_data.get("accent2", "#ffcf5c")), UiKit.GOLD)

	var card := Button.new()
	card.custom_minimum_size = Vector2(252, 196)
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.add_theme_stylebox_override("normal", UiKit.box(UiKit.INK_SOFT, UiKit.LINE, 1, 6, 0, 0))
	card.add_theme_stylebox_override("hover", UiKit.box(UiKit.INK_RAISED, accent, 1, 6, 0, 0))
	card.add_theme_stylebox_override("pressed", UiKit.box(UiKit.INK_RAISED, accent, 1, 6, 0, 0))
	card.add_theme_stylebox_override("focus", UiKit.box(Color(0, 0, 0, 0), UiKit.GOLD, 2, 6, 0, 0))
	card.pressed.connect(_on_card_pressed.bind(stage_id))

	var wash := ColorRect.new()
	wash.color = Color(accent, 0.30)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(wash)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wash.anchor_bottom = 0.0
	wash.offset_bottom = 56.0

	var seam := ColorRect.new()
	seam.color = accent2
	seam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(seam)
	seam.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seam.anchor_bottom = 0.0
	seam.offset_top = 54.0
	seam.offset_bottom = 56.0

	var column := UiKit.vbox(4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 14.0
	column.offset_right = -14.0
	column.offset_top = 10.0
	column.offset_bottom = -12.0
	card.add_child(column)

	var tag_row := UiKit.hbox(6)
	tag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tag := UiKit.mono(str(stage_data.get("tag", "THEME")), 8, accent2)
	tag_row.add_child(tag)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_row.add_child(spacer)
	var mark := UiKit.mono("◇", 11, UiKit.alpha(accent2, 0.8))
	tag_row.add_child(mark)
	column.add_child(tag_row)

	column.add_child(UiKit.kicker(str(stage_data.get("universe", "")), UiKit.alpha(UiKit.CREAM, 0.8)))
	column.add_child(UiKit.gap(24))

	var name_label := UiKit.display(str(stage_data.get("label", "")), 22, UiKit.CREAM)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(name_label)
	column.add_child(UiKit.body(str(stage_data.get("description", "")), 10, UiKit.alpha(UiKit.CREAM, 0.62)))

	_cards[stage_id] = {
		"button": card,
		"mark": mark,
		"name": name_label,
		"accent": accent,
	}
	return card


func _on_card_pressed(stage_id: String) -> void:
	_selected_id = stage_id
	if ui != null:
		ui.set_stage(stage_id)
	_refresh()


func _on_confirm() -> void:
	if ui != null:
		ui.set_stage(_selected_id)
	request_back()


func on_enter(_enter_params: Dictionary) -> void:
	if ui != null:
		_selected_id = str(ui.match_config.get("stage", "celestial-torii"))
	_refresh()


func on_revealed() -> void:
	visible = true
	on_enter({})
	call_deferred("focus_default")


func _refresh() -> void:
	for stage_id in _cards.keys():
		var refs: Dictionary = _cards[stage_id]
		var button: Button = refs["button"]
		var mark: Label = refs["mark"]
		var name_label: Label = refs["name"]
		var accent: Color = refs["accent"]
		var selected := str(stage_id) == _selected_id
		button.add_theme_stylebox_override(
			"normal",
			UiKit.box(UiKit.INK_RAISED if selected else UiKit.INK_SOFT, UiKit.GOLD if selected else UiKit.LINE, 1, 6, 0, 0)
		)
		mark.text = "◆ SELECTED" if selected else "◇"
		mark.add_theme_color_override("font_color", UiKit.GOLD if selected else UiKit.alpha(accent, 0.8))
		name_label.add_theme_color_override("font_color", UiKit.GOLD if selected else UiKit.CREAM)
	if _current_label != null:
		var entry := UiKit.stage(_selected_id)
		_current_label.text = "CURRENT ARENA · %s · %s" % [str(entry.get("label", "")), str(entry.get("universe", ""))]


func _chain() -> void:
	var controls: Array = []
	for stage_id in _cards.keys():
		controls.append((_cards[stage_id] as Dictionary)["button"])
	UiNav.grid(controls, clampi(int(size.x / 268.0), 1, 4))
	if footer_actions != null:
		for child in footer_actions.get_children():
			controls.append(child)
	UiNav.chain(controls)


func on_screen_resized() -> void:
	if _cards.is_empty():
		return
	var controls: Array = []
	for stage_data in UiKit.STAGES:
		var stage_id := str(stage_data.get("id", ""))
		if _cards.has(stage_id):
			controls.append((_cards[stage_id] as Dictionary)["button"])
	var columns := clampi(int((size.x - 80.0) / 268.0), 1, 4)
	UiNav.grid(controls, columns)
