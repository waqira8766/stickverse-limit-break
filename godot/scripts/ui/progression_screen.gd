extends UiScreen
## Progression — mastery feed, currency, forms, upgrades, challenges.
##
## View-model seam: the UiService `progression_provider` Dictionary. The
## ProgressionModel script is loaded dynamically (never a parse-time
## dependency) and probed with `can_instantiate()`; when it is missing or
## broken the screen degrades to roster-repository placeholders so it stays
## usable and headless-safe. Purchase intents go out through the UiService
## request seams (`request_form_unlock`, `request_upgrade`) — this screen
## never writes progression state itself.

const MODEL_PATH := "res://scripts/ui_ext/progression_model.gd"
const REWARDS_PATH := "res://scripts/progression/rewards.gd"

var _model: RefCounted = null
var _model_checked := false
var _fighter_id := "goku"
var _strip: HFlowContainer = null
var _detail_box: VBoxContainer = null
var _fighter_buttons: Array[Button] = []
var _strip_group := ButtonGroup.new()


func backdrop_color() -> Color:
	# Transparent: `_draw()` paints the ink backdrop itself.
	return Color(0, 0, 0, 0)


func build() -> void:
	set_heading("CAREER", "PROGRESSION")
	set_footer_note("MASTERY RANKS GATE FORMS AND UPGRADES FOR EVERY FIGHTER.")
	content.add_child(UiKit.kicker("ROSTER MASTERY"))
	_strip = HFlowContainer.new()
	_strip.add_theme_constant_override("h_separation", 6)
	_strip.add_theme_constant_override("v_separation", 6)
	content.add_child(_strip)
	content.add_child(UiKit.gap(6))
	_detail_box = UiKit.vbox(10)
	content.add_child(_detail_box)


func on_enter(enter_params: Dictionary) -> void:
	_ensure_model()
	_fighter_id = str(enter_params.get("fighter_id", match_config().get("p1", "goku")))
	_refresh_all()
	queue_redraw()


func on_screen_resized() -> void:
	queue_redraw()


# --- model resolution ------------------------------------------------------

func _ensure_model() -> void:
	if _model_checked:
		return
	_model_checked = true
	if not ResourceLoader.exists(MODEL_PATH):
		return
	var script_value: Variant = load(MODEL_PATH)
	if not (script_value is Script):
		return
	var script := script_value as Script
	if not script.can_instantiate():
		# Broken or abstract view-model: degrade to placeholders instead of
		# inheriting its parse failure into this screen.
		return
	var instance_value: Variant = script.new()
	if instance_value is RefCounted:
		_model = instance_value


func _attach_sources() -> void:
	if _model == null:
		return
	var provider := progression()
	var model_value: Variant = provider.get("model", null)
	if model_value is RefCounted and _has_method(model_value, "roster_mastery"):
		# The provider handed a ready view-model: use it as-is.
		_model = model_value
		return
	# Plain profile Dictionaries crash the live rewards module (it expects a
	# PlayerProfile object), so only real objects attach while it ships.
	var rewards_live := ResourceLoader.exists(REWARDS_PATH)
	var store_value: Variant = provider.get("store", null)
	if store_value is Object or (store_value != null and not rewards_live):
		_model.call("attach_store", store_value)
	var profile_value: Variant = provider.get("profile", null)
	if profile_value is Object or (profile_value != null and not rewards_live):
		_model.call("attach_profile", profile_value)


func _has_method(target: Variant, method_name: String) -> bool:
	if target is Object:
		var object := target as Object
		return object.has_method(method_name)
	return false


# --- refresh ----------------------------------------------------------------

func _refresh_all() -> void:
	_attach_sources()
	_refresh_strip()
	_refresh_detail()
	set_header_info(_currency_text())


func _currency_text() -> String:
	var amount := 0
	if _model != null and _model.has_method("currency_view"):
		var view_value: Variant = _model.call("currency_view")
		if view_value is Dictionary:
			var view: Dictionary = view_value
			amount = int(view.get("amount", 0))
	if amount == 0 and ui != null:
		amount = ui.currency()
	return "%s CR" % _format(amount)


func _mastery_rows() -> Array:
	var rows: Array = []
	if _model != null and _model.has_method("roster_mastery"):
		var value: Variant = _model.call("roster_mastery")
		if value is Array:
			rows = value
	if not rows.is_empty():
		return rows
	# Degrade: the roster repository still knows all 25 fighters.
	for fighter in repo().all():
		rows.append({
			"id": str(fighter.id),
			"name": str(fighter.display_name),
			"level": 0,
			"xp": 0,
			"xp_to_next": 0,
			"rank_title": "UNRANKED",
			"bar_ratio": 0.0,
			"unlocked_forms": 0,
			"total_forms": fighter.forms.size(),
			"placeholder": true,
		})
	return rows


func _selected_mastery_row() -> Dictionary:
	for row in _mastery_rows():
		var entry: Dictionary = row if row is Dictionary else {}
		if str(entry.get("id", "")) == _fighter_id:
			return entry
	var fallback_entry := repo().by_id(_fighter_id)
	var fallback_name := _fighter_id.to_upper()
	if fallback_entry != null:
		fallback_name = fallback_entry.display_name
	return {
		"id": _fighter_id,
		"name": fallback_name,
		"level": 0,
		"xp": 0,
		"xp_to_next": 0,
		"rank_title": "UNRANKED",
		"bar_ratio": 0.0,
		"unlocked_forms": 0,
		"total_forms": 0,
		"placeholder": true,
	}


func _refresh_strip() -> void:
	UiKit.clear(_strip)
	_fighter_buttons.clear()
	var rows := _mastery_rows()
	for row in rows:
		var entry: Dictionary = row if row is Dictionary else {}
		var id := str(entry.get("id", ""))
		var button := UiKit.button(str(entry.get("name", id)))
		button.custom_minimum_size = Vector2(96, 34)
		button.add_theme_font_size_override("font_size", 10)
		button.toggle_mode = true
		button.button_group = _strip_group
		button.set_pressed_no_signal(id == _fighter_id)
		button.pressed.connect(_on_fighter_pressed.bind(id))
		_strip.add_child(button)
		_fighter_buttons.append(button)
	if rows.is_empty():
		_strip.add_child(UiKit.mono("PROGRESSION FEED PENDING", 10, UiKit.MUTED))


func _refresh_detail() -> void:
	UiKit.clear(_detail_box)
	var row := _selected_mastery_row()
	var head := UiKit.panel(14, UiKit.GOLD)
	var head_box := UiKit.vbox(4)
	head_box.add_child(UiKit.display(str(row.get("name", _fighter_id)), 24))
	head_box.add_child(UiKit.mono("%s · LV %d" % [str(row.get("rank_title", "UNRANKED")), int(row.get("level", 0))], 10, UiKit.GOLD))
	head_box.add_child(UiKit.progress(clampf(float(row.get("bar_ratio", 0.0)), 0.0, 1.0)))
	head_box.add_child(UiKit.mono("%s XP · %s TO NEXT" % [_format(int(row.get("xp", 0))), _format(int(row.get("xp_to_next", 0)))], 9, UiKit.MUTED))
	head.add_child(head_box)
	_detail_box.add_child(head)
	_detail_box.add_child(UiKit.gap(2))
	_render_forms()
	_detail_box.add_child(UiKit.hsep())
	_render_upgrades()
	_detail_box.add_child(UiKit.hsep())
	_render_challenges()


func _render_forms() -> void:
	_detail_box.add_child(UiKit.kicker("FORM GALLERY"))
	var forms := _form_gallery()
	if forms.is_empty():
		_detail_box.add_child(UiKit.mono("FORM DATA PENDING — MODULE OR FIGHTER SPECS MISSING.", 9, UiKit.MUTED))
		return
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	var index := 0
	for form_entry in forms:
		var form: Dictionary = form_entry if form_entry is Dictionary else {}
		var aura := UiKit.hex(str(form.get("aura", "#ffcf5c")))
		var short_name := str(form.get("short_name", str(form.get("name", "FORM"))))
		var state := "M%d" % int(form.get("unlock_mastery", 0))
		if not bool(form.get("placeholder", false)):
			if bool(form.get("unlocked", false)):
				state = "UNLOCKED"
			elif bool(form.get("ready", false)) or bool(form.get("purchasable", false)):
				state = "READY · %d CR" % int(form.get("cost", 0))
			else:
				state = "MASTERY %d" % int(form.get("unlock_mastery", 0))
		var chip := UiKit.button("%s · %s" % [short_name, state])
		chip.add_theme_font_size_override("font_size", 9)
		chip.custom_minimum_size = Vector2(0, 32)
		chip.add_theme_color_override("font_color", aura)
		if bool(form.get("placeholder", false)):
			chip.disabled = true
		else:
			chip.pressed.connect(_on_form_pressed.bind(index))
		flow.add_child(chip)
		index += 1
	_detail_box.add_child(flow)


func _form_gallery() -> Array:
	if _model != null and _model.has_method("form_gallery"):
		var value: Variant = _model.call("form_gallery", _fighter_id)
		if value is Array and not (value as Array).is_empty():
			return value
	# Degrade: repository forms (fighter JSON) as stateless placeholders.
	var out: Array = []
	var entry := repo().by_id(_fighter_id)
	if entry == null:
		return out
	for raw in entry.forms:
		var form: Dictionary = raw if raw is Dictionary else {}
		out.append({
			"name": str(form.get("name", "")),
			"short_name": str(form.get("shortName", form.get("short_name", ""))),
			"unlock_mastery": int(form.get("unlockMastery", form.get("unlock_mastery", 0))),
			"aura": str(form.get("aura", "#ffcf5c")),
			"placeholder": true,
		})
	return out


func _render_upgrades() -> void:
	_detail_box.add_child(UiKit.kicker("UPGRADE TREE"))
	var nodes := _upgrade_nodes()
	if nodes.is_empty():
		_detail_box.add_child(UiKit.mono("UPGRADE TREE PENDING.", 9, UiKit.MUTED))
		return
	for node_entry in nodes:
		var node: Dictionary = node_entry if node_entry is Dictionary else {}
		var row := UiKit.hbox(10)
		var label_box := UiKit.vbox(2)
		label_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label_box.add_child(UiKit.mono(str(node.get("label", str(node.get("node_id", "")))), 10, UiKit.CREAM))
		label_box.add_child(UiKit.mono(str(node.get("effect_text", "")), 8, UiKit.MUTED))
		row.add_child(label_box)
		var dots := UiKit.rank_dots(int(node.get("rank", 0)), int(node.get("max_rank", 5)), UiKit.GOLD)
		dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dots)
		var buy := UiKit.button("BUY · %d" % int(node.get("cost", 0)))
		buy.custom_minimum_size = Vector2(104, 32)
		buy.add_theme_font_size_override("font_size", 9)
		buy.tooltip_text = "MASTERY %d · %d CR" % [int(node.get("mastery_required", 0)), int(node.get("cost", 0))]
		if bool(node.get("placeholder", false)) or not bool(node.get("purchasable", false)):
			buy.disabled = true
		else:
			buy.pressed.connect(_on_upgrade_pressed.bind(str(node.get("node_id", ""))))
		row.add_child(buy)
		_detail_box.add_child(row)


func _upgrade_nodes() -> Array:
	if _model != null and _model.has_method("upgrade_tree"):
		var value: Variant = _model.call("upgrade_tree", _fighter_id)
		if value is Array and not (value as Array).is_empty():
			return value
	var out: Array = []
	for node in UiKit.UPGRADE_NODES:
		var kit_node: Dictionary = node
		out.append({
			"node_id": str(kit_node.get("id", "")),
			"label": str(kit_node.get("name", "")),
			"effect_text": "PROGRESSION MODULE PENDING",
			"rank": 0,
			"max_rank": int(kit_node.get("max_rank", 5)),
			"mastery_required": 0,
			"cost": 0,
			"purchasable": false,
			"placeholder": true,
		})
	return out


func _render_challenges() -> void:
	_detail_box.add_child(UiKit.kicker("CHALLENGES"))
	var challenges := _challenges()
	if challenges.is_empty():
		# Degrade: the fighter spec challenge from the roster repository.
		var entry := repo().by_id(_fighter_id)
		if entry != null and not entry.challenge.is_empty():
			var spec: Dictionary = entry.challenge
			challenges = [{
				"name": "CHALLENGE",
				"description": str(spec.get("description", "")),
				"progress": 0,
				"target": int(spec.get("target", 1)),
				"complete": false,
				"reward_text": "+%d CR · +%d XP" % [int(spec.get("rewardCurrency", spec.get("reward_currency", 0))), int(spec.get("rewardXp", spec.get("reward_xp", 0)))],
				"placeholder": true,
			}]
	if challenges.is_empty():
		_detail_box.add_child(UiKit.mono("CHALLENGE DATA PENDING.", 9, UiKit.MUTED))
		return
	for challenge_entry in challenges:
		var challenge: Dictionary = challenge_entry if challenge_entry is Dictionary else {}
		var box := UiKit.panel(12, UiKit.LINE)
		var column := UiKit.vbox(4)
		var head := UiKit.hbox(8)
		var name_label := UiKit.mono(str(challenge.get("name", "CHALLENGE")), 10, UiKit.GOLD)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(name_label)
		if bool(challenge.get("complete", false)):
			head.add_child(UiKit.badge("COMPLETE", UiKit.GOLD))
		column.add_child(head)
		column.add_child(UiKit.body(str(challenge.get("description", "")), 9))
		var progress_row := UiKit.hbox(8)
		var target := maxi(1, int(challenge.get("target", 1)))
		var progress := clampi(int(challenge.get("progress", 0)), 0, target)
		progress_row.add_child(UiKit.progress(float(progress) / float(target), UiKit.EMBER, 5))
		progress_row.add_child(UiKit.mono("%d / %d" % [progress, target], 9, UiKit.MUTED))
		column.add_child(progress_row)
		column.add_child(UiKit.mono(str(challenge.get("reward_text", "")), 8, UiKit.MUTED))
		box.add_child(column)
		_detail_box.add_child(box)


func _challenges() -> Array:
	if _model != null and _model.has_method("challenges"):
		var value: Variant = _model.call("challenges", _fighter_id)
		if value is Array:
			return value
	return []


# --- actions ----------------------------------------------------------------

func _on_fighter_pressed(fighter_id: String) -> void:
	_fighter_id = fighter_id
	_refresh_strip()
	_refresh_detail()


func _on_form_pressed(form_index: int) -> void:
	if ui == null:
		toast("UI SERVICE UNAVAILABLE")
		return
	ui.request_form_unlock(_fighter_id, form_index)
	toast("FORM UNLOCK REQUESTED — %s" % _fighter_id.to_upper())


func _on_upgrade_pressed(node_id: String) -> void:
	if ui == null:
		toast("UI SERVICE UNAVAILABLE")
		return
	ui.request_upgrade(_fighter_id, node_id)
	toast("UPGRADE REQUESTED — %s" % node_id.to_upper())


func _format(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	for index in range(digits.length() - 1, -1, -1):
		out = digits[index] + out
		var from_right := digits.length() - index
		if from_right % 3 == 0 and index > 0:
			out = "," + out
	return out


# --- procedural backdrop ----------------------------------------------------

func _draw() -> void:
	var width := size.x
	var height := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.INK, true)
	draw_line(Vector2(0, 2.0), Vector2(width, 2.0), UiKit.GOLD, 2.0, true)
	var dot_color := Color(UiKit.GOLD, 0.07)
	var step := 20.0
	for col in range(int(width / step) + 1):
		var point := Vector2(col * step, height - 10.0)
		draw_circle(point, 1.2, dot_color)
