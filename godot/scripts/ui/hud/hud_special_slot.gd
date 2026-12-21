class_name BattleHudSpecialSlot
extends Control
## One procedural ability slot: stylized colored diamond, roman key badge,
## radial cooldown ring plus a bottom-up countdown wipe. Slot ids are s0..s3,
## then "ult" and "form". No textures or external icons.

const Style := preload("res://scripts/ui/hud/hud_style.gd")

const ROMAN: Array[String] = ["I", "II", "III", "IV"]

var slot_index := 0
var slot_id := "s0"
var kind := "special"  # special | ultimate | transform
var cooldown := 0.0    # ticks remaining
var cooldown_total := 1.0
var cost := 0.0        # meter price (specials / ult / transform)
var meter := 0.0       # fighter KI, drives RDY vs KI
var active := false    # transform duration running
var accent := Style.SUN
var mirror := false
var compact := false
var available := true

var _pulse := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func configure(index: int, id: String, slot_kind: String, tone: Color) -> void:
	if slot_index == index and slot_id == id and kind == slot_kind and accent == tone:
		return
	slot_index = index
	slot_id = id
	kind = slot_kind
	accent = tone
	queue_redraw()


func set_status(remaining: float, total: float, current_meter: float, price: float, is_active: bool = false) -> void:
	var next_remaining := maxf(0.0, remaining)
	var next_total := maxf(1.0, total)
	var next_meter := maxf(0.0, current_meter)
	var next_active := is_active
	if (
		is_equal_approx(next_remaining, cooldown)
		and is_equal_approx(next_total, cooldown_total)
		and is_equal_approx(next_meter, meter)
		and is_equal_approx(price, cost)
		and next_active == active
	):
		return
	cooldown = next_remaining
	cooldown_total = next_total
	meter = next_meter
	cost = maxf(0.0, price)
	active = next_active
	queue_redraw()


func progress() -> float:
	if cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - cooldown / maxf(1.0, cooldown_total), 0.0, 1.0)


func is_ready() -> bool:
	if not available or active:
		return false
	if cooldown > 0.0:
		return false
	match kind:
		"ultimate":
			return meter >= SimConst.Fight.ULTIMATE_COST
		"transform":
			return meter >= cost and cost > 0.0
		_:
			return meter >= cost


func state_text() -> String:
	if not available:
		return "—"
	if active:
		return "%ds" % int(ceil(cooldown / 60.0))
	if cooldown > 0.0:
		return "%ds" % int(ceil(cooldown / 60.0))
	if kind == "ultimate":
		return "RDY" if meter >= SimConst.Fight.ULTIMATE_COST else "KI"
	if kind == "transform":
		return "RDY" if meter >= cost and cost > 0.0 else "KI"
	return "RDY" if meter >= cost else "KI"


func advance(delta: float) -> void:
	if active or cooldown > 0.0 or is_ready():
		_pulse = fmod(_pulse + delta * 4.0, TAU)
		queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var cut := minf(8.0, w * 0.2)
	var body := PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(w, 0.0),
		Vector2(w, h - cut),
		Vector2(w - cut, h),
		Vector2(0.0, h),
	])
	var ready := is_ready()
	draw_colored_polygon(body, Color(Style.PANEL, 0.86 if available else 0.45))

	var strip_x := w - 2.0 if mirror else 0.0
	draw_rect(Rect2(strip_x, 0.0, 2.0, h), Color(accent, 0.55 if available else 0.2))

	if cooldown > 0.0 and not active:
		var wipe := h * (1.0 - progress())
		draw_rect(Rect2(0.0, h - wipe, w, wipe), Color(0.03, 0.02, 0.04, 0.62))

	var center := Vector2(w * 0.5, h * 0.52)
	var radius := minf(w, h) * 0.2
	var icon_color := accent
	if not available:
		icon_color = Color(Style.CREAM, 0.18)
	elif active:
		icon_color = accent.lightened(0.2)
	elif cooldown > 0.0:
		icon_color = accent.darkened(0.4)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0.0, -radius),
		center + Vector2(radius, 0.0),
		center + Vector2(0.0, radius),
		center + Vector2(-radius, 0.0),
	]), icon_color)
	_draw_glyph(center, radius * 0.58, Color(Style.INK, 0.9))

	var ring_radius := minf(w, h) * 0.34
	if active:
		var active_ratio := clampf(cooldown / maxf(1.0, cooldown_total), 0.0, 1.0)
		if active_ratio > 0.0:
			draw_arc(center, ring_radius, -PI * 0.5, -PI * 0.5 + TAU * active_ratio, 22, Color(accent, 0.9), 1.5, true)
	elif cooldown > 0.0:
		draw_arc(center, ring_radius, -PI * 0.5, -PI * 0.5 + TAU * progress(), 22, Color(accent, 0.85), 1.5, true)
	elif ready:
		var pulse := 0.45 + 0.4 * (0.5 + 0.5 * sin(_pulse))
		draw_arc(center, ring_radius, 0.0, TAU, 22, Color(accent, pulse), 1.5, true)

	var border := Color(Style.CREAM, 0.18)
	if not available:
		border = Color(Style.CREAM, 0.08)
	elif ready:
		border = accent
	elif cooldown > 0.0:
		border = Color(Style.CREAM, 0.24)
	draw_rect(Rect2(0.0, 0.0, w, h), border, false, 1.0)
	if ready:
		var glow := 0.3 + 0.3 * (0.5 + 0.5 * sin(_pulse))
		draw_rect(Rect2(0.0, 0.0, w, h), Color(accent, glow), false, 1.0)

	var key_size := 7 if compact else 8
	var meta_size := 6 if compact else 7
	var key_x := 3.0
	if mirror:
		key_x = w - Style.text_width(ROMAN[clampi(slot_index, 0, 3)], key_size) - 3.0
	Style.draw_text(self, Vector2(key_x, 2.0 + Style.font().get_ascent(key_size)), _key_label(), key_size, Color(Style.CREAM, 0.42))
	Style.draw_text(
		self,
		Vector2(3.0, h - 2.0 - Style.font().get_descent(meta_size)),
		_cost_label(),
		meta_size,
		Color(Style.CREAM, 0.55)
	)
	var state := state_text()
	var state_x := w - Style.text_width(state, meta_size) - 3.0
	if mirror:
		state_x = 3.0
	var state_color := Color(Style.CREAM, 0.55)
	if ready:
		state_color = accent
	elif cooldown > 0.0:
		state_color = Color(Style.CREAM, 0.72)
	elif available:
		state_color = Color(Style.VERMILION, 0.8)
	Style.draw_text(self, Vector2(state_x, h - 2.0 - Style.font().get_descent(meta_size)), state, meta_size, state_color)


func _key_label() -> String:
	if kind == "ultimate":
		return "EX"
	if kind == "transform":
		return "TR"
	return ROMAN[clampi(slot_index, 0, 3)]


func _cost_label() -> String:
	if not available:
		return "—"
	if kind == "ultimate":
		return "100"
	if kind == "transform":
		return "%d" % int(round(cost))
	if cost <= 0.0:
		return "0"
	return "%d" % int(round(cost))


func _draw_glyph(center: Vector2, radius: float, color: Color) -> void:
	match slot_id:
		"ult":
			for i in 4:
				var angle := TAU * float(i) / 8.0
				draw_line(center + Vector2(cos(angle), sin(angle)) * radius * 0.25, center + Vector2(cos(angle), sin(angle)) * radius, color, 1.5)
			draw_circle(center, radius * 0.28, color)
		"form":
			draw_line(center + Vector2(0.0, radius), center + Vector2(0.0, -radius), color, 1.6)
			draw_colored_polygon(PackedVector2Array([
				center + Vector2(-radius * 0.6, -radius * 0.25),
				center + Vector2(0.0, -radius),
				center + Vector2(radius * 0.6, -radius * 0.25),
			]), color)
		_:
			match slot_index % 4:
				0:
					draw_polyline(PackedVector2Array([
						center + Vector2(-radius * 0.7, radius * 0.5),
						center + Vector2(-radius * 0.1, -radius * 0.3),
						center + Vector2(radius * 0.15, radius * 0.15),
						center + Vector2(radius * 0.75, -radius * 0.55),
					]), color, 1.8)
				1:
					draw_arc(center, radius * 0.65, 0.0, TAU, 14, color, 1.8, true)
					draw_circle(center, radius * 0.2, color)
				2:
					draw_colored_polygon(PackedVector2Array([
						center + Vector2(0.0, -radius * 0.8),
						center + Vector2(radius * 0.75, radius * 0.55),
						center + Vector2(-radius * 0.75, radius * 0.55),
					]), color)
				_:
					draw_polyline(PackedVector2Array([
						center + Vector2(-radius * 0.65, -radius * 0.45),
						center + Vector2(0.0, 0.0),
						center + Vector2(-radius * 0.65, radius * 0.45),
					]), color, 1.7)
					draw_polyline(PackedVector2Array([
						center + Vector2(radius * 0.65, -radius * 0.45),
						center + Vector2(0.0, 0.0),
						center + Vector2(radius * 0.65, radius * 0.45),
					]), color, 1.7)
