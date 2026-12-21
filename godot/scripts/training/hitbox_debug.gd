class_name HitboxDebug
extends Node3D
## Wireframe hitbox/hurtbox/pushbox visualiser (W28). PRESENTATION ONLY:
## it reads state Dictionaries and never writes sim state.
##
## Input contract — call `update_boxes()` each render frame with arrays of
## shape Dictionaries (tolerant key reads, missing keys are skipped):
##   hitboxes:   { "x","y","z", "radius", "height" }  -> red
##   hurtboxes:  { "x","y","z", "radius", "height" }  -> green
##   pushboxes:  { "x","y","z", "radius", "height" }  -> blue
## `height > 0` renders a vertical capsule; otherwise a sphere. When the real
## FighterSim exposes box data (other workers), the training scene adapts it
## into these Dictionaries — this node stays format-agnostic.

const COLOR_HITBOX := Color(1.0, 0.15, 0.15, 0.9)
const COLOR_HURTBOX := Color(0.2, 1.0, 0.3, 0.7)
const COLOR_PUSHBOX := Color(0.25, 0.45, 1.0, 0.6)
const SEGMENTS := 12
const DEFAULT_RADIUS := 0.45

var _mesh := ImmediateMesh.new()
var _mesh_instance := MeshInstance3D.new()


func _init() -> void:
	_mesh_instance.mesh = _mesh
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _enter_tree() -> void:
	add_child(_mesh_instance)


func _exit_tree() -> void:
	_mesh.clear_surfaces()


## Rebuild all wireframes for this frame. Empty arrays clear the view.
func update_boxes(hitboxes: Array, hurtboxes: Array, pushboxes: Array) -> void:
	_mesh.clear_surfaces()
	_draw_set(hitboxes, COLOR_HITBOX)
	_draw_set(hurtboxes, COLOR_HURTBOX)
	_draw_set(pushboxes, COLOR_PUSHBOX)


func clear_boxes() -> void:
	_mesh.clear_surfaces()


func _draw_set(shapes: Array, color: Color) -> void:
	for shape in shapes:
		if shape is Dictionary:
			_draw_shape(shape)


## Strokes one sphere/capsule as line loops in a single PRIMITIVE_LINES batch.
func _draw_shape(shape: Dictionary) -> void:
	var center := Vector3(float(shape.get("x", 0.0)), float(shape.get("y", 0.0)), float(shape.get("z", 0.0)))
	var radius := maxf(float(shape.get("radius", DEFAULT_RADIUS)), 0.01)
	var height := maxf(float(shape.get("height", 0.0)), 0.0)
	_mesh.surface_begin(Mesh.PRIMITIVE_LINES, null)
	_ring(center, radius)
	if height > 0.0:
		var half := height * 0.5
		_ring(center + Vector3(0, half, 0), radius)
		_ring(center - Vector3(0, half, 0), radius)
		# Vertical capsule side rails + caps.
		for i in range(SEGMENTS):
			var a := TAU * float(i) / float(SEGMENTS)
			var dir := Vector3(cos(a), 0.0, sin(a))
			var bottom := center - Vector3(0, half, 0) + dir * radius
			var top := center + Vector3(0, half, 0) + dir * radius
			_mesh.surface_add_vertex(bottom)
			_mesh.surface_add_vertex(top)
	else:
		# Sphere: two vertical great circles + top/bottom poles.
		_ring_tilted(center, radius, 0.0)
		_ring_tilted(center, radius, PI * 0.5)
		_mesh.surface_add_vertex(center + Vector3(0, radius, 0))
		_mesh.surface_add_vertex(center - Vector3(0, radius, 0))
	_mesh.surface_end()


func _ring(center: Vector3, radius: float) -> void:
	for i in range(SEGMENTS + 1):
		var a := TAU * float(i % SEGMENTS) / float(SEGMENTS)
		_mesh.surface_add_vertex(center + Vector3(cos(a) * radius, 0.0, sin(a) * radius))


## Vertical great circle rotated by `phase` around the Y axis.
func _ring_tilted(center: Vector3, radius: float, phase: float) -> void:
	var c := cos(phase)
	var s := sin(phase)
	for i in range(SEGMENTS + 1):
		var a := TAU * float(i % SEGMENTS) / float(SEGMENTS)
		var v := Vector3(cos(a) * radius, sin(a) * radius, 0.0)
		_mesh.surface_add_vertex(center + Vector3(v.x * c - v.z * s, v.y, v.x * s + v.z * c))
