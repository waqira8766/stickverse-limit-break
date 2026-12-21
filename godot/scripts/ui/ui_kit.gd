class_name UiKit
extends RefCounted
## Shared visual language for the Godot menu stack.
##
## Port of the dark-ink direction established by `src/ui/ui.css`, re-tuned to
## the Godot rebuild palette (ink #0d0c14, gold #ffcf5c, ember #e8541e). Every
## screen pulls its Theme and small builders from here so the five menus stay
## visually consistent without scene-level style resources.
##
## No external font files: headings use a SystemFont stack with engine
## fallback, body copy uses the Godot default font.

# --- palette ---------------------------------------------------------------

const INK := Color(0.050980, 0.047059, 0.078431, 1.0)      # #0d0c14
const INK_RAISED := Color(0.078431, 0.074510, 0.129412, 1.0) # #141321
const INK_SOFT := Color(0.105882, 0.098039, 0.160784, 1.0)  # #1b1929
const GOLD := Color(1.0, 0.811765, 0.360784, 1.0)           # #ffcf5c
const EMBER := Color(0.909804, 0.329412, 0.117647, 1.0)     # #e8541e
const CREAM := Color(0.968627, 0.941176, 0.874510, 1.0)     # #f7f0df
const MUTED := Color(0.552941, 0.541176, 0.600000, 1.0)     # #8d8a99
const LINE := Color(0.164706, 0.152941, 0.250980, 1.0)      # #2a2740
const LINE_STRONG := Color(0.262745, 0.247059, 0.360784, 1.0)
const VOID := Color(0.352941, 0.309804, 0.839216, 1.0)      # #5a4fd6
const LAVENDER := Color(0.662745, 0.611765, 1.0, 1.0)       # #a99cff
const DANGER := Color(0.909804, 0.290196, 0.290196, 1.0)

const QUALITY_TIERS: Array = ["low", "medium", "high", "ultra"]

## Universe metadata mirrors `UNIVERSE_META` in src/fighters/roster/Shared.ts.
const UNIVERSES := [
	{ "id": "dragonball", "label": "DRAGON BALL", "short": "DB", "color": "#ff7a1a", "accent": "#ffd23f" },
	{ "id": "onepiece", "label": "ONE PIECE", "short": "OP", "color": "#e23b32", "accent": "#f6d365" },
	{ "id": "naruto", "label": "NARUTO", "short": "NARUTO", "color": "#f28a22", "accent": "#6f8cff" },
	{ "id": "jojo", "label": "JOJO'S BIZARRE ADVENTURE", "short": "JOJO", "color": "#a874e8", "accent": "#f6d365" },
	{ "id": "bleach", "label": "BLEACH", "short": "BLEACH", "color": "#8e8e9a", "accent": "#f2ede2" },
]

## Stage cards mirror `STAGE_OPTIONS` in src/ui/StageSelect.ts.
const STAGES := [
	{
		"id": "celestial-torii", "label": "CELESTIAL TORII", "universe": "CELESTIAL OPEN",
		"description": "The core stage. Torii gates over a sea of clouds, and a horizon that remembers every fight.",
		"accent": "#e04427", "accent2": "#f2ad32", "tag": "CORE",
	},
	{
		"id": "dragonball", "label": "CRATER OF BROKEN LIMITS", "universe": "DRAGON BALL",
		"description": "Shattered spires and a molten ring light, where warriors break their limits under an ember sky.",
		"accent": "#ff7a1a", "accent2": "#ffd23f", "tag": "THEME",
	},
	{
		"id": "onepiece", "label": "GRAND LINE SHRINE", "universe": "ONE PIECE",
		"description": "Sea haze, festival pennants and ship silhouettes drifting past the shrine gate.",
		"accent": "#e23b32", "accent2": "#f6d365", "tag": "THEME",
	},
	{
		"id": "naruto", "label": "VALLEY OF THE END", "universe": "NARUTO",
		"description": "Twin guardian statues watch a waterfall thunder beneath storm light and falling leaves.",
		"accent": "#f28a22", "accent2": "#6f8cff", "tag": "THEME",
	},
	{
		"id": "jojo", "label": "MORIOH NIGHT PARADE", "universe": "JOJO'S BIZARRE ADVENTURE",
		"description": "Ferris wheel glow, street lamps and floating manga panels over a restless night town.",
		"accent": "#a874e8", "accent2": "#f6d365", "tag": "THEME",
	},
	{
		"id": "bleach", "label": "SOUL SOCIETY ROOFTOPS", "universe": "BLEACH",
		"description": "White towers under a cold moon while reishi motes drift between split banners.",
		"accent": "#8e8e9a", "accent2": "#f2ede2", "tag": "THEME",
	},
]

const DIFFICULTIES := [
	{ "id": "rookie", "label": "ROOKIE", "short": "ROOKIE", "description": "Reads slowly. Teaches the pace." },
	{ "id": "standard", "label": "STANDARD", "short": "STD", "description": "Adapts to habits. Punishes greed." },
	{ "id": "ace", "label": "ACE", "short": "ACE", "description": "Fast reads. Tight spacing." },
	{ "id": "limit", "label": "LIMIT BREAK", "short": "LIMIT", "description": "No mercy. Break the wall." },
]

const UPGRADE_NODES := [
	{ "id": "energyEfficiency", "name": "ENERGY EFFICIENCY", "max_rank": 5 },
	{ "id": "cooldown", "name": "COOLDOWN", "max_rank": 5 },
	{ "id": "defense", "name": "DEFENSE", "max_rank": 5 },
	{ "id": "mobility", "name": "MOBILITY", "max_rank": 5 },
	{ "id": "comboCapacity", "name": "COMBO CAPACITY", "max_rank": 4 },
	{ "id": "specialPower", "name": "SPECIAL POWER", "max_rank": 5 },
]

const NORMAL_SLOT_LABELS := ["LIGHT 1", "LIGHT 2", "LIGHT 3", "HEAVY", "FWD HEAVY", "DOWN HEAVY", "AIR LIGHT", "AIR HEAVY"]
const SPECIAL_SLOT_LABELS := ["SPECIAL I", "SPECIAL II", "SPECIAL III", "SPECIAL IV"]

static var _theme_cache: Theme = null
static var _display_font_cache: SystemFont = null

# --- fonts -----------------------------------------------------------------

static func display_font() -> SystemFont:
	if _display_font_cache != null:
		return _display_font_cache
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Bebas Neue", "Oswald", "Archivo Narrow", "Arial Narrow", "Impact",
		"Noto Sans Condensed", "DejaVu Sans Condensed",
	])
	font.font_weight = 700
	font.allow_system_fallback = true
	_display_font_cache = font
	return font

# --- theme -----------------------------------------------------------------

static func box(
	bg: Color,
	border: Color = Color(0, 0, 0, 0),
	border_width: int = 0,
	radius: int = 4,
	pad_h: int = 14,
	pad_v: int = 8
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = float(pad_h)
	sb.content_margin_right = float(pad_h)
	sb.content_margin_top = float(pad_v)
	sb.content_margin_bottom = float(pad_v)
	return sb


static func theme() -> Theme:
	if _theme_cache != null:
		return _theme_cache
	var t := Theme.new()
	t.default_font_size = 15

	t.set_color("font_color", "Label", CREAM)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))

	var button_normal := box(INK_SOFT, LINE_STRONG, 1, 4, 16, 9)
	var button_hover := box(INK_RAISED, GOLD, 1, 4, 16, 9)
	var button_pressed := box(GOLD, GOLD, 1, 4, 16, 9)
	var button_disabled := box(Color(INK_SOFT, 0.55), LINE, 1, 4, 16, 9)
	var button_focus := box(Color(0, 0, 0, 0), GOLD, 1, 4, 0, 0)
	for type_name in ["Button", "OptionButton", "CheckBox", "CheckButton"]:
		t.set_stylebox("normal", type_name, button_normal)
		t.set_stylebox("hover", type_name, button_hover)
		t.set_stylebox("pressed", type_name, button_pressed)
		t.set_stylebox("disabled", type_name, button_disabled)
		t.set_stylebox("focus", type_name, button_focus)
		t.set_color("font_color", type_name, CREAM)
		t.set_color("font_hover_color", type_name, GOLD)
		t.set_color("font_pressed_color", type_name, INK)
		t.set_color("font_disabled_color", type_name, Color(MUTED, 0.55))
		t.set_color("font_focus_color", type_name, CREAM)

	t.set_stylebox("panel", "PanelContainer", box(INK_RAISED, LINE, 1, 8, 18, 16))
	t.set_stylebox("panel", "Panel", box(INK_RAISED, LINE, 1, 8, 18, 16))

	t.set_stylebox("background", "ProgressBar", box(INK_SOFT, Color(0, 0, 0, 0), 0, 2, 0, 0))
	t.set_stylebox("fill", "ProgressBar", box(GOLD, Color(0, 0, 0, 0), 0, 2, 0, 0))
	t.set_color("font_color", "ProgressBar", CREAM)

	t.set_stylebox("slider", "HSlider", box(INK_SOFT, Color(0, 0, 0, 0), 0, 2, 0, 0))
	t.set_stylebox("grabber_area", "HSlider", box(GOLD, Color(0, 0, 0, 0), 0, 2, 0, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(CREAM, Color(0, 0, 0, 0), 0, 2, 0, 0))
	t.set_color("font_color", "HSlider", CREAM)

	t.set_stylebox("panel", "PopupMenu", box(INK_RAISED, GOLD, 1, 4, 10, 8))
	t.set_color("font_color", "PopupMenu", CREAM)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_stylebox("hover", "PopupMenu", box(GOLD, Color(0, 0, 0, 0), 0, 2, 8, 6))

	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
	t.set_constant("separation", "VFlowContainer", 10)
	t.set_constant("separation", "HFlowContainer", 10)
	t.set_constant("h_separation", "GridContainer", 10)
	t.set_constant("v_separation", "GridContainer", 10)

	_theme_cache = t
	return t

# --- text ------------------------------------------------------------------

static func label(text_value: String, size: int = 15, color: Color = CREAM) -> Label:
	var node := Label.new()
	node.text = text_value
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", color)
	return node


static func display(text_value: String, size: int = 44, color: Color = CREAM) -> Label:
	var node := label(text_value.to_upper(), size, color)
	node.add_theme_font_override("font", display_font())
	return node


static func stroked(text_value: String, size: int = 76, outline: Color = CREAM) -> Label:
	var node := display(text_value, size, Color(0, 0, 0, 0))
	node.add_theme_color_override("font_outline_color", outline)
	node.add_theme_constant_override("outline_size", maxi(2, int(float(size) * 0.035)))
	return node


static func kicker(text_value: String, color: Color = GOLD) -> Label:
	var node := label(text_value.to_upper(), 10, color)
	return node


static func body(text_value: String, size: int = 13, color: Color = Color(CREAM, 0.72)) -> Label:
	var node := label(text_value, size, color)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return node


static func mono(text_value: String, size: int = 11, color: Color = MUTED) -> Label:
	var node := label(text_value, size, color)
	return node

# --- layout ----------------------------------------------------------------

static func gap(height: int = 8) -> Control:
	var node := Control.new()
	node.custom_minimum_size = Vector2(0, height)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


static func hsep(color: Color = LINE, height: int = 1) -> ColorRect:
	var node := ColorRect.new()
	node.color = color
	node.custom_minimum_size = Vector2(0, height)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


static func vsep(color: Color = LINE, width: int = 1) -> ColorRect:
	var node := ColorRect.new()
	node.color = color
	node.custom_minimum_size = Vector2(width, 0)
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


static func vbox(separation: int = 10) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", separation)
	return node


static func hbox(separation: int = 10) -> HBoxContainer:
	var node := HBoxContainer.new()
	node.add_theme_constant_override("separation", separation)
	return node


static func clear(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()
		node.remove_child(child)

# --- controls --------------------------------------------------------------

static func button(text_value: String, primary: bool = false) -> Button:
	var node := Button.new()
	node.text = text_value.to_upper()
	node.focus_mode = Control.FOCUS_ALL
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if primary:
		node.add_theme_stylebox_override("normal", box(EMBER, EMBER, 1, 4, 20, 11))
		node.add_theme_stylebox_override("hover", box(GOLD, GOLD, 1, 4, 20, 11))
		node.add_theme_stylebox_override("pressed", box(CREAM, CREAM, 1, 4, 20, 11))
		node.add_theme_color_override("font_color", CREAM)
		node.add_theme_color_override("font_hover_color", INK)
		node.add_theme_color_override("font_pressed_color", INK)
	return node


static func panel(padding: int = 18, accent: Color = LINE, bg: Color = INK_RAISED) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", box(bg, accent, 1, 8, padding, padding))
	return node


static func progress(value: float, color: Color = GOLD, height: int = 6) -> ProgressBar:
	var node := ProgressBar.new()
	node.min_value = 0.0
	node.max_value = 1.0
	node.step = 0.001
	node.value = clampf(value, 0.0, 1.0)
	node.show_percentage = false
	node.custom_minimum_size = Vector2(0, height)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.add_theme_stylebox_override("background", box(INK_SOFT, Color(0, 0, 0, 0), 0, 2, 0, 0))
	node.add_theme_stylebox_override("fill", box(color, Color(0, 0, 0, 0), 0, 2, 0, 0))
	return node


static func stat_bar(label_text: String, value: float, color: Color = GOLD, display_text: String = "") -> VBoxContainer:
	var col := vbox(3)
	var row := hbox(8)
	var name_label := mono(label_text, 9, MUTED)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	if display_text != "":
		row.add_child(mono(display_text, 10, color))
	col.add_child(row)
	col.add_child(progress(value, color, 4))
	return col


static func badge(text_value: String, color: Color = GOLD) -> PanelContainer:
	var node := panel(6, Color(color, 0.45), Color(color, 0.10))
	var row := hbox(6)
	var dot := ColorRect.new()
	dot.color = color
	dot.custom_minimum_size = Vector2(6, 6)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(dot)
	row.add_child(mono(text_value.to_upper(), 9, color))
	node.add_child(row)
	return node


static func rank_dots(rank: int, max_rank: int, color: Color = GOLD) -> HBoxContainer:
	var row := hbox(4)
	for index in range(max_rank):
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(12, 6)
		dot.color = color if index < rank else LINE
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(dot)
	return row

# --- colour helpers --------------------------------------------------------

static func hex(value: String, fallback: Color = GOLD) -> Color:
	return Color.from_string(value, fallback)


static func alpha(color: Color, value: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(value, 0.0, 1.0))


static func universe(universe_id: String) -> Dictionary:
	for entry in UNIVERSES:
		if entry.get("id", "") == universe_id:
			return entry
	return UNIVERSES[0]


static func stage(stage_id: String) -> Dictionary:
	for entry in STAGES:
		if entry.get("id", "") == stage_id:
			return entry
	return STAGES[0]


static func difficulty(difficulty_id: String) -> Dictionary:
	for entry in DIFFICULTIES:
		if entry.get("id", "") == difficulty_id:
			return entry
	return DIFFICULTIES[1]

# --- layout helpers --------------------------------------------------------

static func full_rect(control: Control) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.grow_horizontal = Control.GROW_DIRECTION_BOTH
	control.grow_vertical = Control.GROW_DIRECTION_BOTH


static func is_narrow() -> bool:
	var viewport := Engine.get_main_loop() as SceneTree
	if viewport == null:
		return false
	return viewport.root.size.x < 760.0


static func fade_in(control: CanvasItem, delay: float = 0.0, duration: float = 0.26) -> void:
	if control == null or not control.is_inside_tree():
		return
	control.modulate.a = 0.0
	var tween := control.create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_property(control, "modulate:a", 1.0, duration).set_trans(Tween.TRANS_SINE)
