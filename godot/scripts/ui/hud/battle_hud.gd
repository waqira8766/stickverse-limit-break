class_name BattleHud
extends CanvasLayer
## In-battle HUD broadcast layer — port of src/ui/Hud.ts.
##
## Everything animates from events (SvcEvents) plus per-frame reads of the two
## fighter state Dictionaries; nothing here writes simulation state. Bars and
## slots are Control-drawn (polygons, lines, arcs, default font) so the layer
## ships with zero textures. Mobile layout flips between a landscape lane and
## a compact portrait lane from the viewport aspect at _ready and on resize.

const Style := preload("res://scripts/ui/hud/hud_style.gd")
const HudSide := preload("res://scripts/ui/hud/hud_side.gd")
const HudTimer := preload("res://scripts/ui/hud/hud_timer.gd")
const HudAnnounce := preload("res://scripts/ui/hud/hud_announce.gd")
const HudCallout := preload("res://scripts/ui/hud/hud_callout.gd")
const HudDamage := preload("res://scripts/ui/hud/hud_damage_layer.gd")

const PORTRAIT_ASPECT := 1.0
const DEFAULT_ROUND_SECONDS := 99

var _layout_value := "landscape"
var layout: String:
	get:
		return _layout_value
	set(value):
		var next := "portrait" if str(value) == "portrait" else "landscape"
		if next == _layout_value:
			return
		_layout_value = next
		_apply_layout()

@export var auto_layout := true

var _root: Control
var _sides: Array[BattleHudSide] = []
var _timer: BattleHudTimer
var _announce: BattleHudAnnounce
var _callout: BattleHudCallout
var _damage: BattleHudDamageLayer
var _edges: Array[ColorRect] = []

## Autoload resolved at runtime so `-s` harnesses compile without the global.
var _bus = null
var _subscriptions: Array[Callable] = []
var _round := 1
var _match_winner := -1
var _edge_alpha := 0.0
var _edge_tone := Style.P1_TONE
var _forced_size := Vector2.ZERO
var _last_root_size := Vector2.ZERO
var _last_side_height := 0.0


func _init() -> void:
	_build()
	_bind_events()


func _ready() -> void:
	layer = maxi(layer, 10)
	if _root == null:
		_build()
	if _bus == null:
		_bind_events()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()


func _exit_tree() -> void:
	for unsubscribe in _subscriptions:
		if unsubscribe.is_valid():
			unsubscribe.call()
	_subscriptions.clear()


func _process(delta: float) -> void:
	advance(delta)
	if _root == null:
		return
	if _forced_size.x <= 0.0 and _root.size != _last_root_size:
		_last_root_size = _root.size
		_set_layout_from_aspect(_root.size)
		_apply_layout()


func show_hud() -> void:
	visible = true


func hide_hud() -> void:
	visible = false


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _build() -> void:
	if _root != null:
		return
	_root = Control.new()
	_root.name = "HudRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_timer = HudTimer.new()
	_timer.name = "RoundTimer"
	_root.add_child(_timer)

	for i in 2:
		var side := HudSide.new()
		side.name = "Side%d" % (i + 1)
		side.side_index = i
		side.mirror = i == 1
		_root.add_child(side)
		_sides.append(side)
		side.configure_side(i)

	_announce = HudAnnounce.new()
	_announce.name = "Announce"
	_root.add_child(_announce)
	_callout = HudCallout.new()
	_callout.name = "Callout"
	_root.add_child(_callout)
	_damage = HudDamage.new()
	_damage.name = "DamageNumbers"
	_root.add_child(_damage)

	for i in 4:
		var edge := ColorRect.new()
		edge.name = "Edge%d" % i
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.color = Color(Style.P1_TONE, 0.0)
		_root.add_child(edge)
		_edges.append(edge)


# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _set_layout_from_aspect(view_size: Vector2) -> void:
	if not auto_layout:
		return
	var aspect := view_size.x / maxf(view_size.y, 1.0)
	layout = "portrait" if aspect < PORTRAIT_ASPECT else "landscape"


func _on_viewport_resized() -> void:
	if _forced_size.x > 0.0:
		return
	var vp := get_viewport()
	if vp == null:
		return
	_set_layout_from_aspect(vp.get_visible_rect().size)
	_apply_layout()


## Test/preview hook: lay the HUD out for a hypothetical viewport size.
func apply_layout_for_size(view_size: Vector2) -> void:
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	_forced_size = view_size
	_set_layout_from_aspect(view_size)
	_apply_layout()


func clear_forced_size() -> void:
	_forced_size = Vector2.ZERO
	_on_viewport_resized()


func _apply_layout() -> void:
	if _root == null or _sides.size() < 2:
		return
	var view := _forced_size if _forced_size.x > 0.0 else _root.size
	if view.x <= 1.0 or view.y <= 1.0:
		var vp := get_viewport()
		if vp != null:
			view = vp.get_visible_rect().size
	if view.x <= 1.0 or view.y <= 1.0:
		return
	var w := view.x
	var h := view.y
	var portrait := _layout_value == "portrait"

	_sides[0].compact = portrait
	_sides[1].compact = portrait
	_sides[0].layout_children()
	_sides[1].layout_children()
	var side_h := maxf(_sides[0].content_height(), _sides[1].content_height())

	var margin := clampf(w * 0.02, 8.0, 30.0)
	var top := clampf(h * 0.04, 8.0, 42.0)
	var timer_w := 118.0
	var timer_h := 112.0
	var side_w := minf(w * 0.36, 560.0)
	if portrait:
		margin = clampf(w * 0.02, 8.0, 16.0)
		top = clampf(h * 0.012, 6.0, 14.0)
		timer_w = clampf(w * 0.19, 66.0, 84.0)
		timer_h = clampf(h * 0.125, 84.0, 112.0)
		side_w = clampf((w - margin * 2.0 - timer_w - 16.0) * 0.5, 88.0, 220.0)
	else:
		timer_w = clampf(w * 0.09, 96.0, 124.0)
		timer_h = clampf(h * 0.16, 84.0, 118.0)

	var side0_pos := Vector2(margin, top)
	var side1_pos := Vector2(w - margin - side_w, top)
	for i in 2:
		var side := _sides[i]
		side.position = side0_pos if i == 0 else side1_pos
		side.size = Vector2(side_w, side_h)
		side.layout_children()

	_timer.position = Vector2((w - timer_w) * 0.5, top)
	_timer.size = Vector2(timer_w, timer_h)

	var combo_w := minf(side_w * 0.66, 220.0)
	var combo_h := 104.0
	var combo_gap := 18.0 if not portrait else 26.0
	if portrait:
		combo_w = minf(side_w * 1.02, 168.0)
		combo_h = 96.0
	var combo_y := top + side_h + combo_gap
	_sides[0].place_combo(Rect2(Vector2(0.0, combo_y - side0_pos.y), Vector2(combo_w, combo_h)))
	_sides[1].place_combo(Rect2(Vector2(side_w - combo_w, combo_y - side1_pos.y), Vector2(combo_w, combo_h)))

	var announce_y := h * 0.3 if portrait else h * 0.28
	var announce_h := h * 0.16 if portrait else h * 0.24
	_announce.position = Vector2(0.0, announce_y)
	_announce.size = Vector2(w, announce_h)

	var callout_w := minf(w * 0.68, 380.0)
	_callout.position = Vector2((w - callout_w) * 0.5, h * (0.235 if portrait else 0.19))
	_callout.size = Vector2(callout_w, 44.0)

	_damage.position = Vector2.ZERO
	_damage.size = Vector2(w, h)

	var thickness := clampf(minf(w, h) * 0.008, 3.0, 8.0)
	_edges[0].position = Vector2.ZERO
	_edges[0].size = Vector2(w, thickness)
	_edges[1].position = Vector2(0.0, h - thickness)
	_edges[1].size = Vector2(w, thickness)
	_edges[2].position = Vector2.ZERO
	_edges[2].size = Vector2(thickness, h)
	_edges[3].position = Vector2(w - thickness, 0.0)
	_edges[3].size = Vector2(thickness, h)
	_apply_edge_color()

	_last_root_size = _root.size
	_last_side_height = side_h


func _apply_edge_color() -> void:
	var tint := Color(_edge_tone, clampf(_edge_alpha, 0.0, 1.0) * 0.85)
	for edge in _edges:
		edge.color = tint


# ---------------------------------------------------------------------------
# Per-frame state ingestion
# ---------------------------------------------------------------------------

func update(p1_state: Dictionary, p2_state: Dictionary, battle: Dictionary = {}) -> void:
	if _root == null:
		return
	var state_a: Dictionary = p1_state if p1_state != null else {}
	var state_b: Dictionary = p2_state if p2_state != null else {}
	var round := int(battle.get("round", _round))
	var rounds_needed := int(battle.get("rounds_to_win", SimConst.Fight.ROUNDS_TO_WIN))
	var phase := str(battle.get("phase", "fight"))
	if phase.is_empty():
		phase = "fight"
	var paused := bool(battle.get("paused", false))
	var cinematic := bool(battle.get("cinematic", false))

	if round != _round:
		_on_round_changed(round)

	_sides[0].apply_state(state_a, rounds_needed)
	_sides[1].apply_state(state_b, rounds_needed)

	var seconds := _read_seconds(battle)
	_timer.set_state(seconds, round, _phase_text(phase, cinematic, paused), seconds <= 10)

	if absf(_sides[0].content_height() - _last_side_height) > 0.5:
		_apply_layout()


func _read_seconds(battle: Dictionary) -> int:
	if battle.has("round_time_seconds"):
		return clampi(int(ceil(float(battle["round_time_seconds"]))), 0, DEFAULT_ROUND_SECONDS)
	if battle.has("round_timer_ticks") or battle.has("roundTimerTicks"):
		var ticks := float(battle.get("round_timer_ticks", battle.get("roundTimerTicks", 0.0)))
		return clampi(int(ceil(ticks / 60.0)), 0, DEFAULT_ROUND_SECONDS)
	if battle.has("round_time"):
		var raw := float(battle["round_time"])
		if raw > 200.0:
			return clampi(int(ceil(raw / 60.0)), 0, DEFAULT_ROUND_SECONDS)
		return clampi(int(ceil(raw)), 0, DEFAULT_ROUND_SECONDS)
	return DEFAULT_ROUND_SECONDS


func _phase_text(phase: String, cinematic: bool, paused: bool) -> String:
	if paused:
		return "PAUSED"
	match phase:
		"intro":
			return "GET READY"
		"fight":
			return "LIMIT BREAK" if cinematic else "FIGHT"
		"roundEnd":
			return "ROUND END"
		"matchEnd":
			return "MATCH END"
		_:
			return "FIGHT"


func _on_round_changed(round_number: int) -> void:
	_round = round_number
	_match_winner = -1
	for side in _sides:
		side.release_combo()
		side.snap_health()
		side.set_match_winner(false)
	_damage.clear()
	_callout.dismiss()


func advance(delta: float) -> void:
	if _root == null:
		return
	for side in _sides:
		side.advance(delta)
	_timer.advance(delta)
	_announce.advance(delta)
	_callout.advance(delta)
	_damage.advance(delta)
	if _edge_alpha > 0.0:
		_edge_alpha = maxf(0.0, _edge_alpha - delta * 2.2)
		_apply_edge_color()


# ---------------------------------------------------------------------------
# Events (SvcEvents)
# ---------------------------------------------------------------------------

func _bind_events() -> void:
	if _bus != null:
		return
	var main_loop := Engine.get_main_loop()
	if main_loop is SceneTree:
		_bus = (main_loop as SceneTree).root.get_node_or_null("SvcEvents")
	if _bus == null:
		push_warning("[BattleHud] SvcEvents autoload missing; HUD renders state only")
		return
	_subscriptions.append(_bus.subscribe(&"hit", _on_hit))
	_subscriptions.append(_bus.subscribe(&"block", _on_block))
	_subscriptions.append(_bus.subscribe(&"parry", _on_parry))
	_subscriptions.append(_bus.subscribe(&"combo", _on_combo))
	_subscriptions.append(_bus.subscribe(&"announce", _on_announce))
	_subscriptions.append(_bus.subscribe(&"roundStart", _on_round_start))
	_subscriptions.append(_bus.subscribe(&"roundEnd", _on_round_end))
	_subscriptions.append(_bus.subscribe(&"matchEnd", _on_match_end))
	_subscriptions.append(_bus.subscribe(&"transform", _on_transform))
	_subscriptions.append(_bus.subscribe(&"ultimateStart", _on_ultimate_start))


func _on_hit(payload: Dictionary) -> void:
	var damage := float(payload.get("damage", 0.0))
	if damage <= 0.0:
		return
	if bool(payload.get("blocked", false)) or bool(payload.get("block", false)):
		return
	if bool(payload.get("parried", false)) or bool(payload.get("parry", false)):
		return
	var target := _defender_index(payload)
	var critical := bool(payload.get("critical", false))
	var impact := str(payload.get("impact", ""))
	var heavy := critical or damage >= 120.0 or impact == "heavy" or impact == "slam"
	_sides[target].flash_hit()
	_damage.spawn(_damage_anchor(target), damage, heavy, critical)
	_edge_tone = Style.P1_TONE if target == 0 else Style.P2_TONE
	_edge_alpha = 0.9
	_apply_edge_color()


func _on_block(payload: Dictionary) -> void:
	_sides[_defender_index(payload)].flash_guard()


func _on_parry(payload: Dictionary) -> void:
	_sides[_defender_index(payload)].flash_parry()
	_callout.show_callout("PARRY", "TURN STOLEN", "parry")


func _on_combo(payload: Dictionary) -> void:
	var index := _index_from_label(str(payload.get("side", "left")), 0)
	_sides[index].set_combo_event(int(payload.get("hits", 0)), float(payload.get("damage", 0.0)))


func _on_announce(payload: Dictionary) -> void:
	var text := str(payload.get("text", ""))
	if text.is_empty():
		return
	_announce.say(
		text,
		str(payload.get("sub", "")),
		str(payload.get("tone", "neutral")),
		int(payload.get("ticks", 90))
	)


func _on_round_start(payload: Dictionary) -> void:
	_on_round_changed(int(payload.get("round", _round + 1)))
	_timer.set_state(DEFAULT_ROUND_SECONDS, _round, "GET READY", false)


func _on_round_end(payload: Dictionary) -> void:
	for side in _sides:
		side.release_combo()
	var winner: Variant = payload.get("winner")
	if typeof(winner) == TYPE_INT or typeof(winner) == TYPE_FLOAT:
		_match_winner = clampi(int(winner), 0, 1)
	else:
		_match_winner = -1


func _on_match_end(payload: Dictionary) -> void:
	var winner: Variant = payload.get("winner")
	_match_winner = clampi(int(winner), 0, 1) if typeof(winner) == TYPE_INT or typeof(winner) == TYPE_FLOAT else -1
	for i in 2:
		_sides[i].set_match_winner(_match_winner == i)


func _on_transform(payload: Dictionary) -> void:
	_sides[_index_from_label(str(payload.get("side", "left")), 0)].flash_transform()


func _on_ultimate_start(payload: Dictionary) -> void:
	var index := _index_from_label(str(payload.get("side", "left")), 0)
	var title := str(payload.get("name", "ULTIMATE"))
	if title.is_empty():
		title = "ULTIMATE"
	_sides[index].flash_transform()
	_callout.show_callout(title, "LIMIT BREAK", "ultimate")


func _defender_index(payload: Dictionary) -> int:
	var defender: Variant = payload.get("defender")
	if typeof(defender) == TYPE_INT or typeof(defender) == TYPE_FLOAT:
		return clampi(int(defender), 0, 1)
	if payload.has("defender_side"):
		return _index_from_label(str(payload["defender_side"]), 1)
	var attacker_side := str(payload.get("attackerSide", payload.get("attacker_side", "")))
	if not attacker_side.is_empty():
		return 1 - _index_from_label(attacker_side, 0)
	var attacker: Variant = payload.get("attacker")
	if typeof(attacker) == TYPE_INT or typeof(attacker) == TYPE_FLOAT:
		return 1 - clampi(int(attacker), 0, 1)
	var side_label := str(payload.get("side", ""))
	if not side_label.is_empty():
		return 1 - _index_from_label(side_label, 0)
	return 1


func _index_from_label(label: String, fallback: int) -> int:
	match label.to_lower():
		"left", "p1", "0", "one":
			return 0
		"right", "p2", "1", "two":
			return 1
		_:
			return fallback


func _damage_anchor(side_index: int) -> Vector2:
	var side := _sides[side_index]
	var fraction := 0.45 if side_index == 1 else 0.55
	return side.position + Vector2(side.size.x * fraction, side.size.y + 12.0)


# ---------------------------------------------------------------------------
# Test / debug surface
# ---------------------------------------------------------------------------

func debug_snapshot() -> Dictionary:
	if _root == null:
		return {}
	return {
		"layout": _layout_value,
		"side_width": _sides[0].size.x,
		"timer": _timer.seconds,
		"timer_text": _timer.seconds_text(),
		"timer_low": _timer.low,
		"phase": _timer.phase,
		"round": _round,
		"announce": _announce.text,
		"announce_visible": _announce.is_showing(),
		"callout": _callout.text,
		"damage_popups": _damage.active_count(),
		"p1": _sides[0].snapshot(),
		"p2": _sides[1].snapshot(),
	}


func health_ratio(side_index: int) -> float:
	return _sides[clampi(side_index, 0, 1)].hp_shown


func ghost_ratio(side_index: int) -> float:
	return _sides[clampi(side_index, 0, 1)].hp_ghost


func meter_value(side_index: int) -> float:
	return _sides[clampi(side_index, 0, 1)].meter


func meter_text(side_index: int) -> String:
	var side := _sides[clampi(side_index, 0, 1)]
	return side.meter_bar.readout if side.hp_bar != null else "0"


func combo_hits(side_index: int) -> int:
	return _sides[clampi(side_index, 0, 1)].combo.active_hits()


func combo_damage(side_index: int) -> float:
	return _sides[clampi(side_index, 0, 1)].combo.active_damage()


func is_ultimate_ready(side_index: int) -> bool:
	var side := _sides[clampi(side_index, 0, 1)]
	return side.slots.size() > 4 and side.slots[4].is_ready()


func form_text(side_index: int) -> String:
	return _sides[clampi(side_index, 0, 1)].form_text()


func slot_state(side_index: int, slot_index: int) -> String:
	var side := _sides[clampi(side_index, 0, 1)]
	if slot_index < 0 or slot_index >= side.slots.size():
		return ""
	return side.slots[slot_index].state_text()


func damage_popup_count() -> int:
	return _damage.active_count() if _damage != null else 0


func announce_text() -> String:
	return _announce.text if _announce != null else ""


func announce_visible() -> bool:
	return _announce.is_showing() if _announce != null else false


func callout_text() -> String:
	return _callout.text if _callout != null else ""
