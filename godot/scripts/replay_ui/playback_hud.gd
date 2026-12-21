class_name ReplayPlaybackHud
extends Control
## Transport bar for replay playback — W60 replay UI.
##
## PRESENTATION ONLY. This HUD never simulates and never touches stored
## frames: it owns a ReplayTransport for cursor math and emits seek plans the
## player/controller executes. Flow for one backward scrub:
##   1. hud emits seek_requested(target, resim_from)
##   2. caller rewinds its battle sim to resim_from (checkpoint hash state or
##      the initial state when resim_from == 0) and re-applies stored input
##      frames up to target — the replay's frames are read, never written
##   3. caller calls hud.commit(target)
##
## Speed cycles 0.25x / 0.5x / 1x / 2x. That multi is PRESENTATION time scale:
## it only changes how many sim ticks a wall-clock second maps to. The
## simulation itself always advances in fixed 60 Hz integer ticks.

signal play_toggled(playing: bool)
signal speed_changed(speed: float)
signal seek_requested(target: int, resim_from: int)
signal exit_requested

const INK := Color(0.050980, 0.047059, 0.078431, 1.0)
const INK_RAISED := Color(0.078431, 0.074510, 0.129412, 1.0)
const GOLD := Color(1.0, 0.811765, 0.360784, 1.0)
const EMBER := Color(0.909804, 0.329412, 0.117647, 1.0)
const CREAM := Color(0.968627, 0.941176, 0.874510, 1.0)
const MUTED := Color(0.552941, 0.541176, 0.600000, 1.0)
const LINE := Color(0.164706, 0.152941, 0.250980, 1.0)
const DANGER := Color(0.909804, 0.290196, 0.290196, 1.0)

var transport := ReplayTransport.new()

var playing := false
var speed_index := 2  # SPEEDS[2] == 1.0
var diverged := false
var divergence_tick := -1

var _play_button: Button = null
var _back_button: Button = null
var _fwd_button: Button = null
var _speed_button: Button = null
var _scrub: HSlider = null
var _counter: Label = null
var _lamp := Vector2.ZERO  # divergence lamp center, in local coords


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	custom_minimum_size = Vector2(0, 64)


func _build() -> void:
	var margin := MarginContainer.new()
	margin.name = "BarMargin"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	_play_button = _transport_button("PLAY", _on_play_pressed)
	row.add_child(_play_button)
	_back_button = _transport_button("|<", _on_step_back_pressed)
	_back_button.tooltip_text = "Step one tick back (re-simulates from the last checkpoint)"
	row.add_child(_back_button)
	_fwd_button = _transport_button(">|", _on_step_forward_pressed)
	_fwd_button.tooltip_text = "Step one tick forward"
	row.add_child(_fwd_button)

	_speed_button = _transport_button("1.0x", _on_speed_pressed)
	_speed_button.tooltip_text = "Presentation speed only — the sim stays at 60 Hz"
	row.add_child(_speed_button)

	_scrub = HSlider.new()
	_scrub.name = "Scrub"
	_scrub.min_value = 0
	_scrub.max_value = 0
	_scrub.step = 1
	_scrub.value = 0
	_scrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scrub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_scrub.custom_minimum_size = Vector2(120, 24)
	_scrub.focus_mode = Control.FOCUS_NONE
	_scrub.value_changed.connect(_on_scrub_changed)
	row.add_child(_scrub)

	_counter = Label.new()
	_counter.name = "Counter"
	_counter.custom_minimum_size = Vector2(120, 0)
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_counter.add_theme_color_override("font_color", CREAM)
	row.add_child(_counter)

	var exit := _transport_button("EXIT", func() -> void: exit_requested.emit())
	row.add_child(exit)


func _transport_button(label: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_color_override("font_color", GOLD)
	b.add_theme_color_override("font_hover_color", CREAM)
	b.add_theme_color_override("font_pressed_color", EMBER)
	b.pressed.connect(pressed)
	return b


# ------------------------------------------------------------------ transport

func bind_replay(duration_ticks: int, checkpoints: Array) -> void:
	transport.setup(duration_ticks, checkpoints)
	_scrub.max_value = duration_ticks
	_scrub.value = 0
	refresh()


func set_playing(value: bool) -> void:
	playing = value
	_play_button.text = "PAUSE" if playing else "PLAY"
	play_toggled.emit(playing)


## Called by the player after it executed a seek plan.
func commit(target: int) -> void:
	transport.commit(target)
	_scrub.set_value_no_signal(transport.tick)
	refresh()


## Feed each simulated tick's state hash here during playback; a mismatch
## flips the divergence lamp red and pins the tick. Playback continues —
## inspection is the point of the viewer.
func report_hash(t: int, ok: bool) -> void:
	if ok:
		return
	if not diverged:
		diverged = true
		divergence_tick = t
	refresh()


func clear_divergence() -> void:
	diverged = false
	divergence_tick = -1
	refresh()


func cycle_speed() -> void:
	speed_index = (speed_index + 1) % ReplayTransport.SPEEDS.size()
	_speed_button.text = "%.2gx" % float(ReplayTransport.SPEEDS[speed_index])
	speed_changed.emit(float(ReplayTransport.SPEEDS[speed_index]))


func speed() -> float:
	return float(ReplayTransport.SPEEDS[speed_index])


func _on_play_pressed() -> void:
	set_playing(not playing)


func _on_speed_pressed() -> void:
	cycle_speed()


func _on_step_forward_pressed() -> void:
	var plan: Dictionary = transport.step_forward()
	_emit_plan(plan)


func _on_step_back_pressed() -> void:
	var plan: Dictionary = transport.step_back()
	_emit_plan(plan)


func _on_scrub_changed(value: float) -> void:
	var plan: Dictionary = transport.seek_plan(int(value))
	_emit_plan(plan)


## Send a plan to the player; resim_from == -1 means pure forward advance.
func _emit_plan(plan: Dictionary) -> void:
	seek_requested.emit(int(plan["target"]), int(plan["resim_from"]))
	# Optimistic cursor: the player confirms with commit(); the slider stays
	# responsive even if the plan is dropped.
	transport.commit(int(plan["target"]))


func refresh() -> void:
	if _counter != null:
		_counter.text = "TICK %d / %d" % [transport.tick, transport.duration_ticks]
		if diverged:
			_counter.add_theme_color_override("font_color", DANGER)
			_counter.text += "  ✕ DIVERGED @%d" % divergence_tick
		else:
			_counter.add_theme_color_override("font_color", CREAM)
	queue_redraw()


func _draw() -> void:
	var size_px := size
	# Ink bar with a gold top rule — the shared menu language.
	draw_rect(Rect2(Vector2.ZERO, size_px), INK_RAISED)
	draw_rect(Rect2(Vector2.ZERO, Vector2(size_px.x, 2.0)), GOLD)
	draw_rect(Rect2(Vector2(0, size_px.y - 1.0), Vector2(size_px.x, 1.0)), LINE)
	# Divergence lamp: gold circle when clean, red ring + fill when not.
	_lamp = Vector2(size_px.x - 8.0, size_px.y * 0.5)
	if diverged:
		draw_circle(_lamp, 6.0, DANGER)
		draw_arc(_lamp, 9.0, 0.0, TAU, 24, DANGER, 2.0)
	else:
		draw_circle(_lamp, 6.0, GOLD)
