extends UiScreen
## Title / boot screen — STICKVERSE: LIMIT BREAK.
##
## Custom frame: the ink backdrop, ember sun and slash are drawn procedurally
## (no texture assets), the wordmark uses the themed SystemFont with an
## outline-only "BREAK". PRESS START pushes mode select; every other input
## path (Enter, Space, gamepad A, click) hits the same focused Button.

var _pulse := 0.0
var _press_button: Button = null
var _brand_label: Label = null
var _limit_label: Label = null
var _break_label: Label = null
var _tagline: Label = null
var _footer_left: Label = null


func custom_frame() -> bool:
	return false


func backdrop_color() -> Color:
	return Color(0, 0, 0, 0)


func build() -> void:
	var frame := MarginContainer.new()
	frame.name = "Frame"
	UiKit.full_rect(frame)
	frame.add_theme_constant_override("margin_left", 28)
	frame.add_theme_constant_override("margin_right", 28)
	frame.add_theme_constant_override("margin_top", 22)
	frame.add_theme_constant_override("margin_bottom", 18)
	add_child(frame)
	_frame = frame

	var outer := VBoxContainer.new()
	outer.name = "Body"
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(outer)
	body = outer

	var top := UiKit.hbox(12)
	top.add_child(UiKit.kicker("CELESTIAL OPEN · INVITATIONAL 01"))
	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(top_spacer)
	top.add_child(UiKit.kicker("ROSTER 25 · SIX STAGES", UiKit.MUTED))
	outer.add_child(top)

	var center := VBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 6)
	outer.add_child(center)

	_brand_label = UiKit.kicker("S T I C K V E R S E", UiKit.GOLD)
	_brand_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_brand_label.add_theme_font_size_override("font_size", 14)
	center.add_child(_brand_label)

	_limit_label = UiKit.display("LIMIT", 108, UiKit.CREAM)
	_limit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_limit_label)

	_break_label = UiKit.stroked("BREAK", 108, UiKit.GOLD)
	_break_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_break_label)

	var rule := ColorRect.new()
	rule.color = UiKit.EMBER
	rule.custom_minimum_size = Vector2(120, 2)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	center.add_child(UiKit.gap(10))
	center.add_child(rule)
	center.add_child(UiKit.gap(12))

	_tagline = UiKit.body("The tournament at the edge of the sky. Break the wall, or become the one who holds it.", 14, UiKit.alpha(UiKit.CREAM, 0.66))
	_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tagline.custom_minimum_size = Vector2(360, 0)
	center.add_child(_tagline)

	center.add_child(UiKit.gap(20))

	_press_button = UiKit.button("PRESS START", true)
	_press_button.name = "PressStart"
	_press_button.custom_minimum_size = Vector2(260, 54)
	_press_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_press_button.add_theme_font_size_override("font_size", 18)
	_press_button.pressed.connect(_on_press_start)
	center.add_child(_press_button)

	var hint := UiKit.mono("ENTER / GAMEPAD A TO BEGIN · ESC BACK", 9, UiKit.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(UiKit.gap(8))
	center.add_child(hint)

	var footer := UiKit.hbox(10)
	_footer_left = UiKit.mono("", 9, UiKit.MUTED)
	_footer_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_footer_left)
	var rights := UiKit.mono("FAN FOUNDATION · NOT FOR COMMERCIAL RELEASE", 9, UiKit.alpha(UiKit.MUTED, 0.7))
	rights.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	footer.add_child(rights)
	outer.add_child(UiKit.hsep())
	outer.add_child(footer)


func on_enter(_enter_params: Dictionary) -> void:
	_refresh_footer()
	_pulse = 0.0
	if _press_button != null:
		UiKit.fade_in(_press_button, 0.08)
	call_deferred("_focus_press")


func on_revealed() -> void:
	visible = true
	_refresh_footer()
	call_deferred("focus_default")


func _focus_press() -> void:
	if _press_button != null:
		_press_button.grab_focus()


func _refresh_footer() -> void:
	if _footer_left == null:
		return
	var build_text := UiService.BUILD_LABEL
	var credits := 0
	if ui != null:
		build_text = ui.version_text
		credits = ui.currency()
	_footer_left.text = "%d CR  /  %s" % [credits, build_text]


func _on_press_start() -> void:
	if ui != null:
		ui.push("mode")


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_pulse += delta
	queue_redraw()
	if _press_button != null:
		_press_button.modulate.a = 0.72 + 0.28 * (0.5 + 0.5 * sin(_pulse * 2.2))


func _apply_margins() -> void:
	if _frame == null:
		return
	var narrow := size.x < 780.0
	var side := 18 if narrow else int(clampf(size.x * 0.05, 28.0, 72.0))
	_frame.add_theme_constant_override("margin_left", side)
	_frame.add_theme_constant_override("margin_right", side)
	_frame.add_theme_constant_override("margin_top", 20 if narrow else 26)
	_frame.add_theme_constant_override("margin_bottom", 16)


func on_screen_resized() -> void:
	var narrow := size.x < 780.0
	var big := clampi(int(size.x * (0.13 if narrow else 0.155)), 52, 132)
	var small := maxi(26, int(big * 0.38))
	if _limit_label != null:
		_limit_label.add_theme_font_size_override("font_size", big)
	if _break_label != null:
		_break_label.add_theme_font_size_override("font_size", big)
		_break_label.add_theme_constant_override("outline_size", maxi(2, int(float(big) * 0.04)))
	if _brand_label != null:
		_brand_label.add_theme_font_size_override("font_size", small)
	if _tagline != null:
		_tagline.custom_minimum_size = Vector2(minf(maxf(300.0, size.x - 120.0), 560.0), 0)


func _draw() -> void:
	var width := size.x
	var height := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.INK, true)

	var wide := width >= 780.0
	var sun_center := Vector2(width * 0.74, height * 0.36) if wide else Vector2(width * 0.5, height * 0.22)
	var sun_radius := minf(width, height) * (0.34 if wide else 0.18)
	var breathing := sin(_pulse * 0.9) * 2.5
	draw_circle(sun_center, sun_radius + breathing, Color(UiKit.EMBER, 0.13))
	draw_circle(sun_center, sun_radius * 0.68, Color(UiKit.EMBER, 0.09))
	for ring in range(3):
		var ring_radius := sun_radius * (0.82 + 0.07 * float(ring)) + breathing
		draw_arc(sun_center, ring_radius, 0.0, TAU, 96, Color(UiKit.GOLD, 0.13 - 0.02 * float(ring)), 1.0, true)

	# Slash band: a hard ink diagonal with an ember seam, echoing the CSS title.
	if wide:
		var slash_height := clampf(height * 0.1, 34.0, 96.0)
		var y := height * 0.44
		var points := PackedVector2Array([
			Vector2(0.0, y + height * 0.06),
			Vector2(width, y - height * 0.13),
			Vector2(width, y - height * 0.13 + slash_height),
			Vector2(0.0, y + height * 0.06 + slash_height * 0.85),
		])
		draw_colored_polygon(points, UiKit.INK_RAISED)
		draw_line(points[0], points[1], Color(UiKit.EMBER, 0.55), 2.0, true)
		draw_line(points[3], points[2], Color(UiKit.GOLD, 0.25), 1.0, true)

	# Bottom rule + halftone corner.
	draw_line(Vector2(0, height - 3.0), Vector2(width, height - 3.0), UiKit.LINE, 1.0, true)
	var dot_color := Color(UiKit.GOLD, 0.16)
	var step := 18.0
	var start_x := width - 220.0
	var start_y := height - 170.0
	if wide:
		for col in range(12):
			for row in range(8):
				var point := Vector2(start_x + col * step, start_y + row * step)
				if point.x < width - 20.0 and point.y < height - 20.0:
					draw_circle(point, 1.2, dot_color)
