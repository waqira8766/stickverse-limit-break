class_name BattleHudStyle
extends RefCounted
## Shared palette, type and draw helpers for the battle HUD.
## Presentation-only: nothing here reads or writes simulation state.

const CREAM := Color(0.9686, 0.9412, 0.8745)
const CREAM_DIM := Color(0.9686, 0.9412, 0.8745, 0.56)
const CREAM_FAINT := Color(0.9686, 0.9412, 0.8745, 0.2)
const INK := Color(0.043, 0.035, 0.051)
const PANEL := Color(0.071, 0.063, 0.078)
const PANEL_SOFT := Color(0.071, 0.063, 0.078, 0.72)
const TRACK := Color(0.9686, 0.9412, 0.8745, 0.12)
const VERMILION := Color(0.878, 0.267, 0.153)
const LOW_HEALTH := Color(1.0, 0.239, 0.141)
const SUN := Color(1.0, 0.812, 0.361)
const VOID := Color(0.482, 0.361, 1.0)
const P1_TONE := Color(0.878, 0.267, 0.153)
const P2_TONE := Color(0.51, 0.443, 1.0)
const ENERGY := Color(0.329, 0.839, 1.0)
const GHOST := Color(0.9686, 0.9412, 0.8745, 0.9)

## Four special slots plus ultimate/transform. Colors are procedural, not assets.
const SLOT_TONES: Array[Color] = [
	Color(1.0, 0.478, 0.235),
	Color(0.247, 0.816, 0.788),
	Color(0.69, 0.514, 1.0),
	Color(1.0, 0.302, 0.427),
]


static func font() -> Font:
	var f: Font = ThemeDB.fallback_font
	if f == null:
		f = ThemeDB.get_default_theme().default_font
	return f


static func text_width(text: String, font_size: int) -> float:
	return font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


static func baseline(top: float, font_size: int) -> float:
	return top + font().get_ascent(font_size)


static func draw_text(
	ci: CanvasItem,
	pos: Vector2,
	text: String,
	font_size: int,
	color: Color,
	align: int = HORIZONTAL_ALIGNMENT_LEFT,
	width: float = -1.0
) -> void:
	ci.draw_string(font(), pos, text, align, width, font_size, color)


static func draw_text_outlined(
	ci: CanvasItem,
	pos: Vector2,
	text: String,
	font_size: int,
	color: Color,
	outline: Color,
	outline_size: int = 3,
	align: int = HORIZONTAL_ALIGNMENT_LEFT,
	width: float = -1.0
) -> void:
	ci.draw_string_outline(font(), pos, text, align, width, font_size, outline_size, outline)
	ci.draw_string(font(), pos, text, align, width, font_size, color)


static func tone_color(tone: String) -> Color:
	match tone:
		"hero":
			return VERMILION
		"void":
			return VOID
		"danger":
			return LOW_HEALTH
		_:
			return CREAM


static func hex(value: Variant, fallback: Color) -> Color:
	if value == null:
		return fallback
	var text := str(value).strip_edges()
	if text.is_empty():
		return fallback
	return Color.from_string(text, fallback)


static func slot_tone(index: int, accent: Color, glow: Color) -> Color:
	match index:
		4:
			return SUN
		5:
			return glow
		_:
			return SLOT_TONES[clampi(index, 0, SLOT_TONES.size() - 1)]


## Deterministic lateral offsets for the floating damage pool (no RNG needed).
static func damage_drift(seq: int) -> float:
	var pattern: Array[float] = [-16.0, -6.0, 2.0, 10.0, 17.0, -11.0, 6.0]
	return pattern[seq % pattern.size()]
