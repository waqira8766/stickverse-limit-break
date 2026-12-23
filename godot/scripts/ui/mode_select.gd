extends UiScreen
## Mode select — the hub behind PRESS START.
##
## Five doors (VS CPU / 2P local / Training / Progression / Settings) plus the
## CPU difficulty selector that rides along in the navigate params. Everything
## is built from UiKit in code; the ink backdrop, faint ember disc and
## halftone corner are drawn procedurally in `_draw()` so the screen shares
## the title screen's visual language without a single texture asset.

const MODES := [
	{
		"id": "cpu",
		"label": "VS CPU",
		"detail": "Solo gauntlet against the adaptive CPU controller.",
		"primary": true,
		"target": "select",
	},
	{
		"id": "versus",
		"label": "2P LOCAL",
		"detail": "Two fighters, one keyboard. Winner holds the wall.",
		"primary": false,
		"target": "select",
	},
	{
		"id": "training",
		"label": "TRAINING",
		"detail": "Frame data, hitboxes and the combo lab with a dummy partner.",
		"primary": false,
		"target": "select",
	},
	{
		"id": "progression",
		"label": "PROGRESSION",
		"detail": "Mastery ranks, forms, the upgrade tree and challenges.",
		"primary": false,
		"target": "progression",
	},
	{
		"id": "settings",
		"label": "SETTINGS",
		"detail": "Quality preset, audio mix, touch layout, input remap.",
		"primary": false,
		"target": "settings",
	},
]

var _difficulty := "standard"
var _difficulty_buttons: Array[Button] = []


func backdrop_color() -> Color:
	# Transparent: `_draw()` paints the ink backdrop and its accents itself.
	return Color(0, 0, 0, 0)


func build() -> void:
	set_heading("CELESTIAL OPEN", "MODE SELECT")
	set_header_info(_credits_text())
	set_footer_note("ARROWS / GAMEPAD NAVIGATE · ENTER CONFIRMS · ESC BACK")
	content.add_theme_constant_override("separation", 8)
	content.add_child(UiKit.body("Five doors into the tournament. Pick your way in.", 13))
	content.add_child(UiKit.gap(2))
	for mode_index in range(MODES.size()):
		var mode: Dictionary = MODES[mode_index]
		content.add_child(_mode_row(mode))
		content.add_child(UiKit.gap(2))
	content.add_child(UiKit.hsep())
	content.add_child(UiKit.kicker("CPU DIFFICULTY"))
	content.add_child(UiKit.gap(2))
	content.add_child(_difficulty_row())
	content.add_child(UiKit.gap(2))
	content.add_child(UiKit.mono("HARDER TIERS READ FASTER AND PUNISH GREED.", 9, UiKit.MUTED))


func on_enter(_enter_params: Dictionary) -> void:
	_difficulty = str(match_config().get("difficulty", "standard"))
	_sync_difficulty_buttons()
	set_header_info(_credits_text())
	queue_redraw()


func on_screen_resized() -> void:
	queue_redraw()


func _mode_row(mode: Dictionary) -> Control:
	var row := UiKit.panel(10, UiKit.LINE)
	var box := UiKit.hbox(14)
	var button := UiKit.button(str(mode.get("label", "")), bool(mode.get("primary", false)))
	button.custom_minimum_size = Vector2(204, 42)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(_on_mode_pressed.bind(mode))
	box.add_child(button)
	var detail := UiKit.body(str(mode.get("detail", "")), 12)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(detail)
	row.add_child(box)
	return row


func _difficulty_row() -> Control:
	var row := UiKit.hbox(8)
	var group := ButtonGroup.new()
	for entry in UiKit.DIFFICULTIES:
		var option: Dictionary = entry
		var option_id := str(option.get("id", "standard"))
		var button := UiKit.button(str(option.get("short", option_id)))
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(118, 38)
		button.tooltip_text = str(option.get("description", ""))
		button.set_meta("id", option_id)
		button.toggled.connect(_on_difficulty_toggled.bind(button, option_id))
		row.add_child(button)
		_difficulty_buttons.append(button)
	return row


func _sync_difficulty_buttons() -> void:
	for button in _difficulty_buttons:
		button.set_pressed_no_signal(str(button.get_meta("id", "")) == _difficulty)


func _credits_text() -> String:
	var credits := 0
	if ui != null:
		credits = ui.currency()
	return "%d CR" % credits


func _on_mode_pressed(mode: Dictionary) -> void:
	var target := str(mode.get("target", "select"))
	var params: Dictionary = {}
	if target == "select":
		params = {"mode": str(mode.get("id", "cpu")), "difficulty": _difficulty}
	navigate_requested.emit(target, params)


func _on_difficulty_toggled(pressed: bool, button: Button, option_id: String) -> void:
	if not pressed:
		# A difficulty must always be selected; re-press without signaling.
		button.set_pressed_no_signal(true)
		return
	_difficulty = option_id
	if ui != null:
		ui.match_config["difficulty"] = option_id
	set_header_info(_credits_text())


func _draw() -> void:
	var width := size.x
	var height := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.INK, true)
	# Faint ember disc, top right — echoes the title sun.
	var sun_center := Vector2(width * 0.88, height * 0.08)
	var sun_radius := minf(width, height) * 0.20
	draw_circle(sun_center, sun_radius, Color(UiKit.EMBER, 0.05))
	draw_arc(sun_center, sun_radius * 0.82, 0.0, TAU, 64, Color(UiKit.GOLD, 0.08), 1.0, true)
	# Halftone corner dots (same motif as the title screen).
	var dot_color := Color(UiKit.GOLD, 0.10)
	var step := 18.0
	for col in range(10):
		for row_index in range(6):
			var point := Vector2(width - 200.0 + col * step, height - 140.0 + row_index * step)
			if point.x < width - 16.0 and point.y < height - 16.0:
				draw_circle(point, 1.2, dot_color)
	draw_line(Vector2(0, 3.0), Vector2(width, 3.0), UiKit.EMBER, 2.0, true)
