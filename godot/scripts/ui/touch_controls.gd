class_name TouchControls
extends Control
## On-screen touch controls overlay — port of src/ui/TouchControls.ts onto
## Godot Controls + _input touch events.
##
## Layout model: the stick zone is the half of the screen opposite the action
## cluster (mirrored for left-handed). The first finger to land in the zone
## floats the stick base under the thumb; drags track the nub; release resets.
## Action buttons are per-orientation Control nodes with procedural
## semi-transparent circles/rounded rects and text glyphs; hit-testing happens
## per touch index in `_input`, so stick + guard + taps work simultaneously.
##
## This node is presentation + input state only: it writes exclusively into the
## TouchSource (`set_stick`/`set_button`), never into sim state.

## Text glyph per action (procedural labels; no font assets required).
const GLYPHS := {
	"Light": "L",
	"Heavy": "H",
	"Block": "G",
	"Dash": "DASH",
	"Charge": "KI",
	"Transform": "LB",
	"Ultimate": "ULT",
	"Special1": "S1",
	"Special2": "S2",
	"Special3": "S3",
	"Special4": "S4",
}

const ZONE_PAD := 4.0
const NUB_RADIUS_FACTOR := 0.34

var source: TouchSource = null
var layout: TouchLayout = null

var _active: bool = false
var _portrait: bool = true
var _buttons := {}  # action -> TouchButton
var _touch_buttons := {}  # touch index -> action name
var _stick_touch_index: int = -1
var _stick_base := Vector2.ZERO  # local px center of the floating base
var _stick_home := Vector2.ZERO
var _stick_radius: float = 40.0
var _stick_vector := Vector2.ZERO
var _zone := Rect2()


## Visual-only button node: procedural semi-transparent circle, glyph text and
## pressed state. Hit testing lives in the overlay (`_input` per touch index),
## so this Control never consumes GUI events.
class TouchButton:
	extends Control

	var action: String = ""
	var glyph: String = "?"
	var hold: bool = false
	var radius: float = 20.0
	var opacity: float = 1.0
	var is_down: bool = false
	var _flash_ticks: float = 0.0

	func configure(p_action: String, p_radius: float, p_glyph: String, p_hold: bool, p_opacity: float) -> void:
		action = p_action
		radius = p_radius
		glyph = p_glyph
		hold = p_hold
		opacity = p_opacity

	## Short presentation-only pulse after a tap (the input itself already
	## latched in the TouchSource).
	func flash() -> void:
		_flash_ticks = 0.12

	func _process(delta: float) -> void:
		if _flash_ticks > 0.0:
			_flash_ticks = maxf(0.0, _flash_ticks - delta)
			if _flash_ticks == 0.0:
				queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var fill_alpha := (0.55 if is_down else 0.18) * opacity
		var border_alpha := (0.95 if is_down else 0.55) * opacity
		if _flash_ticks > 0.0:
			fill_alpha = 0.45 * opacity
			border_alpha = 0.9 * opacity
		var is_core := action in ["Light", "Heavy", "Block", "Ultimate"]
		var fill := Color(0.9, 0.35, 0.2, fill_alpha) if is_core else Color(0.15, 0.35, 0.85, fill_alpha)
		var border := Color(1, 1, 1, border_alpha)
		draw_circle(center, radius, fill)
		draw_arc(center, radius - 1.0, 0.0, TAU, 40, border, 2.0, true)
		var font := ThemeDB.fallback_font
		if font != null:
			var font_size := int(clampf(radius * 0.5, 10.0, 26.0))
			draw_string(font, center + Vector2(-radius, font_size * 0.35), glyph,
				HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, font_size, Color(1, 1, 1, border_alpha))


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if layout == null:
		layout = TouchLayout.create_default()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_rebuild_buttons()
	apply_layout()


func set_source(p_source: TouchSource) -> void:
	source = p_source
	sync_deadzone()


func set_layout(p_layout: TouchLayout) -> void:
	layout = p_layout
	_rebuild_buttons()
	apply_layout()


func set_active(value: bool) -> void:
	_active = value
	visible = value
	if not value:
		clear_all()


func is_active() -> bool:
	return _active


## Push the layout deadzone into the source so gating happens once, consistently.
func sync_deadzone() -> void:
	if source != null and layout != null:
		source.set_deadzone(layout.deadzone)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		apply_layout()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		clear_all()


## Re-resolve geometry from the layout. Portrait when the viewport is taller
## than wide (390x844 portrait / 844x390 landscape both covered).
func apply_layout() -> void:
	var size_px := size
	_portrait = size_px.y > size_px.x
	var viewport_min := minf(size_px.x, size_px.y)
	var insets: Dictionary = layout.effective_insets() if layout != null else {}
	var inset_l := float(insets.get("left", 0.0))
	var inset_r := float(insets.get("right", 0.0))
	var inset_t := float(insets.get("top", 0.0))
	var inset_b := float(insets.get("bottom", 0.0))
	var inner_size := Vector2(size_px.x - inset_l - inset_r, size_px.y - inset_t - inset_b)
	var inner_origin := Vector2(inset_l, inset_t)

	_stick_radius = layout.stick_radius * layout.scale * viewport_min if layout != null else 40.0
	if layout != null:
		var home: Vector2 = layout.stick_home(_portrait)
		_stick_home = inner_origin + Vector2(home.x * inner_size.x, home.y * inner_size.y)

	# Stick zone: full-height half of the (safe) area on the stick side.
	var zone_x := inset_l
	if layout != null and layout.left_handed:
		zone_x = inset_l + inner_size.x * 0.5
	_zone = Rect2(Vector2(zone_x, inset_t), Vector2(inner_size.x * 0.5, inner_size.y))

	if layout != null:
		var buttons: Dictionary = layout.buttons_for(_portrait)
		for action: String in buttons:
			var btn: TouchButton = _buttons.get(action)
			if btn == null:
				continue
			var pos: Vector2 = buttons[action]
			var radius := layout.radius_for(action, viewport_min)
			btn.configure(action, radius, GLYPHS.get(action, "?"), TouchLayout.HOLD_ACTIONS.has(action), layout.opacity)
			var center := inner_origin + Vector2(pos.x * inner_size.x, pos.y * inner_size.y)
			# Clamp so the full circle (plus stroke) stays inside the safe rect:
			# portrait 'Transform' at x=0.955 would otherwise poke past the
			# right edge on 390px-wide screens and become half-unusable.
			center = center.clamp(
				inner_origin + Vector2(radius, radius),
				inner_origin + inner_size - Vector2(radius, radius))
			btn.position = center - Vector2(radius, radius)
			btn.size = Vector2(radius, radius) * 2.0
	queue_redraw()


func _rebuild_buttons() -> void:
	for action: String in _buttons:
		var old: TouchButton = _buttons[action]
		old.queue_free()
	_buttons.clear()
	if layout == null:
		return
	var all_actions: Dictionary = {}
	for action: String in layout.landscape_buttons:
		all_actions[action] = true
	for action: String in layout.portrait_buttons:
		all_actions[action] = true
	for action: String in all_actions:
		var btn := TouchButton.new()
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(btn)
		_buttons[action] = btn


# --- Input handling ---------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _active or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_touch_started(touch.index, _to_local_point(touch.position))
		else:
			_touch_ended(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_touch_moved(drag.index, _to_local_point(drag.position))


## Control has no Node3D-style to_local; canvas-local is the correct mapping.
func _to_local_point(screen_position: Vector2) -> Vector2:
	var inverse := get_global_transform_with_canvas().affine_inverse()
	return inverse * screen_position


func _touch_started(index: int, local: Vector2) -> void:
	# Buttons first; one finger per button, others stay free for the stick.
	for action: String in _buttons:
		var btn: TouchButton = _buttons[action]
		if _touch_buttons.values().has(action):
			continue  # Already pressed by another finger (stacked multi-touch).
		if btn.get_rect().has_point(local):
			_touch_buttons[index] = action
			btn.is_down = true
			btn.queue_redraw()
			if source != null:
				source.set_button(action, true)
			queue_redraw()
			return
	# One stick finger; additional fingers keep using buttons.
	if _zone.has_point(local) and _stick_touch_index == -1:
		_stick_touch_index = index
		_recenter_stick(local)
		_update_stick(local)


func _touch_ended(index: int) -> void:
	if _touch_buttons.has(index):
		var action: String = _touch_buttons[index]
		_touch_buttons.erase(index)
		_release_button(action)
		return
	if index == _stick_touch_index:
		_stick_touch_index = -1
		_stick_vector = Vector2.ZERO
		if source != null:
			source.set_stick(0.0, 0.0)
		queue_redraw()


func _touch_moved(index: int, local: Vector2) -> void:
	if index == _stick_touch_index:
		_update_stick(local)


func _release_button(action: String) -> void:
	var btn: TouchButton = _buttons.get(action)
	if _touch_buttons.values().has(action):
		return  # Another finger is still holding the same button.
	if btn != null:
		btn.is_down = false
		btn.flash()
		btn.queue_redraw()
	# TouchSource latches the press on set_button(true), so releasing the
	# sample state immediately is safe: a tap can never be lost between ticks.
	if source != null:
		source.set_button(action, false)
	queue_redraw()


## Floating stick: snap the base under the first contact point, clamped so the
## visible ring never leaves the zone.
func _recenter_stick(local: Vector2) -> void:
	if not _zone.size.x >= _stick_radius * 2.0 + ZONE_PAD * 2.0:
		_stick_base = _stick_home
		return
	_stick_base = Vector2(
		clampf(local.x, _zone.position.x + ZONE_PAD + _stick_radius, _zone.end.x - ZONE_PAD - _stick_radius),
		clampf(local.y, _zone.position.y + ZONE_PAD + _stick_radius, _zone.end.y - ZONE_PAD - _stick_radius))


func _update_stick(local: Vector2) -> void:
	var throw_radius := _stick_radius * NUB_RADIUS_FACTOR * 2.0
	var offset := local - _stick_base
	if offset.length() > throw_radius:
		offset = offset.normalized() * throw_radius
	var normalized := offset / maxf(throw_radius, 0.001)
	# Deadzone gating lives in the source (deterministic); we pass the raw vector.
	_stick_vector = normalized
	if source != null:
		source.set_stick(normalized.x, normalized.y)
	queue_redraw()


func clear_all() -> void:
	_touch_buttons.clear()
	_stick_touch_index = -1
	_stick_vector = Vector2.ZERO
	for action: String in _buttons:
		var btn: TouchButton = _buttons[action]
		btn.is_down = false
		btn.queue_redraw()
	if source != null:
		source.clear_all()
	queue_redraw()


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	if not _active:
		return
	var font := ThemeDB.fallback_font
	# Zone caption + home ring (home ring hidden while the stick is floating).
	if _stick_touch_index == -1 and _stick_home != Vector2.ZERO:
		draw_arc(_stick_home, _stick_radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35 * layout.opacity), 2.0, true)
		draw_circle(_stick_home, _stick_radius, Color(1, 1, 1, 0.05 * layout.opacity))
	if font != null and _stick_home != Vector2.ZERO:
		var caption := "MOVE"
		var cap_pos := Vector2(_stick_home.x - 40.0, _stick_home.y + _stick_radius + 16.0)
		draw_string(font, cap_pos, caption, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 12, Color(1, 1, 1, 0.5 * layout.opacity))
	# Floating base + nub.
	if _stick_touch_index != -1:
		draw_arc(_stick_base, _stick_radius, 0.0, TAU, 48, Color(1, 1, 1, 0.6 * layout.opacity), 2.0, true)
		var nub := _stick_base + _stick_vector * _stick_radius * NUB_RADIUS_FACTOR * 2.0
		draw_circle(nub, _stick_radius * 0.42, Color(1, 1, 1, 0.4 * layout.opacity))
		draw_arc(nub, _stick_radius * 0.42, 0.0, TAU, 32, Color(1, 1, 1, 0.8 * layout.opacity), 2.0, true)
