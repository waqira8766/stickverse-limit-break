extends UiScreen
## Settings — image quality, volume, touch surface, fullscreen and input remap.
##
## Every change is written through `UiSettingsStore` to `user://settings.cfg`
## immediately (no Apply button). Volume rows also nudge the matching audio bus
## when it exists, but the persisted values are the source of truth for W14.
##
## Remap capture listens on `_input` so it can intercept the next key / pad
## button before GUI navigation eats it. Esc cancels a capture.

const TOUCH_MODES := ["auto", "on", "off"]
const TOUCH_MODE_LABELS := ["AUTO", "ON", "OFF"]

var _syncing := false
var _capture: Dictionary = {}
var _remap_player := 0
var _remap_buttons: Dictionary = {}
var _remap_status: Label = null
var _player_buttons: Dictionary = {}
var _quality_buttons: Dictionary = {}
var _sliders: Dictionary = {}
var _slider_values: Dictionary = {}
var _toggles: Dictionary = {}
var _touch_mode_option: OptionButton = null
var _touch_sliders: Array = []
var _fullscreen_button: CheckButton = null


func build() -> void:
	set_heading("SYSTEM / CONFIG", "SETTINGS")
	content.add_child(UiKit.body("Changes apply on the spot and save to user://settings.cfg.", 13))

	content.add_child(_section("01", "IMAGE"))
	var quality_header := UiKit.hbox(8)
	quality_header.add_child(UiKit.mono("QUALITY PRESET", 9, UiKit.MUTED))
	content.add_child(quality_header)
	var quality_row := HFlowContainer.new()
	quality_row.add_theme_constant_override("h_separation", 8)
	quality_row.add_theme_constant_override("v_separation", 8)
	content.add_child(quality_row)
	for tier in UiKit.QUALITY_TIERS:
		var button := UiKit.button(str(tier))
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(112, 38)
		button.pressed.connect(_on_quality_pressed.bind(str(tier)))
		quality_row.add_child(button)
		_quality_buttons[str(tier)] = button
	content.add_child(UiKit.mono("LOW: SPEED · MEDIUM: BALANCE · HIGH: CINEMA · ULTRA: LIMIT", 8, UiKit.alpha(UiKit.MUTED, 0.8)))
	content.add_child(UiKit.gap(4))

	_fullscreen_button = _check_button("fullscreen", "FULLSCREEN", "Fill the display. Recommended in landscape.")
	content.add_child(_fullscreen_button)
	content.add_child(_check_button("reduce_motion", "REDUCE MOTION", "Calm wipes, shakes and HUD pulses."))
	content.add_child(_check_button("show_fps", "FPS COUNTER", "Show a live frame-rate readout in battle."))

	content.add_child(UiKit.hsep())
	content.add_child(_section("02", "AUDIO"))
	content.add_child(_slider_row("master_volume", "MASTER", 0.0, 1.0, 0.05))
	content.add_child(_slider_row("sfx_volume", "IMPACT SFX", 0.0, 1.0, 0.05))
	content.add_child(_slider_row("music_volume", "SCORE", 0.0, 1.0, 0.05))
	content.add_child(UiKit.mono("All audio is synthesized at runtime. The score adapts to match intensity.", 8, UiKit.alpha(UiKit.MUTED, 0.8)))

	content.add_child(UiKit.hsep())
	content.add_child(_section("03", "CONTROL SURFACE"))
	var touch_row := UiKit.hbox(10)
	var touch_label := UiKit.mono("TOUCH CONTROLS", 9, UiKit.MUTED)
	touch_label.custom_minimum_size = Vector2(140, 0)
	touch_row.add_child(touch_label)
	_touch_mode_option = OptionButton.new()
	_touch_mode_option.custom_minimum_size = Vector2(150, 36)
	for label in TOUCH_MODE_LABELS:
		_touch_mode_option.add_item(label)
	_touch_mode_option.item_selected.connect(_on_touch_mode_selected)
	touch_row.add_child(_touch_mode_option)
	var touch_spacer := Control.new()
	touch_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	touch_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	touch_row.add_child(touch_spacer)
	content.add_child(touch_row)
	_touch_sliders.append(_slider_row("touch_scale", "TOUCH SCALE", 0.8, 1.3, 0.05))
	_touch_sliders.append(_slider_row("touch_opacity", "TOUCH OPACITY", 0.35, 1.0, 0.05))
	_touch_sliders.append(_slider_row("touch_deadzone", "STICK DEADZONE", 0.05, 0.35, 0.01))
	for row in _touch_sliders:
		content.add_child(row)
	content.add_child(_check_button("left_handed", "LEFT-HANDED LAYOUT", "Mirror stick and action cluster."))

	content.add_child(UiKit.hsep())
	content.add_child(_section("04", "INPUT REMAP"))
	var player_row := HFlowContainer.new()
	player_row.add_theme_constant_override("h_separation", 8)
	player_row.add_theme_constant_override("v_separation", 8)
	content.add_child(player_row)
	for slot in [0, 1]:
		var button := UiKit.button("P1" if slot == 0 else "P2")
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(72, 34)
		button.pressed.connect(_on_player_pressed.bind(slot))
		player_row.add_child(button)
		_player_buttons[slot] = button
	_remap_status = UiKit.mono("", 9, UiKit.GOLD)
	player_row.add_child(_remap_status)

	var remap_grid := GridContainer.new()
	remap_grid.columns = 3
	remap_grid.add_theme_constant_override("h_separation", 10)
	remap_grid.add_theme_constant_override("v_separation", 4)
	content.add_child(remap_grid)
	for action in UiSettingsStore.ACTIONS:
		var action_id := str(action.get("id", ""))
		var name_label := UiKit.mono(str(action.get("label", action_id)), 8, UiKit.MUTED)
		name_label.custom_minimum_size = Vector2(104, 0)
		remap_grid.add_child(name_label)
		var key_button := UiKit.button("—")
		key_button.custom_minimum_size = Vector2(96, 32)
		key_button.add_theme_font_size_override("font_size", 10)
		key_button.pressed.connect(_begin_capture.bind(action_id, "key"))
		remap_grid.add_child(key_button)
		var pad_button := UiKit.button("—")
		pad_button.custom_minimum_size = Vector2(88, 32)
		pad_button.add_theme_font_size_override("font_size", 10)
		pad_button.pressed.connect(_begin_capture.bind(action_id, "pad"))
		remap_grid.add_child(pad_button)
		_remap_buttons[action_id] = { "key": key_button, "pad": pad_button }
	content.add_child(UiKit.mono("Select a binding, then press a key or pad button. Esc cancels.", 8, UiKit.alpha(UiKit.MUTED, 0.8)))

	set_footer_note("CHANGES AUTO-SAVE · BINDINGS ARE SHARED WITH THE INPUT LAYER")
	add_footer_button("RESET DEFAULTS", false, _on_reset)
	add_footer_button("BACK", true, request_back)


func _section(index: String, title: String) -> HBoxContainer:
	var row := UiKit.hbox(8)
	row.add_child(UiKit.kicker(index, UiKit.EMBER))
	row.add_child(UiKit.display(title, 22))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	return row


func _check_button(key: String, label: String, help: String) -> CheckButton:
	var button := CheckButton.new()
	button.text = label
	button.tooltip_text = help
	button.add_theme_color_override("font_color", UiKit.CREAM)
	button.add_theme_color_override("font_hover_color", UiKit.GOLD)
	button.toggled.connect(_on_toggle.bind(key))
	_toggles[key] = button
	return button


func _slider_row(key: String, label: String, min_value: float, max_value: float, step: float) -> HBoxContainer:
	var row := UiKit.hbox(10)
	var name_label := UiKit.mono(label, 9, UiKit.MUTED)
	name_label.custom_minimum_size = Vector2(132, 0)
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(name_label)

	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(_on_slider_changed.bind(key))
	row.add_child(slider)
	_sliders[key] = slider

	var value_label := UiKit.mono("", 10, UiKit.GOLD)
	value_label.custom_minimum_size = Vector2(56, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(value_label)
	_slider_values[key] = value_label
	return row


# --- refresh ---------------------------------------------------------------

func on_enter(_enter_params: Dictionary) -> void:
	_refresh_controls()
	_refresh_remap()


func _refresh_controls() -> void:
	_syncing = true
	var store := settings_store()
	var quality := str(store.get_value("quality", "medium"))
	for quality_id in _quality_buttons.keys():
		var button: Button = _quality_buttons[quality_id]
		button.button_pressed = str(quality_id) == quality
	for key in _sliders.keys():
		var slider: HSlider = _sliders[str(key)]
		var value := float(store.get_value(str(key), slider.value))
		slider.set_value_no_signal(value)
		var label: Label = _slider_values[str(key)]
		label.text = _format_value(str(key), value)
	for key in _toggles.keys():
		var toggle: CheckButton = _toggles[str(key)]
		toggle.set_pressed_no_signal(bool(store.get_value(str(key), false)))
	var touch_mode := str(store.get_value("touch_controls", "auto"))
	_touch_mode_option.select(maxi(0, TOUCH_MODES.find(touch_mode)))
	_refresh_touch_state(touch_mode)
	_syncing = false


func _refresh_touch_state(touch_mode: String) -> void:
	for row in _touch_sliders:
		var slider_rows := row as HBoxContainer
		if slider_rows == null:
			continue
		for child in slider_rows.get_children():
			var slider := child as HSlider
			if slider != null:
				slider.editable = touch_mode != "off"
		slider_rows.modulate.a = 0.45 if touch_mode == "off" else 1.0


func _refresh_remap() -> void:
	var store := settings_store()
	for slot in _player_buttons.keys():
		var button: Button = _player_buttons[slot]
		button.button_pressed = int(slot) == _remap_player
	for action in UiSettingsStore.ACTIONS:
		var action_id := str(action.get("id", ""))
		var refs: Dictionary = _remap_buttons.get(action_id, {})
		if refs.is_empty():
			continue
		var key_button: Button = refs["key"]
		var pad_button: Button = refs["pad"]
		var key_code := store.get_key(_remap_player, action_id)
		var pad_code := store.get_pad(_remap_player, action_id)
		key_button.text = UiSettingsStore.key_text(key_code)
		pad_button.text = UiSettingsStore.pad_text(pad_code)
		var capturing := str(_capture.get("action", "")) == action_id
		if capturing:
			var source := str(_capture.get("source", "key"))
			if source == "key":
				key_button.text = "PRESS…"
			else:
				pad_button.text = "PRESS…"
	if _remap_status != null:
		_remap_status.text = "PRESS A KEY OR ESC TO CANCEL" if not _capture.is_empty() else "PLAYER %d" % (_remap_player + 1)

# --- handlers --------------------------------------------------------------

func _on_quality_pressed(tier: String) -> void:
	if _syncing:
		return
	settings_store().set_value("quality", tier)
	for quality_id in _quality_buttons.keys():
		var button: Button = _quality_buttons[quality_id]
		button.button_pressed = str(quality_id) == tier


func _on_slider_changed(value: float, key: String) -> void:
	if _syncing:
		return
	settings_store().set_value(key, value)
	var label: Label = _slider_values.get(key, null)
	if label != null:
		label.text = _format_value(key, value)
	if key in ["master_volume", "sfx_volume", "music_volume"]:
		_apply_volume(key, value)


func _on_toggle(pressed: bool, key: String) -> void:
	if _syncing:
		return
	settings_store().set_value(key, pressed)
	if key == "fullscreen":
		_apply_fullscreen(pressed)


func _on_touch_mode_selected(index: int) -> void:
	if _syncing:
		return
	var mode := TOUCH_MODES[clampi(index, 0, TOUCH_MODES.size() - 1)]
	settings_store().set_value("touch_controls", mode)
	_refresh_touch_state(mode)


func _on_player_pressed(slot: int) -> void:
	_remap_player = clampi(slot, 0, 1)
	_capture = {}
	_refresh_remap()


func _begin_capture(action_id: String, source: String) -> void:
	_capture = { "action": action_id, "source": source }
	_refresh_remap()


func _on_reset() -> void:
	settings_store().reset_defaults()
	_capture = {}
	_refresh_controls()
	_refresh_remap()
	_apply_fullscreen(bool(settings_store().get_value("fullscreen", false)))
	toast("SETTINGS RESTORED TO DEFAULTS")


# --- input capture ---------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _capture.is_empty() or not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		_capture = {}
		_refresh_remap()
		get_viewport().set_input_as_handled()
		return
	var binding := UiSettingsStore.event_to_binding(event)
	if binding.is_empty():
		return
	var source := str(binding.get("source", "key"))
	var expected := str(_capture.get("source", "key"))
	if source != expected:
		return
	settings_store().set_binding(_remap_player, str(_capture.get("action", "")), source, int(binding.get("code", -1)))
	_capture = {}
	_refresh_remap()
	if ui != null:
		ui.notify_bindings_changed()
	toast("BINDING UPDATED")
	get_viewport().set_input_as_handled()


# --- helpers ---------------------------------------------------------------

func _format_value(key: String, value: float) -> String:
	if key in ["master_volume", "sfx_volume", "music_volume"]:
		return "%d%%" % int(round(value * 100.0))
	if key == "touch_deadzone":
		return "%.2f" % value
	return "%.2f" % value


func _apply_volume(key: String, value: float) -> void:
	var bus_name := "Master"
	if key == "sfx_volume":
		bus_name = "SFX"
	elif key == "music_volume":
		bus_name = "Music"
	var bus_index := AudioServer.get_bus_index(bus_name)
	if bus_index < 0:
		return
	AudioServer.set_bus_mute(bus_index, value <= 0.001)
	AudioServer.set_bus_volume_db(bus_index, linear_to_db(maxf(value, 0.001)))


func _apply_fullscreen(enabled: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED
	)
