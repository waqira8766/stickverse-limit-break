class_name BattleHudSide
extends Control
## One fighter's HUD lane: plate (sigil, tag, name, round pips, form timer),
## health bar, KI meter, EN meter, six ability slots and a charge indicator.
## Reads a fighter state Dictionary; never writes simulation state.

const Style := preload("res://scripts/ui/hud/hud_style.gd")
const HealthBar := preload("res://scripts/ui/hud/hud_health_bar.gd")
const MeterBar := preload("res://scripts/ui/hud/hud_meter_bar.gd")
const SpecialSlot := preload("res://scripts/ui/hud/hud_special_slot.gd")
const Combo := preload("res://scripts/ui/hud/hud_combo.gd")

const DEFAULT_FORM_TICKS := 720.0

var side_index := 0
var mirror := false
var compact := false

# Presentation state (read by the HUD test through snapshot()).
var fighter_name := "P1"
var tag_text := "P1 · CHALLENGER"
var form_short := ""
var form_seconds := 0
var form_ratio := 0.0
var rounds_won := 0
var rounds_to_win := 2
var transformed := false
var ko := false
var low := false
var charging := false
var charge_ratio := 0.5
var accent := Style.P1_TONE
var glow := Style.SUN
var match_winner := false

# Delayed-damage bookkeeping (exact TS easing constants live in advance()).
var hp_target := 1.0
var hp_shown := 1.0
var hp_ghost := 1.0
var hurt_pause := 0.0
var meter := 0.0
var energy := 0.0

var hp_bar: BattleHudHealthBar
var meter_bar: BattleHudMeterBar
var energy_bar: BattleHudMeterBar
var combo: BattleHudCombo
var slots: Array[BattleHudSpecialSlot] = []

var _pulse := 0.0
var _plate_flash := 0.0
var _form_flash := 0.0
var _guard_flash := 0.0
var _guard_label := ""
var _built := false


func _init() -> void:
	_build()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	layout_children()


func _build() -> void:
	if _built:
		return
	_built = true
	hp_bar = HealthBar.new()
	hp_bar.name = "HealthBar"
	add_child(hp_bar)
	meter_bar = MeterBar.new()
	meter_bar.name = "MeterBar"
	meter_bar.label_text = "KI"
	meter_bar.accent = Style.SUN
	add_child(meter_bar)
	energy_bar = MeterBar.new()
	energy_bar.name = "EnergyBar"
	energy_bar.label_text = "EN"
	energy_bar.accent = Style.ENERGY
	energy_bar.segments = 5
	add_child(energy_bar)
	for i in 6:
		var slot := SpecialSlot.new()
		slot.name = "Slot%d" % i
		add_child(slot)
		slots.append(slot)
	combo = Combo.new()
	combo.name = "Combo"
	add_child(combo)


func configure_side(index: int) -> void:
	side_index = index
	mirror = index == 1
	# Side-default accents so P2 reads as its own colour before any
	# state-provided theme/accent override lands (apply_state may re-tint).
	accent = Style.P2_TONE if index == 1 else Style.P1_TONE
	tag_text = "P%d · CHALLENGER" % (index + 1)
	if _built:
		for i in 6:
			slots[i].mirror = mirror
		combo.mirror = mirror
		queue_redraw()
		layout_children()


func apply_state(state: Dictionary, rounds_needed: int) -> void:
	if not _built:
		_build()
	rounds_to_win = maxi(1, rounds_needed)

	var next_name := _first_string(state, ["name", "fighter_name"])
	if next_name.is_empty():
		var raw_id := _first_string(state, ["id", "fighter_id"])
		next_name = raw_id.to_upper() if not raw_id.is_empty() else "P%d" % (side_index + 1)
	fighter_name = next_name

	var next_tag := _first_string(state, ["tag", "title"])
	tag_text = next_tag if not next_tag.is_empty() else "P%d · CHALLENGER" % (side_index + 1)

	var theme: Variant = state.get("theme")
	if theme is Dictionary:
		accent = Style.hex((theme as Dictionary).get("primary", null), accent)
		glow = Style.hex((theme as Dictionary).get("glow", null), glow)
	accent = Style.hex(state.get("accent", null), accent)
	glow = Style.hex(state.get("glow", state.get("aura", null)), glow)

	var max_hp := float(state.get("max_health", 1000.0))
	if max_hp <= 0.0:
		max_hp = 1000.0
	var hp := clampf(float(state.get("health", max_hp)) / max_hp, 0.0, 1.0)
	_set_health_target(hp)
	low = hp <= 0.25 and hp > 0.0

	meter = clampf(float(state.get("meter", 0.0)), 0.0, float(SimConst.Fight.ULTIMATE_COST))
	meter_bar.set_value(meter / 100.0, "%02d" % int(round(meter)), meter >= float(SimConst.Fight.ULTIMATE_COST))
	energy = _read_energy(state)
	energy_bar.set_value(energy, "%d%%" % int(round(energy * 100.0)), false)

	rounds_won = clampi(int(state.get("rounds_won", rounds_won)), 0, rounds_to_win)

	var sim_state := str(state.get("state", "idle"))
	ko = sim_state == "ko"
	charging = sim_state == "charge" or bool(state.get("charging", false))
	charge_ratio = clampf(float(state.get("charge", state.get("charge_ratio", 0.5))), 0.0, 1.0)

	var ticks_left := float(state.get("transform_ticks_left", 0.0))
	var form_total := maxf(1.0, float(state.get("form_duration_ticks", DEFAULT_FORM_TICKS)))
	form_short = _first_string(state, ["form_short", "form_name", "form"])
	transformed = (
		bool(state.get("transformed", false))
		or ticks_left > 0.0
		or (not form_short.is_empty() and int(state.get("form_index", 0)) > 0)
	)
	if transformed and form_short.is_empty():
		form_short = "LIMIT BREAK"
	form_seconds = int(ceil(ticks_left / 60.0)) if ticks_left > 0.0 else 0
	form_ratio = clampf(ticks_left / form_total, 0.0, 1.0)

	_apply_cooldowns(state)
	_apply_combo(state)

	hp_bar.accent = accent
	hp_bar.low = low
	hp_bar.ko = ko
	meter_bar.accent = Style.SUN
	energy_bar.accent = Style.ENERGY
	queue_redraw()


func _read_energy(state: Dictionary) -> float:
	if state.has("energy_ratio"):
		return clampf(float(state["energy_ratio"]), 0.0, 1.0)
	var value := float(state.get("energy", 0.0))
	var max_energy := float(state.get("max_energy", 0.0))
	if max_energy > 0.0:
		return clampf(value / max_energy, 0.0, 1.0)
	if value > 1.5:
		return clampf(value / 100.0, 0.0, 1.0)
	return clampf(value, 0.0, 1.0)


func _apply_combo(state: Dictionary) -> void:
	if not state.has("combo_hits"):
		return
	var hits := int(state.get("combo_hits", 0))
	if hits >= 2:
		combo.arm(hits, float(state.get("combo_damage", combo.damage)))
	else:
		combo.release()


func _apply_cooldowns(state: Dictionary) -> void:
	var raw_cooldowns: Variant = state.get("cooldowns")
	var raw_specials: Variant = state.get("specials")
	var cooldown_list: Array = raw_cooldowns if raw_cooldowns is Array else []
	var special_list: Array = raw_specials if raw_specials is Array else []

	for i in 4:
		var remaining := 0.0
		var total := 1.0
		var cost := 0.0
		if i < cooldown_list.size():
			var entry: Variant = cooldown_list[i]
			if entry is Dictionary:
				remaining = float((entry as Dictionary).get("remaining", 0.0))
				total = float((entry as Dictionary).get("total", (entry as Dictionary).get("cooldown", 1.0)))
				cost = float((entry as Dictionary).get("cost", 0.0))
			else:
				remaining = float(entry)
		if i < special_list.size():
			var spec: Variant = special_list[i]
			if spec is Dictionary:
				var spec_dict := spec as Dictionary
				cost = float(spec_dict.get("cost", cost))
				if total <= 1.0:
					total = float(spec_dict.get("cooldown", spec_dict.get("cooldown_ticks", total)))
				if cooldown_list.is_empty():
					remaining = float(spec_dict.get("remaining", 0.0))
		if cooldown_list.is_empty():
			var id_key := "s%d" % i
			remaining = float(state.get("cooldown_%s" % id_key, state.get("cooldown_%d" % i, 0.0)))
			total = float(state.get("cooldown_total_%s" % id_key, maxf(1.0, remaining)))
			cost = float(state.get("cost_%s" % id_key, cost))
		var slot := slots[i]
		slot.mirror = mirror
		slot.compact = compact
		slot.configure(i, "s%d" % i, "special", Style.slot_tone(i, accent, glow))
		slot.set_status(remaining, maxf(1.0, total), meter, cost)

	var ultimate_slot := slots[4]
	var ult_remaining := float(state.get("ultimate_cooldown", state.get("ult_cooldown", 0.0)))
	if cooldown_list.size() > 4 and cooldown_list[4] is Dictionary:
		ult_remaining = float((cooldown_list[4] as Dictionary).get("remaining", ult_remaining))
	ultimate_slot.mirror = mirror
	ultimate_slot.compact = compact
	ultimate_slot.configure(4, "ult", "ultimate", Style.SUN)
	ultimate_slot.set_status(ult_remaining, SimConst.Fight.ULTIMATE_COOLDOWN, meter, float(SimConst.Fight.ULTIMATE_COST))

	var form_slot := slots[5]
	var form_active := transformed and form_seconds > 0
	form_slot.mirror = mirror
	form_slot.compact = compact
	form_slot.configure(5, "form", "transform", glow)
	form_slot.set_status(
		form_seconds * 60.0 if form_active else 0.0,
		maxf(1.0, float(state.get("form_duration_ticks", DEFAULT_FORM_TICKS))),
		meter,
		float(SimConst.Fight.TRANSFORM_METER_COST),
		form_active
	)


func _set_health_target(target: float) -> void:
	if target > hp_target + 0.0001:
		hp_target = target
		hp_shown = target
		hp_ghost = target
		hurt_pause = 0.0
	elif target < hp_target - 0.0001:
		hp_target = target
		hurt_pause = 0.12
		hp_bar.flash()
	else:
		hp_target = target


func snap_health() -> void:
	hp_shown = hp_target
	hp_ghost = hp_target
	hurt_pause = 0.0
	if _built:
		hp_bar.set_values(hp_shown, hp_ghost)


func flash_hit() -> void:
	_plate_flash = 1.0
	if _built:
		hp_bar.flash()
	queue_redraw()


func flash_guard() -> void:
	_guard_label = "GUARD"
	_guard_flash = 1.0
	queue_redraw()


func flash_parry() -> void:
	_guard_label = "PARRY"
	_guard_flash = 1.2
	queue_redraw()


func flash_transform() -> void:
	_form_flash = 1.0
	queue_redraw()


func set_combo_event(hits: int, damage: float) -> void:
	if _built:
		combo.arm(hits, damage)


func release_combo() -> void:
	if _built:
		combo.release()


func set_match_winner(is_winner: bool) -> void:
	match_winner = is_winner
	queue_redraw()


func advance(delta: float) -> void:
	if not _built:
		return
	# Exact TS delayed-damage port: fast fill, 0.12 s pause, slow spring ghost.
	if absf(hp_target - hp_shown) > 0.0006:
		hp_shown += (hp_target - hp_shown) * (1.0 - exp(-delta * 13.0))
	else:
		hp_shown = hp_target
	if hurt_pause > 0.0:
		hurt_pause = maxf(0.0, hurt_pause - delta)
	elif absf(hp_shown - hp_ghost) > 0.0012:
		hp_ghost += (hp_shown - hp_ghost) * (1.0 - exp(-delta * 3.8))
	else:
		hp_ghost = hp_shown
	hp_bar.set_values(hp_shown, hp_ghost)
	hp_bar.advance(delta)
	meter_bar.advance(delta)
	energy_bar.advance(delta)
	for slot in slots:
		slot.advance(delta)
	combo.advance(delta)

	_pulse = fmod(_pulse + delta * 2.2, TAU)
	_plate_flash = maxf(0.0, _plate_flash - delta * 4.0)
	_form_flash = maxf(0.0, _form_flash - delta * 1.6)
	_guard_flash = maxf(0.0, _guard_flash - delta * 1.6)
	queue_redraw()


func form_text() -> String:
	if not transformed:
		return ""
	if form_short.is_empty():
		return "LIMIT BREAK"
	if form_seconds > 0:
		return "%s %ds" % [form_short, form_seconds]
	return form_short


func _plate_height() -> float:
	return 46.0 if compact else 62.0


func _health_height() -> float:
	return 12.0 if compact else 17.0


func _meter_height() -> float:
	return 15.0 if compact else 18.0


func _energy_height() -> float:
	return 11.0 if compact else 13.0


func _slot_height() -> float:
	return 34.0 if compact else 48.0


func content_height() -> float:
	return (
		_plate_height()
		+ 6.0
		+ _health_height()
		+ 4.0
		+ _meter_height()
		+ 3.0
		+ _energy_height()
		+ 4.0
		+ _slot_height()
		+ 10.0
	)


func layout_children() -> void:
	if not _built:
		return
	var w := size.x
	var y := _plate_height() + 6.0
	var hp_h := _health_height()
	hp_bar.position = Vector2(0.0, y)
	hp_bar.size = Vector2(w, hp_h)
	hp_bar.mirror = mirror
	hp_bar.queue_redraw()
	y += hp_h + 4.0
	var meter_h := _meter_height()
	meter_bar.position = Vector2(0.0, y)
	meter_bar.size = Vector2(w, meter_h)
	meter_bar.mirror = mirror
	meter_bar.compact = compact
	y += meter_h + 3.0
	var energy_h := _energy_height()
	energy_bar.position = Vector2(0.0, y)
	energy_bar.size = Vector2(w, energy_h)
	energy_bar.mirror = mirror
	energy_bar.compact = compact
	y += energy_h + 4.0
	var slot_h := _slot_height()
	var gap := 4.0 if compact else 6.0
	var slot_w := maxf(18.0, (w - gap * 5.0) / 6.0)
	for i in 6:
		var slot := slots[i]
		slot.position = Vector2(float(i) * (slot_w + gap), y)
		slot.size = Vector2(slot_w, slot_h)
		slot.mirror = mirror
		slot.compact = compact
	combo.compact = compact
	combo.mirror = mirror
	queue_redraw()


func place_combo(rect: Rect2) -> void:
	if not _built:
		return
	combo.position = rect.position
	combo.size = rect.size


func combo_rect() -> Rect2:
	if not _built:
		return Rect2()
	return Rect2(combo.position, combo.size)


func snapshot() -> Dictionary:
	var slot_states: Array[String] = []
	for slot in slots:
		slot_states.append(slot.state_text())
	return {
		"name": fighter_name,
		"tag": tag_text,
		"hp": hp_shown,
		"hp_target": hp_target,
		"ghost": hp_ghost,
		"meter": meter,
		"meter_text": meter_bar.readout if _built else "0",
		"energy": energy,
		"form": form_text(),
		"form_seconds": form_seconds,
		"rounds_won": rounds_won,
		"combo_hits": combo.active_hits() if _built else 0,
		"combo_live": combo.is_live() if _built else false,
		"ultimate_ready": slots[4].is_ready() if _built and slots.size() > 4 else false,
		"transformed": transformed,
		"ko": ko,
		"charging": charging,
		"slot_states": slot_states,
		"height": content_height(),
	}


func _first_string(state: Dictionary, keys: Array) -> String:
	for key in keys:
		if not state.has(key):
			continue
		var value: Variant = state[key]
		if value == null:
			continue
		var text := str(value).strip_edges()
		if not text.is_empty():
			return text
	return ""


func _draw() -> void:
	if not _built:
		return
	var w := size.x
	var plate_h := _plate_height()
	if w <= 0.0 or plate_h <= 0.0:
		return
	var cut := minf(14.0, w * 0.08)
	var plate := PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(w, 0.0),
		Vector2(w - cut, plate_h),
		Vector2(0.0, plate_h),
	])
	if mirror:
		plate = PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(w, 0.0),
			Vector2(w, plate_h),
			Vector2(cut, plate_h),
		])
	draw_colored_polygon(plate, Color(Style.PANEL, 0.95))
	draw_colored_polygon(PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(w, 0.0),
		Vector2(w, plate_h * 0.5),
		Vector2(0.0, plate_h * 0.5),
	]), Color(1.0, 1.0, 1.0, 0.03))

	var accent_x := w - (w - cut) if mirror else 0.0
	draw_rect(Rect2(accent_x, 0.0, w - cut, 2.0), Color(accent, 0.9))

	if _plate_flash > 0.0:
		draw_colored_polygon(plate, Color(1.0, 1.0, 1.0, 0.14 * _plate_flash))
	draw_rect(Rect2(0.0, 0.0, w, plate_h), Color(Style.CREAM, 0.14), false, 1.0)
	if match_winner:
		draw_rect(Rect2(0.0, 0.0, w, plate_h), Color(Style.SUN, 0.7), false, 2.0)

	var sigil_size := 30.0 if compact else 42.0
	var sigil_x := w - sigil_size - 6.0 if mirror else 6.0
	var sigil_y := (plate_h - sigil_size) * 0.5
	draw_colored_polygon(PackedVector2Array([
		Vector2(sigil_x, sigil_y + 4.0),
		Vector2(sigil_x + sigil_size * 0.5, sigil_y),
		Vector2(sigil_x + sigil_size, sigil_y + 4.0),
		Vector2(sigil_x + sigil_size - 4.0, sigil_y + sigil_size),
		Vector2(sigil_x + 4.0, sigil_y + sigil_size),
	]), Color(Style.CREAM, 0.06))
	draw_rect(Rect2(sigil_x, sigil_y + 4.0, sigil_size, sigil_size - 4.0), Color(Style.CREAM, 0.16), false, 1.0)
	_draw_sigil(Vector2(sigil_x + sigil_size * 0.5, sigil_y + sigil_size * 0.5), sigil_size * 0.3)

	var text_x := sigil_x + sigil_size + 8.0
	var text_align := HORIZONTAL_ALIGNMENT_LEFT
	var text_right := w - 8.0
	if mirror:
		text_x = 0.0
		text_align = HORIZONTAL_ALIGNMENT_RIGHT
		text_right = sigil_x - 8.0
	var tag_size := 7
	var tag_width := maxf(20.0, text_right - text_x)
	Style.draw_text(
		self,
		Vector2(text_x, 5.0 + Style.font().get_ascent(tag_size)),
		tag_text.to_upper(),
		tag_size,
		Color(Style.CREAM, 0.56),
		text_align,
		tag_width
	)

	var name_size := 18 if compact else 25
	var name_color := Style.CREAM if not ko else Color(Style.CREAM, 0.4)
	var name_baseline := plate_h - (10.0 if compact else 12.0)
	Style.draw_text_outlined(
		self,
		Vector2(text_x, name_baseline),
		fighter_name.to_upper(),
		name_size,
		name_color,
		Color(0.043, 0.035, 0.051, 0.55),
		2,
		text_align,
		tag_width
	)

	var pip_w := 12.0 if compact else 15.0
	var pip_h := 3.0 if compact else 4.0
	var pip_gap := 3.0
	var pip_total := float(rounds_to_win) * pip_w + float(maxi(0, rounds_to_win - 1)) * pip_gap
	var pip_x := w - cut - 8.0 - pip_total
	if mirror:
		pip_x = cut + 8.0
	var pip_y := plate_h - pip_h - 6.0
	for i in rounds_to_win:
		var px := pip_x + float(i) * (pip_w + pip_gap)
		var pip := PackedVector2Array([
			Vector2(px + 2.0, pip_y),
			Vector2(px + pip_w, pip_y),
			Vector2(px + pip_w - 2.0, pip_y + pip_h),
			Vector2(px, pip_y + pip_h),
		])
		draw_colored_polygon(pip, glow if i < rounds_won else Color(Style.CREAM, 0.18))

	var label := ""
	var label_color := glow
	if _guard_flash > 0.0:
		label = _guard_label
		label_color = Color(Style.SUN, clampf(_guard_flash, 0.0, 1.0))
	elif transformed:
		label = form_text()
		if _form_flash > 0.0:
			label_color = Color(glow, 0.6 + 0.4 * (0.5 + 0.5 * sin(_pulse * 2.0)))
	if not label.is_empty():
		var form_size := 7 if compact else 8
		Style.draw_text(
			self,
			Vector2(text_x, 5.0 + Style.font().get_ascent(form_size)),
			label,
			form_size,
			label_color,
			text_align,
			tag_width
		)
		if transformed and _guard_flash <= 0.0 and form_ratio > 0.0:
			var bar_w := minf(tag_width, 64.0)
			var bar_x := text_x if not mirror else text_right - bar_w
			draw_rect(Rect2(bar_x, 15.0, bar_w, 2.0), Color(Style.CREAM, 0.14))
			draw_rect(Rect2(bar_x, 15.0, bar_w * form_ratio, 2.0), Color(glow, 0.7))

	var charge_y := plate_h + 6.0 + _health_height() + 4.0 + _meter_height() + 3.0 + _energy_height() + 4.0 + _slot_height() + 3.0
	var charge_label_size := 6
	var charge_text := "CHARGING" if charging else "CHARGE"
	Style.draw_text(
		self,
		Vector2(0.0, charge_y + Style.font().get_ascent(charge_label_size)),
		charge_text,
		charge_label_size,
		Color(Style.ENERGY, 0.8 if charging else 0.28)
	)
	var track_x := 42.0
	var track_w := maxf(6.0, w - track_x - 2.0)
	var track_h := 3.0
	draw_rect(Rect2(track_x, charge_y + 2.0, track_w, track_h), Color(Style.CREAM, 0.1))
	if charging:
		var fill := clampf(charge_ratio, 0.0, 1.0)
		var fill_w := track_w * fill
		var fill_x := track_x + track_w - fill_w if mirror else track_x
		draw_rect(Rect2(fill_x, charge_y + 2.0, fill_w, track_h), Color(Style.ENERGY, 0.85))


func _draw_sigil(center: Vector2, radius: float) -> void:
	var color := Color(glow, 0.9)
	draw_circle(center + Vector2(0.0, -radius * 0.7), radius * 0.3, color)
	var neck := center + Vector2(0.0, -radius * 0.36)
	var hip := center + Vector2(0.0, radius * 0.35)
	draw_line(neck, hip, color, 1.8)
	draw_line(neck, center + Vector2(-radius * 0.85, radius * 0.1), color, 1.6)
	draw_line(neck, center + Vector2(radius * 0.85, -radius * 0.1), color, 1.6)
	draw_line(hip, center + Vector2(-radius * 0.65, radius), color, 1.6)
	draw_line(hip, center + Vector2(radius * 0.65, radius), color, 1.6)
	draw_line(center + Vector2(-radius * 0.85, radius * 0.1), center + Vector2(radius * 0.85, -radius * 0.1), Color(accent, 0.4), 1.0)
