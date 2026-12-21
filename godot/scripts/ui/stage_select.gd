extends UiScreen
## Stage select — six arena cards.
##
## Data seam: StageBrowser.load_stages() / card_layout() / preview_palette().
## When the catalogue is unreachable the screen degrades to the UiKit stage
## table (the same six ids) so the flow never breaks. Card art is procedural
## (banded sky, sun disc, torii silhouette) — no textures anywhere. Confirming
## a card sets the stage through `ui.set_stage()` and returns to the caller.

var _stages: Array = []
var _selected_id := "celestial-torii"
var _catalogue_loaded := false
var _grid: GridContainer = null
var _stage_buttons: Array[Button] = []
var _stage_arts: Dictionary = {}


func backdrop_color() -> Color:
	# Transparent: `_draw()` paints the ink backdrop itself.
	return Color(0, 0, 0, 0)


func build() -> void:
	set_heading("ARENA", "STAGE SELECT")
	set_footer_note("CONFIRM A STAGE TO RETURN TO THE FLOW THAT OPENED THIS SCREEN.")
	content.add_child(UiKit.body("Six arenas: the core shrine plus five universe themes.", 12))
	content.add_child(UiKit.gap(4))
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	content.add_child(_grid)
	add_footer_button("BACK", false, request_back)


func on_enter(enter_params: Dictionary) -> void:
	_selected_id = str(enter_params.get("stage", match_config().get("stage", "celestial-torii")))
	_load_stages()
	_rebuild_grid()
	_sync_footer()
	queue_redraw()


func on_screen_resized() -> void:
	queue_redraw()
	if _grid != null and not _stages.is_empty():
		var columns := _layout_columns()
		if columns != _grid.columns:
			_rebuild_grid()


# --- data -------------------------------------------------------------------

func _load_stages() -> void:
	_stages = []
	_catalogue_loaded = false
	var loaded: Array = StageBrowser.load_stages()
	for entry in loaded:
		var row: Dictionary = entry if entry is Dictionary else {}
		if str(row.get("id", "")).length() == 0:
			continue
		_stages.append({
			"id": str(row.get("id", "")),
			"name": str(row.get("name", "")),
			"universe": str(row.get("universe", "")),
			"description": str(row.get("description", "")),
			"palette": row.get("palette", {}),
			"tag": str(row.get("music", "STAGE")).to_upper(),
		})
	if not _stages.is_empty():
		_catalogue_loaded = true
		return
	# Catalogue unreachable: degrade to the UiKit stage table (same six ids).
	for entry in UiKit.STAGES:
		var kit_entry: Dictionary = entry
		_stages.append({
			"id": str(kit_entry.get("id", "")),
			"name": str(kit_entry.get("label", "")),
			"universe": str(kit_entry.get("universe", "")),
			"description": str(kit_entry.get("description", "")),
			"palette": {},
			"tag": str(kit_entry.get("tag", "STAGE")),
		})


func _layout_columns() -> int:
	var viewport := get_viewport_rect().size
	if viewport.x <= 1.0 or viewport.y <= 1.0:
		viewport = Vector2(1280.0, 720.0)
	var layout: Dictionary = StageBrowser.card_layout(_stages.size(), viewport)
	return clampi(int(layout.get("columns", 3)), 1, 3)


func _card_size() -> Vector2:
	var viewport := get_viewport_rect().size
	if viewport.x <= 1.0 or viewport.y <= 1.0:
		viewport = Vector2(1280.0, 720.0)
	var layout: Dictionary = StageBrowser.card_layout(_stages.size(), viewport)
	var size_value: Variant = layout.get("card_size", Vector2(380.0, 200.0))
	var raw := Vector2(size_value)
	return Vector2(clampf(raw.x, 190.0, 420.0), clampf(raw.y, 130.0, 220.0))


# --- grid -------------------------------------------------------------------

func _rebuild_grid() -> void:
	if _grid == null:
		return
	UiKit.clear(_grid)
	_stage_buttons.clear()
	_stage_arts.clear()
	var card_size := _card_size()
	_grid.columns = _layout_columns()
	for entry in _stages:
		var stage: Dictionary = entry
		_grid.add_child(_make_stage_card(stage, card_size))
	UiNav.grid(_stage_buttons, _grid.columns)
	if _stage_buttons.size() > 0:
		var first: Button = _stage_buttons[0]
		first.grab_focus()


func _make_stage_card(stage: Dictionary, card_size: Vector2) -> Button:
	var id := str(stage.get("id", ""))
	# The browser palette is only probed when the real catalogue loaded; the
	# fallback table supplies its own accent palette (and this avoids one
	# missing-file warning per card while the catalogue path is broken).
	var palette: Dictionary = {}
	if _catalogue_loaded:
		palette = StageBrowser.preview_palette(id)
	if palette.is_empty():
		palette = _fallback_palette(stage)
	var button := UiKit.button("")
	button.custom_minimum_size = card_size
	var inner := UiKit.vbox(4)
	_fill(inner, 10, 8, 10, 8)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(inner)
	var art := StageArt.new()
	art.palette_colors = palette
	art.selected = id == _selected_id
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(art)
	var name_label := UiKit.display(str(stage.get("name", id)), 15)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	inner.add_child(name_label)
	var tag := UiKit.mono("%s · %s" % [str(stage.get("universe", "")), str(stage.get("tag", ""))], 8, UiKit.MUTED)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(tag)
	button.pressed.connect(_on_stage_pressed.bind(stage))
	_stage_buttons.append(button)
	_stage_arts[id] = art
	return button


func _fill(node: Control, left: int, top: int, right: int, bottom: int) -> void:
	node.anchor_left = 0.0
	node.anchor_right = 1.0
	node.anchor_top = 0.0
	node.anchor_bottom = 1.0
	node.offset_left = float(left)
	node.offset_top = float(top)
	node.offset_right = -float(right)
	node.offset_bottom = -float(bottom)


func _fallback_palette(stage: Dictionary) -> Dictionary:
	var kit_entry: Dictionary = UiKit.stage(str(stage.get("id", "")))
	return {
		"sky_top": str(kit_entry.get("accent", "#5a4fd6")),
		"sky_bottom": str(kit_entry.get("accent2", "#ffcf5c")),
		"key": "#f7f0df",
		"accent": str(kit_entry.get("accent", "#e8541e")),
	}


func _on_stage_pressed(stage: Dictionary) -> void:
	var id := str(stage.get("id", ""))
	_selected_id = id
	if ui != null:
		ui.set_stage(id)
	for art_id in _stage_arts:
		var art: StageArt = _stage_arts[art_id]
		art.selected = String(art_id) == id
		art.queue_redraw()
	_sync_footer()
	toast("STAGE SET — %s" % str(stage.get("name", id)).to_upper())
	request_back()


func _sync_footer() -> void:
	var stage_meta: Dictionary = UiKit.stage(_selected_id)
	set_footer_note("CURRENT STAGE: %s · CONFIRM TO RETURN." % str(stage_meta.get("label", "")))


# --- procedural card art ----------------------------------------------------

func _draw() -> void:
	var width := size.x
	var height := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UiKit.INK, true)
	draw_line(Vector2(0, 2.0), Vector2(width, 2.0), UiKit.GOLD, 2.0, true)
	var dot_color := Color(UiKit.EMBER, 0.08)
	var step := 22.0
	for row_index in range(int(height / step) + 1):
		var point := Vector2(width - 8.0, row_index * step)
		if point.y < height - 8.0:
			draw_circle(point, 1.2, dot_color)


class StageArt extends Control:
	## Procedural stage preview: banded anime sky, sun disc, torii silhouette
	## and a fog veil, colored from the stage palette (or the UiKit fallback).

	var palette_colors: Dictionary = {}
	var selected := false

	func _draw() -> void:
		var width := size.x
		var height := size.y
		if width <= 2.0 or height <= 2.0:
			return
		var sky_top := UiKit.hex(str(palette_colors.get("sky_top", "#2a2740")), UiKit.VOID)
		var sky_bottom := UiKit.hex(str(palette_colors.get("sky_bottom", "#ffcf5c")), UiKit.GOLD)
		var accent := UiKit.hex(str(palette_colors.get("accent", "#e8541e")), UiKit.EMBER)
		var bands := 8
		for index in range(bands):
			var t := float(index) / float(bands)
			var band_color := sky_top.lerp(sky_bottom, t)
			band_color.a = 0.55
			var band_height := height / float(bands) + 1.0
			draw_rect(Rect2(Vector2(0.0, height * t), Vector2(width, band_height)), band_color, true)
		draw_circle(Vector2(width * 0.72, height * 0.32), minf(width, height) * 0.16, Color(sky_bottom, 0.85))
		draw_circle(Vector2(width * 0.72, height * 0.32), minf(width, height) * 0.10, Color(accent, 0.55))
		var key := UiKit.hex(str(palette_colors.get("key", "#f7f0df")), UiKit.CREAM)
		key.a = 0.9
		var pillar_width := maxf(3.0, width * 0.035)
		var base_y := height * 0.84
		var top_y := height * 0.34
		draw_rect(Rect2(Vector2(width * 0.30, top_y), Vector2(pillar_width, base_y - top_y)), key, true)
		draw_rect(Rect2(Vector2(width * 0.64, top_y), Vector2(pillar_width, base_y - top_y)), key, true)
		draw_rect(Rect2(Vector2(width * 0.24, top_y - height * 0.08), Vector2(width * 0.56, maxf(3.0, height * 0.045))), key, true)
		draw_rect(Rect2(Vector2(width * 0.28, top_y + height * 0.06), Vector2(width * 0.44, maxf(2.0, height * 0.03))), key, true)
		draw_rect(Rect2(Vector2(0.0, height * 0.82), Vector2(width, height * 0.18)), Color(UiKit.INK, 0.35), true)
		if selected:
			draw_rect(Rect2(Vector2.ZERO, size), UiKit.GOLD, false, 2.0)
			var font := get_theme_default_font()
			if font != null:
				draw_rect(Rect2(Vector2(6.0, 4.0), Vector2(70.0, 15.0)), UiKit.GOLD, true)
				draw_string(font, Vector2(11.0, 15.0), "SELECTED", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UiKit.INK)
