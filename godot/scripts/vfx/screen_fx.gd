class_name ScreenFx
extends CanvasLayer
## Stickverse screen-language layer — port of src/vfx/AnimeScreenEffect.ts.
##
## CanvasLayer overlay quads (no viewport/post stack owned by camera workers):
## radial ink speed lines, posterised negative impact frames, colour flash,
## domain tint and letterbox bars. All timers are presentation-only seconds.
## Lens punches are approximated with a local radial glow at the projected
## impact plus a camera kick value (`get_kick_offset`) — true framebuffer
## distortion needs a Viewport post chain owned by the camera/render module.

const SPEEDLINE_SHADER := preload("res://shaders/speedlines_screen.gdshader")
const IMPACT_SHADER := preload("res://shaders/impact_frame.gdshader")

const MAX_IMPACTS := 4

var auto_subscribe := true

var _built := false
var _bus: Node = null
var _unsubs: Array = []

var _speedlines: ColorRect
var _impact: ColorRect
var _flash: ColorRect
var _domain: ColorRect
var _bar_top: ColorRect
var _bar_bottom: ColorRect
var _backbuffer: BackBufferCopy
var _speedline_mat: ShaderMaterial
var _impact_mat: ShaderMaterial

var _clock := 0.0
var _quality_scale := 1.0
var _quality_index := 2

var _flash_color := Color.WHITE
var _flash_peak := 0.0
var _flash_timer := 0.0
var _flash_duration := 0.0

var _invert_peak := 0.0
var _invert_timer := 0.0
var _invert_duration := 0.0

var _speedline_peak := 0.0
var _speedline_timer := 0.0
var _speedline_duration := 0.0
var _speedline_seed := 3.17

var _chroma := 0.0
var _shake := 0.0
var _letterbox_target := 0.0
var _letterbox_hold := 0.0
var _letterbox_current := 0.0

var _domain_color := Color("#6e5cff")
var _domain_target := 0.0
var _domain_hold := 0.0
var _domain_locked := false
var _domain_value := 0.0

var _impacts: Array = []


func _ready() -> void:
	_build()
	if auto_subscribe and _bus == null:
		bind_bus(_resolve_bus())
	set_process(true)


func _build() -> void:
	if _built:
		return
	_built = true
	layer = 10

	_speedline_mat = ShaderMaterial.new()
	_speedline_mat.shader = SPEEDLINE_SHADER
	_speedlines = _make_rect(Color.WHITE, _speedline_mat, 20)
	_speedlines.visible = false

	_domain = _make_rect(Color(0.0, 0.0, 0.0, 0.0), null, 18)
	_flash = _make_rect(Color(1.0, 1.0, 1.0, 0.0), null, 30)

	_backbuffer = BackBufferCopy.new()
	_backbuffer.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_backbuffer.visible = false
	add_child(_backbuffer)

	_impact_mat = ShaderMaterial.new()
	_impact_mat.shader = IMPACT_SHADER
	_impact = _make_rect(Color.WHITE, _impact_mat, 40)
	_impact.visible = false

	_bar_top = ColorRect.new()
	_bar_top.color = Color(0.0, 0.0, 0.0, 1.0)
	_bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_top.anchor_left = 0.0
	_bar_top.anchor_top = 0.0
	_bar_top.anchor_right = 1.0
	_bar_top.anchor_bottom = 0.0
	_bar_top.z_index = 50
	_bar_top.visible = false
	add_child(_bar_top)

	_bar_bottom = ColorRect.new()
	_bar_bottom.color = Color(0.0, 0.0, 0.0, 1.0)
	_bar_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_bottom.anchor_left = 0.0
	_bar_bottom.anchor_top = 1.0
	_bar_bottom.anchor_right = 1.0
	_bar_bottom.anchor_bottom = 1.0
	_bar_bottom.z_index = 50
	_bar_bottom.visible = false
	add_child(_bar_bottom)

	for i in MAX_IMPACTS:
		_impacts.append({"x": 0.5, "y": 0.5, "strength": 0.0, "radius": 0.22, "age": 0.0, "life": 0.0})
	set_quality(_quality_scale)


func _make_rect(color: Color, mat: Material, z: int) -> ColorRect:
	var rect := ColorRect.new()
	rect.color = color
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.z_index = z
	if mat != null:
		rect.material = mat
	add_child(rect)
	return rect


func bind_bus(bus: Variant) -> void:
	_build()
	if _bus == bus and not _unsubs.is_empty():
		return
	_unsubscribe_all()
	_bus = bus
	if bus == null or not bus.has_method("subscribe"):
		return
	_unsubs.append(bus.subscribe(&"flash", _on_flash))
	_unsubs.append(bus.subscribe(&"impactFrame", _on_impact_frame))
	_unsubs.append(bus.subscribe(&"speedlines", _on_speedlines))
	_unsubs.append(bus.subscribe(&"letterbox", _on_letterbox))
	_unsubs.append(bus.subscribe(&"shake", _on_shake))
	_unsubs.append(bus.subscribe(&"ultimateStart", _on_ultimate_start))
	_unsubs.append(bus.subscribe(&"ultimateEnd", _on_ultimate_end))
	_unsubs.append(bus.subscribe(&"transform", _on_transform))


func _resolve_bus() -> Node:
	if not is_inside_tree():
		return null
	var tree := get_tree()
	if tree == null:
		return null
	return tree.root.get_node_or_null(^"SvcEvents")


func _unsubscribe_all() -> void:
	for off: Callable in _unsubs:
		if off.is_valid():
			off.call()
	_unsubs.clear()


func set_quality(quality: Variant) -> void:
	var scale := 1.0
	if quality is float or quality is int:
		scale = float(quality)
	elif quality is String or quality is StringName:
		scale = _scale_for_tier(String(quality))
	elif quality is Dictionary:
		if quality.has("particle_scale"):
			scale = float(quality["particle_scale"])
		elif quality.has("tier"):
			scale = _scale_for_tier(String(quality["tier"]))
	_quality_scale = clampf(scale, 0.35, 1.4)
	_quality_index = 0 if _quality_scale < 0.5 else 1 if _quality_scale < 0.85 else 2 if _quality_scale < 1.2 else 3
	_build()
	_speedline_mat.set_shader_parameter("quality_scale", _quality_scale)
	_impact_mat.set_shader_parameter("quality_scale", _quality_scale)


static func _scale_for_tier(tier: String) -> float:
	match tier.to_lower():
		"low":
			return 0.38
		"medium":
			return 0.75
		"ultra":
			return 1.2
		_:
			return 1.0


# --- presentation events ---------------------------------------------------

func _on_flash(payload: Dictionary) -> void:
	flash(payload.get("color", "#ffffff"), float(payload.get("opacity", 0.5)), int(payload.get("ticks", 6)))


func _on_impact_frame(payload: Dictionary) -> void:
	impact_frame(float(payload.get("strength", 0.5)), bool(payload.get("invert", false)))


func _on_speedlines(payload: Dictionary) -> void:
	speedlines(float(payload.get("strength", 0.5)), int(payload.get("ticks", 10)))


func _on_letterbox(payload: Dictionary) -> void:
	show_letterbox(float(payload.get("amount", 0.5)), int(payload.get("ticks", 30)))


func _on_shake(payload: Dictionary) -> void:
	kick(float(payload.get("strength", 0.5)) * 0.5)


func _on_ultimate_start(payload: Dictionary) -> void:
	var fighter_id := String(payload.get("fighterId", payload.get("fighter_id", "")))
	var color := "#a99cff" if fighter_id == "shiro" else "#ffd34d"
	set_domain(color, 0.58)
	speedlines(0.55, 26)
	kick(0.35)


func _on_ultimate_end(_payload: Dictionary) -> void:
	clear_domain()


func _on_transform(payload: Dictionary) -> void:
	var fighter_id := String(payload.get("fighterId", payload.get("fighter_id", "")))
	var color := "#8f7bff" if fighter_id == "shiro" else "#ffb21f"
	flash(color, 0.34, 5)
	speedlines(0.38, 18)
	if not _domain_locked:
		show_domain_pulse(color, 0.34, 1.1)
	kick(0.3)


# --- public API ------------------------------------------------------------

func flash(color: Variant, opacity := 0.5, ticks := 6) -> void:
	_build()
	_flash_color = _as_color(color, Color.WHITE)
	_flash_peak = maxf(_flash_peak * 0.55, clampf(opacity, 0.0, 1.0))
	_flash_duration = maxf(0.03, float(ticks) / 60.0)
	_flash_timer = _flash_duration
	if opacity > 0.45:
		_chroma = maxf(_chroma, 0.35)


func impact_frame(strength: float, invert: bool) -> void:
	_build()
	var s := clampf(strength, 0.0, 1.2)
	if invert:
		_invert_peak = maxf(_invert_peak * 0.4, s)
		_invert_duration = 0.06 + 0.04 * s
		_invert_timer = _invert_duration
	else:
		flash("#ffffff", 0.2 * s, 2)
	_chroma = maxf(_chroma, 0.55 * s)
	kick(0.28 * s)


func speedlines(strength: float, ticks := 10) -> void:
	_build()
	_speedline_peak = maxf(_speedline_peak * 0.35, clampf(strength, 0.0, 1.0))
	_speedline_duration = maxf(0.05, float(ticks) / 60.0)
	_speedline_timer = _speedline_duration
	_speedline_seed = fmod(_speedline_seed + 0.6180339, 17.0)


func show_letterbox(amount: float, ticks := 30) -> void:
	_build()
	_letterbox_target = clampf(amount, 0.0, 1.0) * 0.22
	_letterbox_hold = maxf(0.0, float(ticks) / 60.0)


func kick(strength: float) -> void:
	_shake = minf(1.8, _shake + clampf(strength, 0.0, 1.0) * 0.55)


## Camera owners may add this subpixel kick on top of their own trauma.
func get_kick_offset() -> Vector2:
	return Vector2(sin(_clock * 91.0), cos(_clock * 77.0)) * _shake * 2.0


func set_domain(color: Variant, strength := 0.55) -> void:
	_build()
	_domain_color = _as_color(color, Color("#6e5cff"))
	_domain_target = clampf(strength, 0.0, 1.0)
	_domain_hold = 9999.0
	_domain_locked = true


func show_domain_pulse(color: Variant, strength := 0.35, seconds := 1.1) -> void:
	_build()
	_domain_color = _as_color(color, Color("#6e5cff"))
	_domain_target = clampf(strength, 0.0, 1.0)
	_domain_hold = maxf(0.05, seconds)
	_domain_locked = false


func clear_domain() -> void:
	_domain_locked = false
	_domain_target = 0.0
	_domain_hold = 0.0


func pulse_impact_world(point: Vector3, strength: float, radius := 0.22) -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	if camera.is_position_behind(point):
		return
	var screen := camera.unproject_position(point)
	var size := get_viewport().get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return
	pulse_impact_screen(screen.x / size.x, screen.y / size.y, strength, radius)


func pulse_impact_screen(x: float, y: float, strength: float, radius := 0.22) -> void:
	_build()
	var s := clampf(strength, 0.0, 1.4)
	if s <= 0.001:
		return
	var slot: Dictionary = _impacts[0]
	var best := 1.0e30
	for impact: Dictionary in _impacts:
		var score := -1.0 if float(impact["age"]) >= float(impact["life"]) else float(impact["strength"])
		if score < best:
			best = score
			slot = impact
	slot["x"] = clampf(x, 0.04, 0.96)
	slot["y"] = clampf(y, 0.04, 0.96)
	slot["strength"] = s
	slot["radius"] = clampf(radius * (0.75 + s * 0.6), 0.06, 0.45)
	slot["age"] = 0.0
	slot["life"] = 0.12 + 0.16 * s
	_chroma = maxf(_chroma, 0.4 * s)


func clear() -> void:
	_flash_peak = 0.0
	_flash_timer = 0.0
	_invert_peak = 0.0
	_invert_timer = 0.0
	_speedline_peak = 0.0
	_speedline_timer = 0.0
	_letterbox_target = 0.0
	_letterbox_hold = 0.0
	_letterbox_current = 0.0
	_shake = 0.0
	_domain_target = 0.0
	_domain_hold = 0.0
	_domain_locked = false
	for impact: Dictionary in _impacts:
		impact["age"] = 0.0
		impact["life"] = 0.0
		impact["strength"] = 0.0
	if _built:
		_flash.color = Color(_flash.color.r, _flash.color.g, _flash.color.b, 0.0)
		_domain.color = Color(_domain.color.r, _domain.color.g, _domain.color.b, 0.0)
		_speedlines.visible = false
		_impact.visible = false
		_backbuffer.visible = false
		_bar_top.visible = false
		_bar_bottom.visible = false


# --- per-frame envelope ----------------------------------------------------

func _process(delta: float) -> void:
	if not _built:
		return
	_advance(clampf(delta, 0.0, 0.1))


func _advance(dt: float) -> void:
	_clock += dt

	_flash_timer = maxf(0.0, _flash_timer - dt)
	var flash_env := clampf(_flash_timer / _flash_duration, 0.0, 1.0) if _flash_duration > 0.0 else 0.0
	var flash_value := _flash_peak * minf(1.0, flash_env * 1.8)
	if _flash_timer <= 0.0:
		_flash_peak = 0.0
	_flash.color = Color(_flash_color.r, _flash_color.g, _flash_color.b, clampf(flash_value, 0.0, 0.92))
	_flash.visible = _flash.color.a > 0.001

	_invert_timer = maxf(0.0, _invert_timer - dt)
	var invert_env := clampf(_invert_timer / _invert_duration, 0.0, 1.0) if _invert_duration > 0.0 else 0.0
	var invert_value := _invert_peak * pow(invert_env, 0.7)
	if _invert_timer <= 0.0:
		_invert_peak = 0.0

	if _speedline_timer > 0.0:
		_speedline_timer = maxf(0.0, _speedline_timer - dt)
		_speedline_seed = fmod(_speedline_seed + dt * 9.0, 17.0)
	var speed_env := clampf(_speedline_timer / _speedline_duration, 0.0, 1.0) if _speedline_duration > 0.0 else 0.0
	var speed_value := _speedline_peak * pow(speed_env, 0.55)
	if _speedline_timer <= 0.0:
		_speedline_peak = 0.0

	if _letterbox_hold > 0.0:
		_letterbox_hold = maxf(0.0, _letterbox_hold - dt)
	else:
		_letterbox_target = 0.0
	_letterbox_current = _damp(_letterbox_current, _letterbox_target, 20.0 if _letterbox_hold > 0.0 else 9.0, dt)

	_shake *= exp(-7.5 * dt)
	_chroma *= exp(-11.0 * dt)

	if _domain_hold > 0.0:
		_domain_hold = maxf(0.0, _domain_hold - dt)
	elif not _domain_locked:
		_domain_target = 0.0
	_domain_value = _damp(_domain_value, _domain_target, 4.5, dt)

	var lens_active := false
	for i in MAX_IMPACTS:
		var impact: Dictionary = _impacts[i]
		var life := float(impact["life"])
		if life <= 0.0:
			_impact_mat.set_shader_parameter("impact%d" % i, Vector4(0.5, 0.5, 0.0, 0.2))
			continue
		impact["age"] = minf(life, float(impact["age"]) + dt)
		var progress := clampf(float(impact["age"]) / life, 0.0, 1.0)
		var envelope := pow(1.0 - progress, 1.5)
		var radius := float(impact["radius"]) * (0.6 + 0.9 * progress)
		var strength := float(impact["strength"]) * envelope
		if strength > 0.001:
			lens_active = true
		_impact_mat.set_shader_parameter("impact%d" % i, Vector4(float(impact["x"]), float(impact["y"]), strength, radius))

	var show_impact := invert_value > 0.002 or (lens_active and _quality_index >= 1)
	_impact.visible = show_impact
	_backbuffer.visible = show_impact
	if show_impact:
		_impact_mat.set_shader_parameter("strength", maxf(invert_value, 0.22 if lens_active else 0.0))
		_impact_mat.set_shader_parameter("invert", 1.0 if invert_value > 0.02 else 0.0)
		_impact_mat.set_shader_parameter("posterize", 6.0 if _quality_index >= 1 else 4.0)
		_impact_mat.set_shader_parameter("tint", _flash_color)

	_speedlines.visible = speed_value > 0.001
	if _speedlines.visible:
		_speedline_mat.set_shader_parameter("intensity", speed_value)
		_speedline_mat.set_shader_parameter("seed", _speedline_seed)
		_speedline_mat.set_shader_parameter("domain_amount", _domain_value)
		_speedline_mat.set_shader_parameter("domain_color", _domain_color)
		var size := get_viewport().get_visible_rect().size
		_speedline_mat.set_shader_parameter("aspect", size.x / maxf(1.0, size.y))

	_domain.color = Color(_domain_color.r, _domain_color.g, _domain_color.b, _domain_value * 0.18)
	_domain.visible = _domain.color.a > 0.001

	var bar_px := _letterbox_current * get_viewport().get_visible_rect().size.y
	_bar_top.visible = bar_px > 0.5
	_bar_bottom.visible = bar_px > 0.5
	if bar_px > 0.5:
		_bar_top.offset_top = 0.0
		_bar_top.offset_bottom = bar_px
		_bar_bottom.offset_top = -bar_px
		_bar_bottom.offset_bottom = 0.0


func _damp(current: float, target: float, speed: float, dt: float) -> float:
	return target + (current - target) * exp(-speed * dt)


static func _as_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String:
		return Color.from_string(value, fallback)
	return fallback


func dispose() -> void:
	_unsubscribe_all()
	queue_free()
