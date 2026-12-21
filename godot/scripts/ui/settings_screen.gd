extends UiScreen
## Settings — quality preset, audio mix, touch layout, display and input remap.
##
## Everything reads and writes the UiSettingsStore (persisted to
## user://settings.cfg) and flows out through the UiService `settings_changed`
## seam; the host applies presentation/audio. The remap overlay loads the
## existing RemapPanel scene when it ships and degrades to a toast when it
## does not.

const REMAP_SCENE := "res://scenes/ui_ext/remap_panel.tscn"

var _quality_buttons: Array[Button] = []
var _touch_buttons: Array[Button] = []
var _volume_sliders: Dictionary = {}
var _volume_labels: Dictionary = {}
var _check_buttons: Dictionary = {}
var _remap_overlay: Control = null


func backdrop_color() -> Color:
	# Transparent: `_draw()` paints the ink backdrop itself.
	return Color(0, 0, 0, 0)


func build() -> void:
	set_heading("SYSTEM", "SETTINGS")
	set_footer_note("CHANGES APPLY IMMEDIATELY AND SAVE TO USER://SETTINGS.CFG")
	content.add_child(UiKit.kicker("QUALITY PRESET"))
	content.add_child(UiKit.mono("PRESETS ONLY CHANGE PRESENTATION — NEVER COMBAT.", 9, UiKit.MUTED))
	content.add_child(UiKit.gap(4))
	content.add_child(_option_row(UiKit.QUALITY_TIERS, "quality", _quality_buttons))
	content.add_child(UiKit.gap(10))

	content.add_child(UiKit.hsep())
	content.add_child(UiKit.kicker("AUDIO"))
	content.add_child(UiKit.gap(4))
	_volume_row("master_volume", "MASTER")
	_volume_row("sfx_volume", "SFX")
	_volume_row("music_volume", "MUSIC")
	content.add_child(UiKit.gap(10))

	content.add_child(UiKit.hsep())
	content.add_child(UiKit.kicker("TOUCH CONTROLS"))
	content.add_child(UiKit.gap(4))
	var touch_options: Array = ["auto", "on", "off"]
	content.add_child(_option_row(touch_options, "touch_controls", _touch_buttons))
	content.add_child(UiKit.gap(4))
	_volume_row("touch_scale", "TOUCH SCALE", 1.0, 0.8, 1.3, 0.05)
	_volume_row("touch_opacity", "TOUCH OPACITY", 0.9, 0.35, 1.0, 0.05)
	_volume_row("touch_deadzone", "STICK DEADZONE", 0.14, 0.05, 0.35, 0.01)
	_check_row("left_handed", "LEFT-HANDED TOUCH LAYOUT")
	content.add_child(UiKit.gap(10))

	content.add_child(UiKit.hsep())
	content.add_child(UiKit.kicker("DISPLAY"))
	content.add_child(UiKit.gap(4))
	_check_row("fullscreen", "FULLSCREEN")
	_check_row("show_fps", "SHOW FPS OVERLAY")
	_check_row("reduce_motion", "REDUCE MOTION")
	content.add_child(UiKit.gap(10))

	content.add_child(UiKit.hsep())
	content.add_child(UiKit.kicker("CONTROLS"))
	content.add_child(UiKit.gap(4))
	var remap_row := UiKit.hbox(12)
	var remap_button := UiKit.button("OPEN INPUT REMAP")
	remap_button.custom_minimum_size = Vector2(220, 40)
	remap_button.pressed.connect(_on_remap_pressed)
	remap_row.add_child(remap_button)
	remap_row.add_child(UiKit.mono("REBIND KEYS AND PAD BUTTONS FOR BOTH PLAYERS.", 9, UiKit.MUTED))
	content.add_child(remap_row)
	add_footer_button("RESET DEFAULTS", false, _on_reset_pressed)


func on_enter(_enter_params: Dictionary) -> void:
	_sync_controls()
	queue_redraw()


func on_screen_resized() -> void:
	queue_redraw()


# --- rows -------------------------------------------------------------------

func _option_row(options: Array, key: String, sink: Array[Button]) -> Control:
	var row := UiKit.hbox(8)
	var group := ButtonGroup.new()
	for entry in options:
		var option_id := str(entry)
		var button := UiKit.button(option_id)
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(110, 38)
		button.set_meta("id", option_id)
		button.toggled.connect(_on_option_toggled.bind(button, key))
		row.add_child(button)
		sink.append(button)
	return row


func _volume_row(key: String, label_text: String, default_value: float = 0.8, min_value: float = 0.0, max_value: float = 1.0, step: float = 0.05) -> void:
	var row := UiKit.hbox(10)
	var name_label := UiKit.mono(label_text, 10, UiKit.CREAM)
	name_label.custom_minimum_size = Vector2(120, 0)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_label)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = Vector2(0, 24)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value = float(settings_store().get_value(key, default_value))
	slider.value_changed.connect(_on_volume_changed.bind(key))
	slider.drag_ended.connect(_on_volume_drag_ended)
	row.add_child(slider)
	var value_label := UiKit.mono(_label_for(key, float(slider.value)), 10, UiKit.GOLD)
	value_label.custom_minimum_size = Vector2(52, 0)
	value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	_volume_sliders[key] = slider
	_volume_labels[key] = value_label
	content.add_child(row)


## Volume-style rows double for the touch surface controls; the readout differs.
func _label_for(key: String, value: float) -> String:
	if key == "touch_deadzone":
		return "%.2f" % value
	if key == "touch_scale":
		return "%.2fx" % value
	return "%d%%" % int(round(value * 100.0))


func _check_row(key: String, label_text: String) -> void:
	var row := UiKit.hbox(10)
	var check := CheckButton.new()
	check.text = label_text
	check.custom_minimum_size = Vector2(240, 34)
	check.set_meta("id", key)
	check.button_pressed = bool(settings_store().get_value(key, false))
	check.toggled.connect(_on_check_toggled.bind(key))
	row.add_child(check)
	_check_buttons[key] = check
	content.add_child(row)


# --- state ------------------------------------------------------------------

func _sync_controls() -> void:
	var quality := str(settings_store().get_value("quality", "medium"))
	for button in _quality_buttons:
		button.set_pressed_no_signal(str(button.get_meta("id", "")) == quality)
	var touch_mode := str(settings_store().get_value("touch_controls", "auto"))
	for button in _touch_buttons:
		button.set_pressed_no_signal(str(button.get_meta("id", "")) == touch_mode)
	for key in _volume_sliders.keys():
		var slider: HSlider = _volume_sliders[key]
		slider.set_value_no_signal(float(settings_store().get_value(str(key), 0.8)))
		var label: Label = _volume_labels[key]
		label.text = _label_for(str(key), float(slider.value))
	_sync_touch_editability(touch_mode)
	for key in _check_buttons.keys():
		var check: CheckButton = _check_buttons[key]
		check.set_pressed_no_signal(bool(settings_store().get_value(str(key), false)))


func _sync_touch_editability(touch_mode: String) -> void:
	for key in _volume_sliders.keys():
		if not str(key).begins_with("touch_"):
			continue
		var slider: HSlider = _volume_sliders[key]
		slider.editable = touch_mode != "off"
		slider.modulate.a = 0.45 if touch_mode == "off" else 1.0


# --- handlers ---------------------------------------------------------------

func _on_option_toggled(pressed: bool, button: Button, key: String) -> void:
	if not pressed:
		# One option must always stay active; re-press without signaling.
		button.set_pressed_no_signal(true)
		return
	var option_id := str(button.get_meta("id", ""))
	settings_store().set_value(key, option_id)
	if key == "quality":
		toast("QUALITY PRESET — %s" % option_id.to_upper())
	elif key == "touch_controls":
		_sync_touch_editability(option_id)


func _on_volume_changed(value: float, key: String) -> void:
	# Clamp to the owning slider's own range (touch_scale runs to 1.3).
	var slider: HSlider = _volume_sliders.get(key, null)
	var clamped := clampf(value, float(slider.min_value), float(slider.max_value)) if slider != null else clampf(value, 0.0, 1.0)
	# No save during the drag — the settings seam still emits live changes.
	settings_store().set_value(key, clamped, false)
	var label: Label = _volume_labels.get(key, null)
	if label != null:
		label.text = _label_for(key, clamped)


func _on_volume_drag_ended(_changed: bool) -> void:
	settings_store().save()


func _on_check_toggled(pressed: bool, key: String) -> void:
	settings_store().set_value(key, pressed)
	if key == "fullscreen":
		_apply_fullscreen(pressed)


func _apply_fullscreen(pressed: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	if window == null:
		return
	window.mode = Window.MODE_FULLSCREEN if pressed else Window.MODE_WINDOWED


func _on_reset_pressed() -> void:
	settings_store().reset_defaults()
	_sync_controls()
	_apply_fullscreen(bool(settings_store().get_value("fullscreen", false)))
	toast("SETTINGS RESET TO DEFAULTS")


# --- remap overlay ----------------------------------------------------------

func _on_remap_pressed() -> void:
	if _remap_overlay != null:
		return
	if not ResourceLoader.exists(REMAP_SCENE):
		toast("REMAP PANEL NOT SHIPPED YET")
		return
	var loaded: Variant = load(REMAP_SCENE)
	if not (loaded is PackedScene):
		toast("REMAP PANEL FAILED TO LOAD")
		return
	var packed: PackedScene = loaded
	var panel_value: Variant = packed.instantiate()
	if not (panel_value is Control):
		toast("REMAP PANEL ROOT IS NOT A CONTROL")
		return
	var overlay := Control.new()
	overlay.name = "RemapOverlay"
	UiKit.full_rect(overlay)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(UiKit.INK, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full_rect(dim)
	overlay.add_child(dim)
	var margin := MarginContainer.new()
	UiKit.full_rect(margin)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	var column := UiKit.vbox(12)
	var panel: Control = panel_value
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(panel)
	var close := UiKit.button("CLOSE REMAP", true)
	close.custom_minimum_size = Vector2(0, 42)
	close.pressed.connect(_close_remap)
	column.add_child(close)
	margin.add_child(column)
	overlay.add_child(margin)
	add_child(overlay)
	_remap_overlay = overlay
	if panel.has_signal("bindings_changed"):
		panel.connect("bindings_changed", Callable(self, "_on_remap_bindings_changed"))
	close.grab_focus()


func _on_remap_bindings_changed(bindings: Dictionary) -> void:
	if ui != null:
		# Mirror the remap document into settings.cfg so the menu layer keeps a
		# single restore file alongside the panel's input_remap.cfg.
		settings_store().save_remap_snapshot(bindings)
		ui.notify_bindings_changed()


func _close_remap() -> void:
	if _remap_overlay == null:
		return
	_remap_overlay.queue_free()
	_remap_overlay = null
	focus_default()


func _unhandled_input(event: InputEvent) -> void:
	if _remap_overlay != null and is_visible_in_tree():
		if event.is_action_pressed("ui_cancel"):
			# The overlay owns ESC while open; the RemapPanel's own capture
			# listener runs first (it uses _input), so this only fires once
			# no rebinding is in flight.
			get_viewport().set_input_as_handled()
			_close_remap()
			return
	super._unhandled_input(event)


# --- procedural backdrop ----------------------------------------------------

func _draw() -> void:
	var width := size.x
	var height := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.INK, true)
	draw_line(Vector2(0, 2.0), Vector2(width, 2.0), UiKit.GOLD, 2.0, true)
	var dot_color := Color(UiKit.GOLD, 0.08)
	var step := 20.0
	for row_index in range(int(height / step) + 1):
		var point := Vector2(width - 10.0, row_index * step)
		if point.y < height - 10.0:
			draw_circle(point, 1.2, dot_color)
