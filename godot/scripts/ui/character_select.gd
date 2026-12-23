extends UiScreen
## Character select — roster browser, dossier and the P1 → P2 pick flow.
##
## Data seam: RosterBrowser (manifest + fighter JSON) with the UiService
## profile driving lock states. Custom frame: universe tabs + search bar on
## top, the card grid left (grid_layout metrics), the dossier panel right —
## the dossier stacks under the grid on narrow/mobile screens. Card art, the
## stickman silhouettes and the ink backdrop are drawn procedurally; there are
## no texture assets. P1 confirms, then P2 confirms, then `ui.start_match()`
## emits match_requested through the service seam.

const ALL_UNIVERSES := "all"
const DOSSIER_WIDTH := 344
const NARROW_WIDTH := 860.0

var _browser := RosterBrowser.new()
var _universe := ALL_UNIVERSES
var _search_text := ""
var _mode := "cpu"
var _difficulty := "standard"
var _picking := 0
var _p1_id := ""
var _p2_id := ""
var _columns := 6
var _card_size := Vector2i(150, 190)
var _wide_layout := true

var _main_box: BoxContainer = null
var _left_column: VBoxContainer = null
var _grid_scroll: ScrollContainer = null
var _grid: GridContainer = null
var _dossier_scroll: ScrollContainer = null
var _dossier_box: VBoxContainer = null
var _status_label: Label = null
var _search_edit: LineEdit = null
var _stage_button: Button = null
var _fight_button: Button = null
var _cards: Array[Button] = []
var _card_arts: Dictionary = {}
var _names_by_id: Dictionary = {}
var _tab_buttons: Array[Button] = []
var _tab_group := ButtonGroup.new()


func custom_frame() -> bool:
	return false


func backdrop_color() -> Color:
	# Transparent: `_draw()` paints the ink backdrop itself.
	return Color(0, 0, 0, 0)


func build() -> void:
	var frame := MarginContainer.new()
	frame.name = "Frame"
	UiKit.full_rect(frame)
	add_child(frame)
	_frame = frame

	body = UiKit.vbox(10)
	body.name = "Body"
	frame.add_child(body)

	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", 14)
	header.add_theme_constant_override("v_separation", 6)
	back_button = UiKit.button("BACK")
	back_button.custom_minimum_size = Vector2(92, 36)
	back_button.pressed.connect(request_back)
	header.add_child(back_button)
	var title_column := UiKit.vbox(2)
	title_column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_column.add_child(UiKit.kicker("ROSTER BROWSER"))
	title_column.add_child(UiKit.display("CHARACTER SELECT", 26))
	header.add_child(title_column)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(spacer)
	_status_label = UiKit.mono("", 10, UiKit.GOLD)
	_status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_status_label)
	body.add_child(header)
	body.add_child(UiKit.hsep())

	_left_column = UiKit.vbox(8)
	_left_column.add_child(_tabs_row())
	_grid_scroll = ScrollContainer.new()
	_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_column.add_child(_grid_scroll)
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_grid_scroll.add_child(_grid)

	_dossier_scroll = ScrollContainer.new()
	_dossier_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_dossier_box = UiKit.vbox(10)
	_dossier_scroll.add_child(_dossier_box)

	_apply_layout(true)
	body.add_child(_main_box)
	body.move_child(_main_box, 2)
	body.add_child(UiKit.hsep())
	body.add_child(_footer())


func on_enter(enter_params: Dictionary) -> void:
	_mode = str(enter_params.get("mode", match_config().get("mode", "cpu")))
	_difficulty = str(enter_params.get("difficulty", match_config().get("difficulty", "standard")))
	_picking = 0
	_p1_id = ""
	_p2_id = ""
	_apply_profile_state()
	_build_name_map()
	_rebuild_grid()
	_sync_tab_buttons()
	_refresh_picks()
	_refresh_stage_button()
	var entries := _visible_entries()
	if not entries.is_empty():
		var first_entry: Dictionary = entries[0]
		_render_dossier(first_entry)
	queue_redraw()


func on_revealed() -> void:
	super()
	_refresh_stage_button()


func on_screen_resized() -> void:
	queue_redraw()
	_apply_layout(false)
	_sync_grid_metrics()


# --- layout -----------------------------------------------------------------

func _apply_layout(force: bool) -> void:
	var wide := size.x >= NARROW_WIDTH if size.x > 0.0 else true
	var changed := force or _main_box == null or wide != _wide_layout
	_wide_layout = wide
	if not changed:
		_update_layout_sizes()
		return
	var old_box := _main_box
	_main_box = UiKit.hbox(14) if wide else UiKit.vbox(10)
	_main_box.name = "MainBox"
	_main_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_box.add_child(_left_column)
	_main_box.add_child(_dossier_scroll)
	if old_box != null and old_box != _main_box:
		# Children were re-parented by add_child; drop the empty shell.
		old_box.queue_free()
		body.add_child(_main_box)
		body.move_child(_main_box, 2)
	_update_layout_sizes()


func _update_layout_sizes() -> void:
	if _dossier_scroll == null or _left_column == null:
		return
	_left_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _wide_layout:
		_dossier_scroll.custom_minimum_size = Vector2(DOSSIER_WIDTH, 0)
		_dossier_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		_dossier_scroll.custom_minimum_size = Vector2(0, 250)
		_dossier_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN


func _footer() -> Control:
	var footer := UiKit.hbox(10)
	var note := UiKit.mono("P1 CONFIRMS, THEN P2. LOCKED CARDS UNLOCK WITH CREDITS.", 9, UiKit.MUTED)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(note)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 10)
	actions.add_theme_constant_override("v_separation", 6)
	var reset := UiKit.button("RESET PICKS")
	reset.custom_minimum_size = Vector2(120, 38)
	reset.pressed.connect(_on_reset_picks)
	actions.add_child(reset)
	_stage_button = UiKit.button("STAGE")
	_stage_button.custom_minimum_size = Vector2(150, 38)
	_stage_button.pressed.connect(_on_stage_pressed)
	actions.add_child(_stage_button)
	_fight_button = UiKit.button("LOCK IN · FIGHT", true)
	_fight_button.custom_minimum_size = Vector2(170, 38)
	_fight_button.disabled = true
	_fight_button.pressed.connect(_confirm_match)
	actions.add_child(_fight_button)
	footer.add_child(actions)
	return footer


func _tabs_row() -> Control:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	for option in _browser.universes():
		var universe_option: Dictionary = option
		var option_id := str(universe_option.get("id", ALL_UNIVERSES))
		var button := UiKit.button(_tab_label(option_id))
		button.toggle_mode = true
		button.button_group = _tab_group
		button.custom_minimum_size = Vector2(64, 32)
		button.add_theme_font_size_override("font_size", 11)
		button.set_meta("id", option_id)
		button.toggled.connect(_on_universe_toggled.bind(button, option_id))
		row.add_child(button)
		_tab_buttons.append(button)
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "SEARCH"
	_search_edit.custom_minimum_size = Vector2(150, 32)
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.add_theme_stylebox_override("normal", UiKit.box(UiKit.INK_SOFT, UiKit.LINE, 1, 4, 10, 7))
	_search_edit.add_theme_stylebox_override("focus", UiKit.box(Color(0, 0, 0, 0), UiKit.GOLD, 1, 4, 0, 0))
	_search_edit.text_changed.connect(_on_search_changed)
	row.add_child(_search_edit)
	return row


func _fill(node: Control, left: int, top: int, right: int, bottom: int) -> void:
	node.anchor_left = 0.0
	node.anchor_right = 1.0
	node.anchor_top = 0.0
	node.anchor_bottom = 1.0
	node.offset_left = float(left)
	node.offset_top = float(top)
	node.offset_right = -float(right)
	node.offset_bottom = -float(bottom)


func _tab_label(universe_id: String) -> String:
	if universe_id == ALL_UNIVERSES:
		return "ALL"
	var meta: Dictionary = UiKit.universe(universe_id)
	return str(meta.get("short", universe_id.to_upper()))


func _viewport_size() -> Vector2i:
	var viewport := get_viewport_rect().size
	if viewport.x <= 1.0 or viewport.y <= 1.0:
		viewport = Vector2(1280.0, 720.0)
	return Vector2i(int(viewport.x), int(viewport.y))


# --- grid -------------------------------------------------------------------

func _visible_entries() -> Array:
	if _search_text.length() > 0:
		return _browser.search(_search_text)
	return _browser.filter(_universe)


func _grid_metrics(count: int) -> Dictionary:
	var vp := _viewport_size()
	var base: Dictionary = _browser.grid_layout(maxi(count, 1), vp)
	var columns := int(base.get("columns", 6))
	var card := Vector2i(base.get("card_size", Vector2i(150, 190)))
	var h_margin := 16 if vp.x < 780 else int(clampf(float(vp.x) * 0.045, 28.0, 64.0))
	var avail_w := float(vp.x - h_margin * 2) - (float(DOSSIER_WIDTH + 28) if _wide_layout else 16.0)
	if avail_w > 120.0:
		var sep := 10.0
		while columns > 2 and float(columns * card.x) + float(columns - 1) * sep > avail_w:
			columns -= 1
		var max_card_w := int(floor((avail_w - float(columns - 1) * sep) / float(columns)))
		if max_card_w > 60 and max_card_w < card.x:
			var ratio := float(card.y) / float(maxi(card.x, 1))
			card = Vector2i(max_card_w, int(round(float(max_card_w) * ratio)))
	return {"columns": maxi(columns, 1), "card_size": card}


func _sync_grid_metrics() -> void:
	var entries := _visible_entries()
	var layout := _grid_metrics(entries.size())
	var columns := int(layout.get("columns", 6))
	var card_size := Vector2i(layout.get("card_size", Vector2i(150, 190)))
	if columns != _columns or card_size != _card_size:
		_rebuild_grid()


func _rebuild_grid() -> void:
	var entries := _visible_entries()
	UiKit.clear(_grid)
	_cards.clear()
	_card_arts.clear()
	if entries.is_empty():
		_grid.add_child(UiKit.body("ROSTER DATA PENDING — CARDS APPEAR WHEN THE EXPORT LANDS.", 12, UiKit.MUTED))
		return
	var layout := _grid_metrics(entries.size())
	_columns = int(layout.get("columns", 6))
	_card_size = Vector2i(layout.get("card_size", Vector2i(150, 190)))
	_grid.columns = maxi(_columns, 1)
	for entry in entries:
		var card_entry: Dictionary = entry
		_grid.add_child(_make_card(card_entry))
	UiNav.grid(_cards, _columns)


func _make_card(entry: Dictionary) -> Button:
	var id := str(entry.get("id", ""))
	var display := str(entry.get("display_name", str(entry.get("name", id)).to_upper()))
	var available := bool(entry.get("available", false))
	var cost := int(entry.get("unlock_cost", 0))
	var card := UiKit.button("")
	card.custom_minimum_size = Vector2(_card_size)
	var inner := UiKit.vbox(4)
	_fill(inner, 8, 6, 8, 6)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(inner)
	var art := CardArt.new()
	art.base_color = RosterBrowser.fallback_color(id)
	# Portrait seam: real PNG (W21) when it exists, procedural art otherwise.
	art.portrait = _browser.portrait(entry)
	art.universe_short = _tab_label(str(entry.get("universe", "")))
	art.locked = not available
	art.cost_text = "" if available else "%d CR" % cost
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(art)
	var name_label := UiKit.mono(display, 11, UiKit.CREAM if available else UiKit.MUTED)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(name_label)
	var status := UiKit.mono("READY" if available else "LOCKED · %d CR" % cost, 9, UiKit.GOLD if available else UiKit.MUTED)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(status)
	card.pressed.connect(_on_card_pressed.bind(entry))
	card.focus_entered.connect(_on_card_focused.bind(entry))
	_cards.append(card)
	_card_arts[id] = art
	return card


# --- dossier ----------------------------------------------------------------

func _on_card_focused(entry: Dictionary) -> void:
	_render_dossier(entry)


func _render_dossier(entry: Dictionary) -> void:
	if _dossier_box == null:
		return
	UiKit.clear(_dossier_box)
	var dossier: Dictionary = _browser.dossier(entry)
	var head := UiKit.panel(14, UiKit.GOLD)
	var head_box := UiKit.vbox(3)
	head_box.add_child(UiKit.kicker("DOSSIER"))
	head_box.add_child(UiKit.display(str(dossier.get("display_name", "")), 24))
	var universe_meta: Dictionary = UiKit.universe(str(dossier.get("universe", "")))
	head_box.add_child(UiKit.mono("%s · %s" % [str(universe_meta.get("label", "")), str(dossier.get("archetype", ""))], 9, UiKit.MUTED))
	head.add_child(head_box)
	_dossier_box.add_child(head)
	var bars: Dictionary = dossier.get("stat_bars", {})
	var bar_keys := [["health", "VITALITY"], ["damage", "POWER"], ["speed", "VELOCITY"], ["weight", "WEIGHT"]]
	for bar_pair in bar_keys:
		var key := str(bar_pair[0])
		var label_text := str(bar_pair[1])
		var value := clampf(float(bars.get(key, 0.0)), 0.0, 1.0)
		_dossier_box.add_child(UiKit.stat_bar(label_text, value, UiKit.GOLD, "%d%%" % int(round(value * 100.0))))
	_dossier_box.add_child(UiKit.hsep())
	_moves_section(dossier, "normals", "NORMALS · 8", UiKit.NORMAL_SLOT_LABELS)
	_moves_section(dossier, "specials", "SPECIALS · 4", UiKit.SPECIAL_SLOT_LABELS)
	_ultimate_section(dossier)
	_forms_section(dossier)


func _moves_section(dossier: Dictionary, section_key: String, title_text: String, slot_labels: Array) -> void:
	_dossier_box.add_child(UiKit.kicker(title_text))
	var moves_value: Variant = dossier.get(section_key, [])
	var moves: Array = moves_value if moves_value is Array else []
	for slot_index in range(slot_labels.size()):
		var move_value: Variant = moves[slot_index] if slot_index < moves.size() else {}
		var move: Dictionary = move_value if move_value is Dictionary else {}
		var row := UiKit.hbox(8)
		var slot := UiKit.mono(str(slot_labels[slot_index]), 8, UiKit.MUTED)
		slot.custom_minimum_size = Vector2(92, 0)
		row.add_child(slot)
		var has_move := str(move.get("name", "")).length() > 0
		var name_label := UiKit.mono(str(move.get("name", "—")), 10, UiKit.CREAM if has_move else UiKit.MUTED)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var detail_text := ""
		if section_key == "normals":
			detail_text = "%dF · %d DMG" % [int(move.get("startup", 0)), int(move.get("damage", 0))]
		else:
			detail_text = "%d EN · %d CD" % [int(move.get("cost", 0)), int(move.get("cooldown", 0))]
		var detail := UiKit.mono(detail_text, 8, UiKit.MUTED)
		detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(detail)
		_dossier_box.add_child(row)
	_dossier_box.add_child(UiKit.gap(4))


func _ultimate_section(dossier: Dictionary) -> void:
	_dossier_box.add_child(UiKit.kicker("LIMIT BREAK"))
	var ultimate_value: Variant = dossier.get("ultimate", {})
	var ultimate: Dictionary = ultimate_value if ultimate_value is Dictionary else {}
	if str(ultimate.get("name", "")).length() == 0:
		_dossier_box.add_child(UiKit.mono("ULTIMATE DATA PENDING", 10, UiKit.MUTED))
	else:
		var row := UiKit.hbox(8)
		var name_label := UiKit.mono(str(ultimate.get("name", "")), 10, UiKit.GOLD)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var detail := UiKit.mono("%d DMG" % int(ultimate.get("damage", 0)), 8, UiKit.GOLD)
		detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(detail)
		_dossier_box.add_child(row)
	_dossier_box.add_child(UiKit.gap(4))


func _forms_section(dossier: Dictionary) -> void:
	_dossier_box.add_child(UiKit.kicker("FORMS"))
	var forms_value: Variant = dossier.get("forms", [])
	var forms: Array = forms_value if forms_value is Array else []
	if forms.is_empty():
		_dossier_box.add_child(UiKit.mono("NO FORM DATA", 9, UiKit.MUTED))
		return
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	for form_entry in forms:
		var form: Dictionary = form_entry if form_entry is Dictionary else {}
		var aura := UiKit.hex(str(form.get("aura", "#ffcf5c")))
		var short_name := str(form.get("short_name", str(form.get("name", "FORM"))))
		flow.add_child(UiKit.badge("%s · M%d" % [short_name, int(form.get("unlock_mastery", 0))], aura))
	_dossier_box.add_child(flow)


# --- pick flow --------------------------------------------------------------

func _on_card_pressed(entry: Dictionary) -> void:
	if not bool(entry.get("available", false)):
		_try_unlock(entry)
		return
	var id := str(entry.get("id", ""))
	if _picking == 0:
		_p1_id = id
		_picking = 1
		_refresh_picks()
		toast("P1 LOCKED — P2 PICK NOW")
		return
	if _picking == 1:
		_p2_id = id
		_confirm_match()


func _confirm_match() -> void:
	_refresh_picks()
	if ui == null:
		toast("UI SERVICE UNAVAILABLE — CANNOT START MATCH")
		return
	var config: Dictionary = {
		"p1": _p1_id,
		"p2": _p2_id,
		"mode": _mode,
		"difficulty": _difficulty,
		"stage": str(ui.match_config.get("stage", "celestial-torii")),
	}
	ui.start_match(config)


func _try_unlock(entry: Dictionary) -> void:
	var id := str(entry.get("id", ""))
	if ui == null:
		toast("LOCKED — UNLOCK NEEDS THE UI SERVICE")
		return
	var gate: Dictionary = _browser.can_unlock(entry, ui.profile)
	if not bool(gate.get("ok", false)):
		if str(gate.get("reason", "")) == "unlocked":
			# Stale card state: the profile already owns this fighter.
			_apply_profile_state()
			_rebuild_grid()
			return
		toast("INSUFFICIENT CREDITS — %d CR NEEDED" % int(gate.get("cost", 0)))
		return
	var spent := ui.try_unlock(id)
	if spent:
		toast("UNLOCKED — %s" % _pick_name(id))
		_apply_profile_state()
		_rebuild_grid()
	else:
		toast("UNLOCK REQUESTED — AWAITING PROGRESSION HOST")


func _on_reset_picks() -> void:
	_picking = 0
	_p1_id = ""
	_p2_id = ""
	_refresh_picks()


func _on_stage_pressed() -> void:
	navigate_requested.emit("stage", {})


func _refresh_picks() -> void:
	for id in _card_arts:
		var art: CardArt = _card_arts[id]
		var text := ""
		var color := UiKit.GOLD
		if _p1_id == String(id):
			text = "P1"
		if _p2_id == String(id):
			text = "P1+P2" if text.length() > 0 else "P2"
			color = UiKit.EMBER if _p1_id != String(id) else UiKit.GOLD
		art.pick_text = text
		art.pick_color = color
		art.queue_redraw()
	_status_label.text = "%s · P1 %s · P2 %s" % [_mode_label(), _pick_name(_p1_id), _pick_name(_p2_id)]
	if _fight_button != null:
		_fight_button.disabled = not (_p1_id.length() > 0 and _p2_id.length() > 0)


func _mode_label() -> String:
	if _mode == "versus" or _mode == "local":
		return "2P LOCAL"
	if _mode == "training":
		return "TRAINING"
	return "VS CPU"


func _pick_name(id: String) -> String:
	if id.length() == 0:
		return "—"
	var known := str(_names_by_id.get(id, ""))
	if known.length() > 0:
		return known
	return id.to_upper()


func _refresh_stage_button() -> void:
	if _stage_button == null:
		return
	var stage_meta: Dictionary = UiKit.stage(str(match_config().get("stage", "celestial-torii")))
	_stage_button.text = "STAGE · %s" % str(stage_meta.get("label", "CELESTIAL TORII")).to_upper()


func _build_name_map() -> void:
	_names_by_id = {}
	for entry in _browser.load_roster():
		var row: Dictionary = entry
		_names_by_id[str(row.get("id", ""))] = str(row.get("display_name", str(row.get("name", ""))))


func _apply_profile_state() -> void:
	if ui == null:
		return
	var profile: Dictionary = ui.profile
	if bool(profile.get("debug_unlock_all", false)):
		for entry in _browser.load_roster():
			var row: Dictionary = entry
			row["available"] = true
		return
	var unlocked_value: Variant = profile.get("unlocked_fighters", [])
	var unlocked: Array = unlocked_value if unlocked_value is Array else []
	if not unlocked.is_empty():
		_browser.apply_profile(profile)


func _sync_tab_buttons() -> void:
	for button in _tab_buttons:
		button.set_pressed_no_signal(str(button.get_meta("id", ALL_UNIVERSES)) == _universe)


func _on_universe_toggled(pressed: bool, button: Button, universe_id: String) -> void:
	if not pressed:
		button.set_pressed_no_signal(true)
		return
	_universe = universe_id
	_rebuild_grid()


func _on_search_changed(text_value: String) -> void:
	_search_text = text_value.strip_edges()
	_rebuild_grid()


# --- procedural card art ----------------------------------------------------

func _draw() -> void:
	var width := size.x
	var height := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.INK, true)
	draw_line(Vector2(0, 2.0), Vector2(width, 2.0), UiKit.EMBER, 2.0, true)
	var dot_color := Color(UiKit.GOLD, 0.06)
	var step := 20.0
	for col in range(14):
		for row_index in range(9):
			var point := Vector2(col * step, row_index * step)
			if point.y < height - 12.0:
				draw_circle(point, 1.0, dot_color)


class CardArt extends Control:
	## Procedural roster card art: two-tone diagonal, a fighting-pose stickman
	## silhouette, universe short label and (when locked) an ink veil + lock
	## glyph. Drawn per card in `_draw()`; no textures anywhere.

	var base_color := UiKit.GOLD
	var portrait: Texture2D = null
	var universe_short := ""
	var locked := false
	var cost_text := ""
	var pick_text := ""
	var pick_color := UiKit.GOLD

	func _draw() -> void:
		var width := size.x
		var height := size.y
		if width <= 2.0 or height <= 2.0:
			return
		var alpha := 0.45 if locked else 1.0
		draw_rect(Rect2(Vector2.ZERO, size), Color(base_color, 0.16 * alpha), true)
		var band := PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(width, 0.0),
			Vector2(width, height * 0.46),
			Vector2(0.0, height * 0.62),
		])
		if portrait != null:
			# Real portrait art (W21) when the PNG exists; the band tint keeps
			# the card tied to its universe identity color.
			draw_texture_rect(portrait, Rect2(Vector2.ZERO, size), false, Color(1.0, 1.0, 1.0, alpha))
		draw_colored_polygon(band, Color(base_color, 0.30 * alpha))
		draw_line(Vector2(0.0, height * 0.62), Vector2(width, height * 0.46), Color(base_color, 0.85 * alpha), 1.5, true)
		if portrait == null:
			# Fighting-pose stickman silhouette (original procedural art).
			var cream := Color(UiKit.CREAM, 0.85 * alpha)
			var stroke := maxf(2.0, height * 0.030)
			var cx := width * 0.5
			var top := height * 0.16
			draw_circle(Vector2(cx, top), maxf(3.0, height * 0.055), cream)
			draw_line(Vector2(cx, top + height * 0.07), Vector2(cx, top + height * 0.38), cream, stroke, true)
			draw_line(Vector2(cx, top + height * 0.15), Vector2(cx - width * 0.22, top + height * 0.30), cream, stroke, true)
			draw_line(Vector2(cx, top + height * 0.15), Vector2(cx + width * 0.24, top + height * 0.22), cream, stroke, true)
			draw_line(Vector2(cx, top + height * 0.38), Vector2(cx - width * 0.17, top + height * 0.62), cream, stroke, true)
			draw_line(Vector2(cx, top + height * 0.38), Vector2(cx + width * 0.19, top + height * 0.62), cream, stroke, true)
			draw_line(Vector2(cx - width * 0.28, height * 0.88), Vector2(cx + width * 0.28, height * 0.88), Color(UiKit.INK, 0.5), 2.0, true)
		var font := get_theme_default_font()
		if font != null and universe_short.length() > 0:
			draw_string(font, Vector2(6.0, height - 6.0), universe_short, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(UiKit.CREAM, 0.7 * alpha))
		if locked:
			draw_rect(Rect2(Vector2.ZERO, size), Color(UiKit.INK, 0.55), true)
			var lock_center := Vector2(width * 0.5, height * 0.42)
			draw_rect(Rect2(lock_center - Vector2(10.0, 6.0), Vector2(20.0, 14.0)), Color(UiKit.GOLD, 0.9), false, 2.0)
			draw_arc(lock_center - Vector2(0.0, 6.0), 5.0, PI, TAU, 16, Color(UiKit.GOLD, 0.9), 2.0, true)
			if cost_text.length() > 0 and font != null:
				draw_string(font, Vector2(width * 0.5 - 34.0, height * 0.42 + 32.0), cost_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UiKit.GOLD)
		if pick_text.length() > 0:
			draw_rect(Rect2(Vector2(width - 44.0, 4.0), Vector2(40.0, 16.0)), pick_color, true)
			if font != null:
				draw_string(font, Vector2(width - 40.0, 16.0), pick_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UiKit.INK)
