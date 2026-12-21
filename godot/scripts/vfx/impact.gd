class_name ImpactFx
extends Node3D
## Pooled hit-feedback layer: burst quads, shockwave rings, full-screen flash
## and ink speedlines. Determinism: all visual variation comes from a passed
## seed stream (`set_seed`), never from randi()/randomize().

## Quality levels: 0 = low, 1 = medium, 2 = high. Scales layering only
## (presentation), never combat-relevant state.
const MAX_IMPACTS := 12
const BURST_LIFE := 0.12
const RING_LIFE := 0.35
const FLASH_LIFE := 0.22
const SPEEDLINES_LIFE := 0.18

const SHADER_BURST := preload("res://shaders/impact/impact_burst.gdshader")
const SHADER_RING := preload("res://shaders/impact/impact_ring.gdshader")
const SHADER_FLASH := preload("res://shaders/impact/hit_flash.gdshader")
const SHADER_SPEED := preload("res://shaders/impact/speedlines.gdshader")

const BURST_POOL := 24
const RING_POOL := 16

## One active impact group: burst(s) + ring sharing an age/life budget.
class _Impact:
	var age := 0.0
	var life := BURST_LIFE
	var quads: Array[MeshInstance3D] = []
	var rings: Array[MeshInstance3D] = []
	var base_scale := 1.0

var _rng := RandomNumberGenerator.new()
var _impacts: Array[_Impact] = []
var _burst_pool: Array[MeshInstance3D] = []
var _ring_pool: Array[MeshInstance3D] = []
var _flash: ColorRect
var _flash_mat: ShaderMaterial
var _flash_amount := 0.0
var _flash_target_invert := 1.0
var _speedlines: ColorRect
var _speed_mat: ShaderMaterial
var _speed_amount := 0.0
var _speed_focus := Vector2(0.5, 0.5)
var _quality := 2
var _flash_layer: CanvasLayer

func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	for i in BURST_POOL:
		_burst_pool.append(_make_quad(quad, SHADER_BURST))
	for i in RING_POOL:
		_ring_pool.append(_make_quad(quad, SHADER_RING))
	# Full-screen flash + speedlines live on their own canvas layer (layer 90,
	# below W8's HUD layers so UI stays on top).
	_flash_layer = CanvasLayer.new()
	_flash_layer.layer = 90
	add_child(_flash_layer)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_mat = ShaderMaterial.new()
	_flash_mat.shader = SHADER_FLASH
	_flash.material = _flash_mat
	_flash_layer.add_child(_flash)
	_speedlines = ColorRect.new()
	_speedlines.set_anchors_preset(Control.PRESET_FULL_RECT)
	_speedlines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_mat = ShaderMaterial.new()
	_speed_mat.shader = SHADER_SPEED
	_speedlines.material = _speed_mat
	_flash_layer.add_child(_speedlines)
	_flash.visible = false
	_speedlines.visible = false

func _make_quad(mesh: QuadMesh, shader: Shader) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var m := mesh.duplicate() as QuadMesh
	mi.mesh = m
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi

## Determinism: seed a derived stream (e.g. per-match rng.fork() equivalent).
func set_seed(seed_value: int) -> void:
	_rng.seed = seed_value

func set_quality(level: int) -> void:
	_quality = clampi(level, 0, 2)
	_speedlines.visible = _quality >= 1 and _speed_amount > 0.0

func _take_free(pool: Array[MeshInstance3D], busy: Dictionary) -> MeshInstance3D:
	for mi in pool:
		if not busy.has(mi):
			return mi
	return pool[0] # pool exhausted: overwrite oldest usage

## kind: "light"|"heavy"|"slam"|"energy"|"void"|"ultimate".
## strength 0..1. palette: base tint Color.
func spawn_hit(pos: Vector3, normal: Vector3, strength: float, kind: String, palette: Color) -> void:
	var busy := {}
	for imp in _impacts:
		for q in imp.quads:
			busy[q] = true
		for r in imp.rings:
			busy[r] = true
	var imp := _Impact.new()
	var flat := normal.length() > 0.01 and absf(normal.y) > 0.7
	match kind:
		"light":
			imp.life = BURST_LIFE
			imp.base_scale = 0.5 + 0.3 * strength
			imp.quads.append(_grab_burst(busy, pos, palette, 1.0, 1.0))
		"heavy":
			imp.life = RING_LIFE
			imp.base_scale = 0.9 + 0.5 * strength
			imp.quads.append(_grab_burst(busy, pos, palette, 1.0, 1.0))
			imp.rings.append(_grab_ring(busy, pos, palette, 1, imp.base_scale))
		"slam":
			imp.life = RING_LIFE * 1.2
			imp.base_scale = 1.4 + 0.8 * strength
			imp.quads.append(_grab_burst(busy, pos + Vector3.UP * 0.15, palette, 1.2, 1.0))
			imp.rings.append(_grab_ring(busy, pos, palette, 0, imp.base_scale)) # ground xz ring
		"energy":
			imp.life = BURST_LIFE * 1.5
			imp.base_scale = 1.0 + 0.5 * strength
			imp.quads.append(_grab_burst(busy, pos, palette.lightened(0.25), 1.1, 1.0))
			imp.rings.append(_grab_ring(busy, pos, palette, 1, imp.base_scale * 1.2))
		"void":
			imp.life = BURST_LIFE * 1.4
			imp.base_scale = 1.1 + 0.5 * strength
			var c := palette.darkened(0.3)
			imp.quads.append(_grab_burst(busy, pos, c, 0.7, 0.5))
			imp.rings.append(_grab_ring(busy, pos, c, 1, imp.base_scale))
		"ultimate":
			imp.life = RING_LIFE * 1.6
			imp.base_scale = 2.2 + 1.0 * strength
			imp.quads.append(_grab_burst(busy, pos, palette, 1.4, 1.0))
			if _quality >= 1:
				imp.quads.append(_grab_burst(busy, pos, palette.lightened(0.4), 1.0, 0.7))
			imp.rings.append(_grab_ring(busy, pos, palette, 1, imp.base_scale))
			imp.rings.append(_grab_ring(busy, pos, palette, 0, imp.base_scale * 0.8))
		_:
			imp.life = BURST_LIFE
			imp.base_scale = 0.6
			imp.quads.append(_grab_burst(busy, pos, palette, 1.0, 1.0))
	# Deterministic jitter from the passed stream (rotation offset only).
	var jitter := _rng.randf_range(0.0, TAU)
	for q in imp.quads:
		q.rotation.y = jitter
	_impacts.append(imp)
	while _impacts.size() > MAX_IMPACTS:
		_retire(_impacts[0])
		_impacts.remove_at(0)

func spawn_parry(pos: Vector3, strength: float) -> void:
	spawn_hit(pos, Vector3.UP, strength, "energy", Color(1.0, 0.95, 0.75))
	spawn_screen(strength, 1.0)

func spawn_screen(strength: float, invert: float) -> void:
	_flash_amount = clampf(0.35 + 0.65 * strength, 0.0, 1.0)
	_flash_target_invert = clampf(invert, 0.0, 1.0)
	_flash.visible = _flash_amount > 0.01

## focus in screen UV (0..1). Only fires on quality >= 1.
func spawn_speedlines(focus: Vector2, strength: float) -> void:
	_speed_focus = focus
	_speed_amount = clampf(strength, 0.0, 1.0)
	_speedlines.visible = _quality >= 1 and _speed_amount > 0.01

func update(dt: float) -> void:
	# Age + recycle impact groups.
	for i in range(_impacts.size() - 1, -1, -1):
		var imp := _impacts[i]
		imp.age += dt
		var t := clampf(imp.age / imp.life, 0.0, 1.0)
		for q in imp.quads:
			var mat := q.material_override as ShaderMaterial
			mat.set_shader_parameter("life", 1.0 - t)
			q.scale = Vector3.ONE * imp.base_scale * (1.0 + t * 0.6)
		for r in imp.rings:
			var mat := r.material_override as ShaderMaterial
			mat.set_shader_parameter("life", 1.0 - t)
			mat.set_shader_parameter("ring_radius", t)
			r.scale = Vector3.ONE * imp.base_scale
		if t >= 1.0:
			_retire(imp)
			_impacts.remove_at(i)
	# Screen flash fade.
	if _flash_amount > 0.0:
		_flash_amount = maxf(0.0, _flash_amount - dt / FLASH_LIFE)
		_flash_mat.set_shader_parameter("amount", _flash_amount)
		_flash_mat.set_shader_parameter("invert", _flash_target_invert)
		_flash.visible = _flash_amount > 0.01
	# Speedlines fade.
	if _speed_amount > 0.0:
		_speed_amount = maxf(0.0, _speed_amount - dt / SPEEDLINES_LIFE)
		_speed_mat.set_shader_parameter("opacity", _speed_amount)
		_speed_mat.set_shader_parameter("focus", _speed_focus)
		_speed_mat.set_shader_parameter("aspect", float(_speedlines.size.x) / maxf(1.0, float(_speedlines.size.y)))
		_speed_mat.set_shader_parameter("layers", 2 if _quality >= 2 else 1)
		_speedlines.visible = _quality >= 1 and _speed_amount > 0.01

func _retire(imp: _Impact) -> void:
	for q in imp.quads:
		q.visible = false
	for r in imp.rings:
		r.visible = false

func _grab_burst(busy: Dictionary, pos: Vector3, col: Color, scale: float, heat: float) -> MeshInstance3D:
	var q := _take_free(_burst_pool, busy)
	var mat := q.material_override as ShaderMaterial
	mat.set_shader_parameter("color", col)
	mat.set_shader_parameter("heat", heat)
	mat.set_shader_parameter("life", 1.0)
	q.position = pos
	q.rotation = Vector3.ZERO
	q.scale = Vector3.ONE * scale
	q.visible = true
	return q

func _grab_ring(busy: Dictionary, pos: Vector3, col: Color, mode: int, scale: float) -> MeshInstance3D:
	var r := _take_free(_ring_pool, busy)
	var mat := r.material_override as ShaderMaterial
	mat.set_shader_parameter("color", col)
	mat.set_shader_parameter("life", 1.0)
	mat.set_shader_parameter("ring_radius", 0.0)
	mat.set_shader_parameter("mode", mode)
	r.position = pos + (Vector3.UP * 0.02 if mode == 0 else Vector3.ZERO)
	r.rotation = Vector3(-PI * 0.5, 0.0, 0.0) if mode == 0 else Vector3.ZERO
	r.scale = Vector3.ONE * scale
	r.visible = true
	return r
