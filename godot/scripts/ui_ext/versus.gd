extends Control
## W36 UI worker: VS splash between character select and battle.
## Presentation only — builds its own children, never touches combat state.
##
## Contract (see godot/docs/UI_FLOW.md):
##   show_matchup(p1: Dictionary, p2: Dictionary, stage: Dictionary) -> void
##   signal finished
## Skippable after 0.4 s (accept/click); auto-advances at ~2.4 s.

const AUTO_ADVANCE_SEC := 2.4
const SKIP_GRACE_SEC := 0.4
const SLIDE_SEC := 0.45

const INK_BG := Color("0d0c14")
const INK_BG_ALT := Color("141220")
const GOLD := Color("ffcf5c")
const EMBER := Color("e8541e")
const PANEL_W := 380.0
const PANEL_H := 380.0

var _p1: Dictionary = {}
var _p2: Dictionary = {}
var _stage: Dictionary = {}
var _elapsed := 0.0
var _armed := false

var _p1_panel: Panel
var _p2_panel: Panel
var _vs_label: Label
var _stage_banner: Label


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_panels()


## Populate and play the splash. Fighter dicts are the roster JSON nodes;
## stage needs at least {"name": String}.
func show_matchup(p1: Dictionary, p2: Dictionary, stage: Dictionary) -> void:
	_p1 = p1
	_p2 = p2
	_stage = stage
	_elapsed = 0.0
	_armed = false
	visible = true
	_populate(_p1_panel, p1, GOLD)
	_populate(_p2_panel, p2, EMBER)
	var banner_text: String = str(_stage.get("name", "STAGE ?")) if not _stage.is_empty() else "STAGE ?"
	$StageBanner.text = banner_text
	_slide_in()


func _process(delta: float) -> void:
	if not visible:
		return
	_elapsed += delta
	if _elapsed >= SKIP_GRACE_SEC and not _armed:
		_armed = true
	if _elapsed >= AUTO_ADVANCE_SEC:
		_finish()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _armed:
		return
	var clicked := event is InputEventMouseButton and event.pressed
	var keyed := event is InputEventKey and event.pressed \
			and (event as InputEventKey).keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]
	if clicked or keyed:
		_finish()


func _finish() -> void:
	visible = false
	_armed = false
	finished.emit()


func _slide_in() -> void:
	var vp_w := size.x
	_p1_panel.position = Vector2(-PANEL_W - 60.0, 90.0)
	_p2_panel.position = Vector2(vp_w + 60.0, 90.0)
	_vs_label.scale = Vector2(0.2, 0.2)
	_vs_label.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_p1_panel, "position:x", 40.0, SLIDE_SEC) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(_p2_panel, "position:x", vp_w - PANEL_W - 40.0, SLIDE_SEC) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(_vs_label, "scale", Vector2.ONE, SLIDE_SEC) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(_vs_label, "modulate:a", 1.0, SLIDE_SEC)


func _build_panels() -> void:
	for side in [1, 2]:
		var panel := Panel.new()
		panel.name = "P%dPanel" % side
		panel.size = Vector2(PANEL_W, PANEL_H)
		var sb := StyleBoxFlat.new()
		sb.bg_color = INK_BG_ALT if side == 1 else INK_BG.darkened(0.05)
		sb.border_color = GOLD if side == 1 else EMBER
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(10)
		panel.add_theme_stylebox_override("panel", sb)
		# Anchor: P1 hugs the left edge, P2 hugs the right edge.
		if side == 1:
			panel.position = Vector2(40.0, 90.0)
			panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		else:
			panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			panel.offset_left = -PANEL_W - 40.0
			panel.offset_right = -40.0
			panel.offset_top = 90.0
			panel.offset_bottom = 90.0 + PANEL_H
		_fill_panel(panel, side)
		add_child(panel)
	_vs_label = Label.new()
	_vs_label.name = "VsLabel"
	_vs_label.text = "VS"
	_vs_label.add_theme_font_size_override("font_size", 96)
	_vs_label.add_theme_color_override("font_color", GOLD)
	_vs_label.set_anchors_preset(Control.PRESET_CENTER)
	_vs_label.position = Vector2(size.x * 0.5 - 60.0, size.y * 0.5 - 70.0) if size.x > 0 else Vector2(540.0, 210.0)
	_vs_label.size = Vector2(120.0, 120.0)
	_vs_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vs_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vs_label)
	_stage_banner = Label.new()
	_stage_banner.name = "StageBanner"
	_stage_banner.add_theme_font_size_override("font_size", 22)
	_stage_banner.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	_stage_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage_banner.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_stage_banner.position = Vector2(size.x * 0.5 - 220.0, size.y - 90.0) if size.x > 0 else Vector2(380.0, 500.0)
	_stage_banner.size = Vector2(440.0, 40.0)
	_stage_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage_banner)


func _stage_name() -> String:
	return str(_stage.get("name", "STAGE ?")) if not _stage.is_empty() else "STAGE ?"


func _fill_panel(panel: Panel, side: int) -> void:
	var accent := GOLD if side == 1 else EMBER
	var name_l := Label.new()
	name_l.name = "NameLabel"
	name_l.add_theme_font_size_override("font_size", 30)
	name_l.add_theme_color_override("font_color", accent)
	name_l.position = Vector2(16.0, 16.0)
	name_l.size = Vector2(PANEL_W - 32.0, 40.0)
	panel.add_child(name_l)
	var uni_l := Label.new()
	uni_l.name = "InfoLabel"
	uni_l.add_theme_font_size_override("font_size", 16)
	uni_l.add_theme_color_override("font_color", Color(0.8, 0.78, 0.7))
	uni_l.position = Vector2(16.0, 60.0)
	uni_l.size = Vector2(PANEL_W - 32.0, 60.0)
	panel.add_child(uni_l)
	# Stat trio: three labeled tracks inside the panel.
	for i in 3:
		var track := ColorRect.new()
		track.color = Color(0.08, 0.08, 0.12)
		track.position = Vector2(16.0, 130.0 + i * 34.0)
		track.size = Vector2(PANEL_W - 32.0, 18.0)
		track.name = "StatTrack%d" % i
		var fill := ColorRect.new()
		fill.name = "Fill"
		fill.color = accent
		fill.size = Vector2(0.0, 18.0)
		track.add_child(fill)
		panel.add_child(track)


func _populate(panel: Panel, fighter: Dictionary, accent: Color) -> void:
	if fighter.is_empty():
		return
	var stats: Dictionary = fighter.get("stats", {})
	(panel.get_child(0) as Label).text = str(fighter.get("name", "FIGHTER"))
	var uni: String = str(fighter.get("universe", "?")).capitalize()
	var arch: String = str(fighter.get("archetype", "?"))
	(panel.get_child(1) as Label).text = "%s\n%s" % [uni, arch.capitalize()]
	# Normalize the trio: health / speed / energy into 0..1 bar widths.
	var max_h: float = float(stats.get("maxHealth", 1000.0))
	var walk: float = float(stats.get("walkSpeed", 6.5))
	var regen: float = float(stats.get("energyRegen", 0.05))
	var ratios := [
		clampf(max_h / 1500.0, 0.08, 1.0),
		clampf(walk / 9.0, 0.08, 1.0),
		clampf(regen / 0.09, 0.08, 1.0),
	]
	for i in 3:
		var track: ColorRect = panel.get_child(2 + i)
		var fill: ColorRect = track.get_child(0)
		fill.size = Vector2(track.size.x * ratios[i], 18.0)


func _draw() -> void:
	# Diagonal split background: two ink tones meeting on a slanted seam.
	var w := size.x
	var h := size.y
	var seam_top := w * 0.42
	var seam_bot := w * 0.58
	draw_polygon(
		PackedVector2Array([Vector2(0, 0), Vector2(seam_top, 0), Vector2(seam_bot, h), Vector2(0, h)]),
		PackedColorArray([INK_BG, INK_BG, INK_BG, INK_BG]))
	draw_polygon(
		PackedVector2Array([Vector2(seam_top, 0), Vector2(w, 0), Vector2(w, h), Vector2(seam_bot, h)]),
		PackedColorArray([INK_BG_ALT, INK_BG_ALT, INK_BG_ALT, INK_BG_ALT]))
	# Gold seam stripe down the split.
	draw_line(Vector2(seam_top, 0), Vector2(seam_bot, h), GOLD, 3.0)
