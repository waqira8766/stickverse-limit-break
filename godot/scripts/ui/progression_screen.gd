extends UiScreen
## Progression — mastery roster, currency, form gallery, upgrade tree, challenges.
##
## Data seam: `UiService.progression_provider` (wired by W12). Expected shape:
##
## {
##   "currency": 1250,
##   "roster": [{
##     "id": "goku", "name": "GOKU", "universe": "DRAGON BALL",
##     "mastery": 7, "max_mastery": 100, "unlocked": true, "unlock_cost": 0,
##     "forms": [{ "name": "Super Saiyan", "short": "SSJ", "unlocked": true,
##                 "mastery_required": 8, "cost": 350, "aura": "#ffd54a" }],
##     "upgrades": [{ "id": "cooldown", "name": "COOLDOWN", "rank": 2,
##                    "max_rank": 5, "cost": 300, "can_purchase": true }],
##     "challenge": { "description": "Win 5 matches", "progress": 2,
##                    "target": 5, "reward": 100, "completed": false }
##   }],
##   "challenges": [{ "name": "...", "fighter": "GOKU", "progress": 1,
##                    "target": 3, "reward": 50, "completed": false }]
## }
##
## With no provider the screen renders a deterministic placeholder built from
## the roster repository, so the flow is testable before W12 lands. Purchases
## only emit intent signals (`UiService.upgrade_requested` / `form_unlock_requested`);
## nothing is mutated here.

var _selected_id := ""
var _pending_focus := ""
var _roster_grid: GridContainer = null
var _detail_title: Label = null
var _forms_title: Label = null
var _currency_label: Label = null
var _upgrade_box: VBoxContainer = null
var _forms_flow: HFlowContainer = null
var _challenge_box: VBoxContainer = null
var _challenges_flow: VBoxContainer = null


func build() -> void:
	set_heading("PROFILE / LIMIT BREAK", "PROGRESSION")
	set_footer_note("PURCHASES ARE COMMITTED BY THE PROGRESSION SERVICE · ESC RETURNS")
	add_footer_button("REFRESH", false, _on_refresh)
	add_footer_button("BACK", true, request_back)


func on_enter(_enter_params: Dictionary) -> void:
	_rebuild()


func on_revealed() -> void:
	visible = true
	_rebuild()
	call_deferred("focus_default")


func _on_refresh() -> void:
	_rebuild()
	toast("PROGRESSION DATA REFRESHED")


# --- data ------------------------------------------------------------------

func _provider_source() -> Dictionary:
	var provider: Dictionary = {}
	if ui != null:
		provider = ui.progression_provider
	if provider.is_empty():
		return _placeholder_provider()
	var merged := provider.duplicate(true)
	if not (merged.get("roster", []) is Array) or (merged.get("roster", []) as Array).is_empty():
		merged["roster"] = _placeholder_rows(false)
	if not merged.has("currency"):
		merged["currency"] = 500 if ui == null else ui.currency()
	return merged


func _placeholder_provider() -> Dictionary:
	var rows := _placeholder_rows(true)
	return {
		"currency": 500 if ui == null else ui.currency(),
		"roster": rows,
		"challenges": _placeholder_challenges(rows),
	}


func _placeholder_rows(with_unlock: bool) -> Array:
	var rows: Array = []
	var index := 0
	for entry in repo().all():
		var mastery := 1 + (index * 7) % 24
		var unlocked := true
		if with_unlock and ui != null:
			unlocked = ui.is_fighter_unlocked(entry.id)
		var forms: Array = []
		for form in entry.forms:
			if form is Dictionary:
				var form_dict: Dictionary = form
				var required := int(form_dict.get("unlockMastery", 8))
				forms.append({
					"name": str(form_dict.get("name", "FORM")),
					"short": str(form_dict.get("shortName", "FRM")),
					"unlocked": mastery >= required,
					"mastery_required": required,
					"cost": int(form_dict.get("cost", 350)),
					"aura": str(form_dict.get("aura", "#ffd54a")),
				})
		if forms.is_empty():
			forms = [
				{ "name": "LIMIT BREAK", "short": "LB", "unlocked": mastery >= 8, "mastery_required": 8, "cost": 300, "aura": "#ffcf5c" },
				{ "name": "AWAKENED", "short": "AWK", "unlocked": mastery >= 18, "mastery_required": 18, "cost": 600, "aura": "#e8541e" },
			]
		var upgrades: Array = []
		var node_index := 0
		for node in UiKit.UPGRADE_NODES:
			var max_rank := int(node.get("max_rank", 5))
			var rank := (index + node_index) % (max_rank + 1)
			upgrades.append({
				"id": str(node.get("id", "")),
				"name": str(node.get("name", "UPGRADE")),
				"rank": rank,
				"max_rank": max_rank,
				"cost": 220 + node_index * 60,
				"can_purchase": rank < max_rank,
			})
			node_index += 1
		var challenge := _normalize_challenge(entry.challenge, entry.display_name)
		rows.append({
			"id": entry.id,
			"name": entry.display_name,
			"universe": entry.universe_label(),
			"mastery": mastery,
			"max_mastery": 100,
			"unlocked": unlocked,
			"unlock_cost": entry.unlock_cost,
			"forms": forms,
			"upgrades": upgrades,
			"challenge": challenge,
			"color": entry.primary,
		})
		index += 1
	return rows


func _placeholder_challenges(rows: Array) -> Array:
	var out: Array = []
	var count := 0
	for row in rows:
		var row_dict: Dictionary = row
		var challenge: Dictionary = row_dict.get("challenge", {})
		out.append({
			"name": str(challenge.get("name", "CHALLENGE")),
			"fighter": str(row_dict.get("name", "")),
			"description": str(challenge.get("description", "")),
			"progress": int(challenge.get("progress", 0)),
			"target": int(challenge.get("target", 1)),
			"reward": int(challenge.get("reward", 0)),
			"completed": bool(challenge.get("completed", false)),
		})
		count += 1
		if count >= 6:
			break
	return out


func _normalize_challenge(source: Variant, fighter_name: String) -> Dictionary:
	var dict: Dictionary = {}
	if source is Dictionary:
		dict = source
	var target := int(dict.get("target", 5))
	if target <= 0:
		target = 5
	var progress := int(dict.get("progress", 0))
	return {
		"name": str(dict.get("name", "%s CHALLENGE" % fighter_name)).to_upper(),
		"description": str(dict.get("description", "Win %d matches as %s." % [target, fighter_name])),
		"progress": clampi(progress, 0, target),
		"target": target,
		"reward": int(dict.get("reward", dict.get("rewardCurrency", 100))),
		"completed": bool(dict.get("completed", progress >= target)),
	}


func _normalize_row(source: Dictionary) -> Dictionary:
	var fighter_id := str(source.get("id", ""))
	var entry := repo().by_id(fighter_id)
	var color := UiKit.GOLD
	var name_text := str(source.get("name", fighter_id.to_upper()))
	var universe_text := str(source.get("universe", "ROSTER"))
	if entry != null:
		color = entry.primary
		if not source.has("name"):
			name_text = entry.display_name
		if not source.has("universe"):
			universe_text = entry.universe_label()
	var forms: Array = []
	var raw_forms: Variant = source.get("forms", [])
	if raw_forms is Array:
		for form in raw_forms:
			if form is Dictionary:
				var form_dict: Dictionary = form
				forms.append({
					"name": str(form_dict.get("name", "FORM")),
					"short": str(form_dict.get("short", form_dict.get("shortName", "FRM"))),
					"unlocked": bool(form_dict.get("unlocked", false)),
					"mastery_required": int(form_dict.get("mastery_required", form_dict.get("unlockMastery", 0))),
					"cost": int(form_dict.get("cost", 0)),
					"aura": str(form_dict.get("aura", "#ffcf5c")),
				})
	var upgrades: Array = []
	var raw_upgrades: Variant = source.get("upgrades", [])
	if raw_upgrades is Array:
		for node in raw_upgrades:
			if node is Dictionary:
				var node_dict: Dictionary = node
				upgrades.append({
					"id": str(node_dict.get("id", "")),
					"name": str(node_dict.get("name", "UPGRADE")),
					"rank": int(node_dict.get("rank", 0)),
					"max_rank": int(node_dict.get("max_rank", 5)),
					"cost": int(node_dict.get("cost", node_dict.get("nextCost", 0))),
					"can_purchase": bool(node_dict.get("can_purchase", true)),
				})
	var mastery := int(source.get("mastery", 1))
	return {
		"id": fighter_id,
		"name": name_text,
		"universe": universe_text,
		"mastery": mastery,
		"max_mastery": maxi(1, int(source.get("max_mastery", 100))),
		"unlocked": bool(source.get("unlocked", true)),
		"unlock_cost": int(source.get("unlock_cost", 0)),
		"forms": forms,
		"upgrades": upgrades,
		"challenge": _normalize_challenge(source.get("challenge", {}), name_text),
		"color": color,
	}


func _rows_from(provider: Dictionary) -> Array:
	var rows: Array = []
	var source: Variant = provider.get("roster", [])
	if source is Array and not (source as Array).is_empty():
		for item in source:
			if item is Dictionary:
				rows.append(_normalize_row(item))
	if rows.is_empty():
		rows = _placeholder_rows(true)
	return rows


func _row_by_id(rows: Array, fighter_id: String) -> Dictionary:
	for row in rows:
		var row_dict: Dictionary = row
		if str(row_dict.get("id", "")) == fighter_id:
			return row_dict
	return {}


# --- render ----------------------------------------------------------------

func _rebuild() -> void:
	UiKit.clear(content)
	var provider := _provider_source()
	var rows := _rows_from(provider)
	var currency := int(provider.get("currency", 500 if ui == null else ui.currency()))
	if rows.is_empty():
		content.add_child(UiKit.body("No progression data available.", 13, UiKit.MUTED))
		return
	if _row_by_id(rows, _selected_id).is_empty():
		_selected_id = str((rows[0] as Dictionary).get("id", ""))
	var selected := _row_by_id(rows, _selected_id)

	var wallet := UiKit.panel(16, UiKit.GOLD, Color(UiKit.GOLD, 0.07))
	var wallet_row := UiKit.hbox(14)
	var wallet_copy := UiKit.vbox(2)
	wallet_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wallet_copy.add_child(UiKit.kicker("CREDITS", UiKit.GOLD))
	_currency_label = UiKit.display("%d CR" % currency, 40, UiKit.GOLD)
	wallet_copy.add_child(_currency_label)
	wallet_copy.add_child(UiKit.mono("Earned in battle · spent on fighters, forms and upgrades", 8, UiKit.MUTED))
	wallet_row.add_child(wallet_copy)
	var total_mastery := 0
	var unlocked_forms := 0
	for row in rows:
		var row_dict: Dictionary = row
		total_mastery += int(row_dict.get("mastery", 0))
		for form in row_dict.get("forms", []):
			if form is Dictionary and bool((form as Dictionary).get("unlocked", false)):
				unlocked_forms += 1
	var wallet_stats := UiKit.vbox(2)
	var total_label := UiKit.display(str(total_mastery), 26, UiKit.CREAM)
	total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet_stats.add_child(total_label)
	var total_caption := UiKit.mono("TOTAL MASTERY", 8, UiKit.MUTED)
	total_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet_stats.add_child(total_caption)
	var forms_label := UiKit.display(str(unlocked_forms), 26, UiKit.CREAM)
	forms_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet_stats.add_child(forms_label)
	var forms_caption := UiKit.mono("FORMS OWNED", 8, UiKit.MUTED)
	forms_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet_stats.add_child(forms_caption)
	wallet_row.add_child(wallet_stats)
	wallet.add_child(wallet_row)
	content.add_child(wallet)

	content.add_child(UiKit.kicker("ROSTER MASTERY", UiKit.GOLD))
	_roster_grid = GridContainer.new()
	_roster_grid.columns = 2
	_roster_grid.add_theme_constant_override("h_separation", 8)
	_roster_grid.add_theme_constant_override("v_separation", 6)
	content.add_child(_roster_grid)
	var roster_buttons: Array = []
	for row in rows:
		var row_dict: Dictionary = row
		var button := _make_roster_row(row_dict, currency)
		_roster_grid.add_child(button)
		roster_buttons.append(button)
	UiNav.grid(roster_buttons, _roster_grid.columns)

	content.add_child(UiKit.hsep())
	_detail_title = UiKit.display(str(selected.get("name", "")) + " · DOSSIER", 26, UiKit.CREAM)
	content.add_child(_detail_title)
	var selected_color := UiKit.hex("#ffcf5c", UiKit.GOLD)
	if selected.get("color") is Color:
		selected_color = selected["color"]
	var mastery_row := UiKit.hbox(10)
	var mastery_bar := UiKit.progress(float(selected.get("mastery", 0)) / float(maxi(1, int(selected.get("max_mastery", 100)))), selected_color, 8)
	mastery_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mastery_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mastery_row.add_child(mastery_bar)
	mastery_row.add_child(UiKit.mono("LV %d / %d" % [int(selected.get("mastery", 0)), int(selected.get("max_mastery", 100))], 9, UiKit.MUTED))
	content.add_child(mastery_row)

	content.add_child(UiKit.kicker("FORM GALLERY", UiKit.GOLD))
	_forms_title = UiKit.mono("", 9, UiKit.MUTED)
	content.add_child(_forms_title)
	_forms_flow = HFlowContainer.new()
	_forms_flow.add_theme_constant_override("h_separation", 8)
	_forms_flow.add_theme_constant_override("v_separation", 8)
	content.add_child(_forms_flow)
	_render_forms(selected, currency)

	content.add_child(UiKit.kicker("UPGRADE TREE · 6 NODES", UiKit.GOLD))
	_upgrade_box = UiKit.vbox(4)
	content.add_child(_upgrade_box)
	_render_upgrades(selected, currency)

	content.add_child(UiKit.kicker("CHALLENGES", UiKit.GOLD))
	_challenge_box = UiKit.vbox(4)
	content.add_child(_challenge_box)
	_render_challenge(selected)
	_challenges_flow = UiKit.vbox(4)
	content.add_child(_challenges_flow)
	_render_global_challenges(provider)

	_on_screen_resized()
	if _pending_focus != "":
		call_deferred("_focus_pending")


func _make_roster_row(row: Dictionary, currency: int) -> Button:
	var fighter_id := str(row.get("id", ""))
	var color := UiKit.GOLD
	if row.get("color") is Color:
		color = row["color"]
	var button := Button.new()
	button.custom_minimum_size = Vector2(300, 56)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_stylebox_override("normal", UiKit.box(UiKit.INK_SOFT, UiKit.LINE, 1, 5, 10, 7))
	button.add_theme_stylebox_override("hover", UiKit.box(UiKit.INK_RAISED, UiKit.GOLD, 1, 5, 10, 7))
	button.add_theme_stylebox_override("pressed", UiKit.box(UiKit.INK_RAISED, UiKit.GOLD, 1, 5, 10, 7))
	button.add_theme_stylebox_override("focus", UiKit.box(Color(0, 0, 0, 0), UiKit.GOLD, 2, 5, 0, 0))
	button.pressed.connect(_on_roster_pressed.bind(fighter_id))
	button.set_meta("fighter_id", fighter_id)

	var column := UiKit.vbox(2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 12.0
	column.offset_right = -10.0
	column.offset_top = 6.0
	column.offset_bottom = -6.0
	button.add_child(column)

	var top := UiKit.hbox(8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_label := UiKit.display(str(row.get("name", "")), 17, UiKit.GOLD if fighter_id == _selected_id else UiKit.CREAM)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_label)
	var tag_text := "LV %d" % int(row.get("mastery", 0))
	if not bool(row.get("unlocked", true)):
		tag_text = "LOCKED · %d CR" % int(row.get("unlock_cost", 0))
	var tag := UiKit.mono(tag_text, 8, UiKit.alpha(color, 0.9))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(tag)
	column.add_child(top)

	var bar := UiKit.progress(float(row.get("mastery", 0)) / float(maxi(1, int(row.get("max_mastery", 100)))), color, 4)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(bar)
	return button


func _render_forms(row: Dictionary, currency: int) -> void:
	if _forms_title == null or _forms_flow == null:
		return
	var forms: Array = row.get("forms", [])
	_forms_title.text = "%s · %d FORM%s" % [str(row.get("name", "")), forms.size(), "" if forms.size() == 1 else "S"]
	for index in range(forms.size()):
		var form: Dictionary = forms[index]
		var aura := UiKit.hex(str(form.get("aura", "#ffcf5c")), UiKit.GOLD)
		var unlocked := bool(form.get("unlocked", false))
		var cost := int(form.get("cost", 0))
		var status := "OWNED"
		var status_color := aura
		if not unlocked:
			status = "COST %d CR" % cost
			status_color = UiKit.EMBER if currency < cost else UiKit.GOLD
		var card := UiKit.panel(10, Color(aura, 0.5), Color(aura, 0.08))
		card.custom_minimum_size = Vector2(212, 0)
		var column := UiKit.vbox(2)
		var head := UiKit.hbox(6)
		head.add_child(UiKit.kicker(str(form.get("short", "FRM")), aura))
		var head_spacer := Control.new()
		head_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(head_spacer)
		head.add_child(UiKit.mono("MASTERY %d" % int(form.get("mastery_required", 0)), 7, UiKit.MUTED))
		column.add_child(head)
		var form_name := UiKit.display(str(form.get("name", "")), 17, UiKit.CREAM)
		form_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(form_name)
		var action := UiKit.button("UNLOCK" if not unlocked else "OWNED")
		action.add_theme_font_size_override("font_size", 9)
		action.custom_minimum_size = Vector2(0, 30)
		action.disabled = unlocked
		action.pressed.connect(_on_form_pressed.bind(str(row.get("id", "")), index))
		column.add_child(action)
		column.add_child(UiKit.mono(status, 8, status_color))
		card.add_child(column)
		_forms_flow.add_child(card)


func _render_upgrades(row: Dictionary, currency: int) -> void:
	if _upgrade_box == null:
		return
	var upgrades: Array = row.get("upgrades", [])
	if upgrades.is_empty():
		_upgrade_box.add_child(UiKit.body("No upgrade data for this fighter yet.", 10, UiKit.MUTED))
		return
	var fighter_id := str(row.get("id", ""))
	for node in upgrades:
		var node_dict: Dictionary = node
		var rank := int(node_dict.get("rank", 0))
		var max_rank := maxi(1, int(node_dict.get("max_rank", 5)))
		var cost := int(node_dict.get("cost", 0))
		var maxed := rank >= max_rank
		var can_purchase := bool(node_dict.get("can_purchase", true)) and not maxed
		var line := UiKit.hbox(10)
		var name_label := UiKit.mono(str(node_dict.get("name", "UPGRADE")), 9, UiKit.CREAM)
		name_label.custom_minimum_size = Vector2(150, 0)
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		line.add_child(name_label)
		var dots := UiKit.rank_dots(rank, max_rank, UiKit.GOLD)
		dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(dots)
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(spacer)
		line.add_child(UiKit.mono("MAX" if maxed else "%d CR" % cost, 8, UiKit.MUTED))
		var buy := UiKit.button("MAXED" if maxed else "RANK UP")
		buy.add_theme_font_size_override("font_size", 9)
		buy.custom_minimum_size = Vector2(96, 28)
		buy.disabled = maxed or not can_purchase
		buy.pressed.connect(_on_upgrade_pressed.bind(fighter_id, str(node_dict.get("id", ""))))
		line.add_child(buy)
		_upgrade_box.add_child(line)


func _render_challenge(row: Dictionary) -> void:
	if _challenge_box == null:
		return
	var challenge: Dictionary = row.get("challenge", {})
	if challenge.is_empty():
		_challenge_box.add_child(UiKit.body("No challenge assigned.", 10, UiKit.MUTED))
		return
	_challenge_box.add_child(_challenge_line(str(row.get("name", "")), challenge, UiKit.GOLD))


func _render_global_challenges(provider: Dictionary) -> void:
	if _challenges_flow == null:
		return
	var challenges: Array = []
	var source: Variant = provider.get("challenges", [])
	if source is Array:
		challenges = source
	if challenges.is_empty():
		challenges = _placeholder_challenges(_rows_from(provider))
	for item in challenges:
		if not (item is Dictionary):
			continue
		var challenge: Dictionary = item
		var fighter := str(challenge.get("fighter", "ROSTER"))
		var normalized := {
			"name": str(challenge.get("name", "CHALLENGE")),
			"description": str(challenge.get("description", "")),
			"progress": int(challenge.get("progress", 0)),
			"target": maxi(1, int(challenge.get("target", 1))),
			"reward": int(challenge.get("reward", 0)),
			"completed": bool(challenge.get("completed", false)),
		}
		_challenges_flow.add_child(_challenge_line(fighter, normalized, UiKit.LAVENDER))


func _challenge_line(prefix: String, challenge: Dictionary, color: Color) -> VBoxContainer:
	var column := UiKit.vbox(2)
	var head := UiKit.hbox(8)
	var name_label := UiKit.mono("%s · %s" % [prefix, str(challenge.get("name", "CHALLENGE"))], 9, UiKit.CREAM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	var progress := int(challenge.get("progress", 0))
	var target := maxi(1, int(challenge.get("target", 1)))
	var completed := bool(challenge.get("completed", false)) or progress >= target
	head.add_child(UiKit.mono("COMPLETE" if completed else "%d / %d" % [progress, target], 8, color))
	head.add_child(UiKit.mono("+%d CR" % int(challenge.get("reward", 0)), 8, UiKit.GOLD))
	column.add_child(head)
	column.add_child(UiKit.progress(float(progress) / float(target), color if not completed else UiKit.GOLD, 4))
	var description := str(challenge.get("description", ""))
	if description != "":
		column.add_child(UiKit.mono(description, 8, UiKit.alpha(UiKit.MUTED, 0.85)))
	return column


# --- interactions ----------------------------------------------------------

func _on_roster_pressed(fighter_id: String) -> void:
	if ui != null and not ui.is_fighter_unlocked(fighter_id):
		if ui.try_unlock(fighter_id):
			toast("FIGHTER UNLOCKED")
			_rebuild()
			return
		toast("NEED %d CR TO UNLOCK" % ui.unlock_cost(fighter_id))
		return
	_selected_id = fighter_id
	_pending_focus = fighter_id
	_rebuild()


func _on_form_pressed(fighter_id: String, form_index: int) -> void:
	if ui == null:
		return
	ui.request_form_unlock(fighter_id, form_index)
	toast("FORM UNLOCK REQUESTED")


func _on_upgrade_pressed(fighter_id: String, node_id: String) -> void:
	if ui == null:
		return
	ui.request_upgrade(fighter_id, node_id)
	toast("UPGRADE REQUESTED · %s" % node_id.to_upper())


func _focus_pending() -> void:
	_pending_focus = ""
	if _roster_grid == null:
		return
	for child in _roster_grid.get_children():
		var button := child as Button
		if button != null and str(button.get_meta("fighter_id", "")) == _selected_id:
			button.grab_focus()
			return


func on_screen_resized() -> void:
	if _roster_grid == null:
		return
	var columns := clampi(int((size.x - 80.0) / 320.0), 1, 3)
	_roster_grid.columns = columns
	var controls: Array = []
	for child in _roster_grid.get_children():
		controls.append(child)
	UiNav.grid(controls, columns)
