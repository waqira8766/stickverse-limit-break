extends Node3D
## Hand/foot ribbon trails — port of src/vfx/RibbonTrail.ts.
##
## Eight ImmediateMesh strips (2 fighters x 4 limbs) sampled from rig bone world
## positions while a limb drives an attack, dash or cinematic. Points age out on
## the CPU; geometry is rebuilt into the same ImmediateMesh every frame, so no
## geometry or material is ever created during a match.

const MAX_POINTS := 14
const SAMPLE_INTERVAL := 0.018
const LIMBS := [&"hand_l", &"hand_r", &"foot_l", &"foot_r"]
const WIDTHS := [0.14, 0.14, 0.19, 0.19]

var _strips: Array = []
var _materials: Array = []
var _quality := 1.0
var _built := false


func _ready() -> void:
	ensure_setup()


func ensure_setup() -> void:
	if _built:
		return
	_built = true
	for side in 2:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		mat.albedo_color = Color.WHITE
		_materials.append(mat)
		for limb in LIMBS.size():
			var mesh := ImmediateMesh.new()
			var node := MeshInstance3D.new()
			node.name = "vfx_trail_%d_%d" % [side, limb]
			node.mesh = mesh
			node.material_override = mat
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.extra_cull_margin = 32.0
			node.visible = false
			add_child(node)
			_strips.append({
				"mesh": mesh, "node": node, "mat": mat, "side": side, "limb": limb,
				"points": [], "lives": [], "max_lives": [], "timer": 0.0,
			})
	set_quality_scale(_quality)


func set_color(side: int, color: Color) -> void:
	ensure_setup()
	if side < 0 or side >= _materials.size():
		return
	(_materials[side] as StandardMaterial3D).albedo_color = color


func set_quality_scale(scale: float) -> void:
	_quality = clampf(scale, 0.0, 1.5)


## Push one limb sample for this frame. `active` false lets the trail age out.
func push_limb(side: int, limb: int, dt: float, active: bool, pos: Vector3, strength: float) -> void:
	ensure_setup()
	var index := side * LIMBS.size() + limb
	if index < 0 or index >= _strips.size():
		return
	var strip: Dictionary = _strips[index]
	var points: Array = strip["points"]
	var lives: Array = strip["lives"]
	var max_lives: Array = strip["max_lives"]

	for i in points.size():
		lives[i] = float(lives[i]) - dt
	while points.size() > 0 and float(lives[0]) <= 0.0:
		points.pop_front()
		lives.pop_front()
		max_lives.pop_front()

	var scale := clampf(strength, 0.0, 1.4)
	if active and scale > 0.02:
		# Hitstop freezes the rig for several frames; do not stack identical
		# samples into a solid bar, just let the existing trail age out.
		var moved := points.is_empty()
		if not moved:
			moved = pos.distance_squared_to(points[points.size() - 1]) > 0.000016
		if moved:
			var timer := float(strip["timer"]) + dt
			if timer >= SAMPLE_INTERVAL:
				strip["timer"] = minf(timer - SAMPLE_INTERVAL, SAMPLE_INTERVAL)
				_sample(strip, pos, scale)
			else:
				strip["timer"] = timer
		else:
			strip["timer"] = 0.0
	else:
		strip["timer"] = 0.0

	_build(strip, scale)


func _sample(strip: Dictionary, pos: Vector3, strength: float) -> void:
	var points: Array = strip["points"]
	var lives: Array = strip["lives"]
	var max_lives: Array = strip["max_lives"]
	if points.size() >= MAX_POINTS:
		points.pop_front()
		lives.pop_front()
		max_lives.pop_front()
	var max_life := 0.14 + 0.08 * strength
	points.append(pos)
	lives.append(max_life)
	max_lives.append(max_life)


func _build(strip: Dictionary, strength: float) -> void:
	var points: Array = strip["points"]
	var lives: Array = strip["lives"]
	var max_lives: Array = strip["max_lives"]
	var mesh: ImmediateMesh = strip["mesh"]
	var node: MeshInstance3D = strip["node"]
	var mat: StandardMaterial3D = strip["mat"]

	mesh.clear_surfaces()
	var count := points.size()
	if count < 2 or strength <= 0.02:
		node.visible = false
		return

	var limb := int(strip["limb"])
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, mat)
	for i in count:
		var point: Vector3 = points[i]
		var prev: Vector3 = points[maxi(0, i - 1)]
		var next: Vector3 = points[mini(count - 1, i + 1)]
		var dx := next.x - prev.x
		var dy := next.y - prev.y
		var length := sqrt(dx * dx + dy * dy)
		if length < 0.0001:
			dx = 0.0
			dy = 1.0
		else:
			dx /= length
			dy /= length
		var side_x := -dy
		var side_y := dx
		var t := float(i) / float(count - 1)
		var width := float(WIDTHS[limb]) * (0.18 + 0.82 * t) * (0.55 + 0.45 * strength)
		var life_ratio := clampf(float(lives[i]) / maxf(0.001, float(max_lives[i])), 0.0, 1.0)
		var alpha := life_ratio * (0.12 + 0.88 * t) * clampf(strength, 0.0, 1.4)

		mesh.surface_set_color(Color(1.0, 1.0, 1.0, alpha))
		mesh.surface_set_uv(Vector2(0.0, t))
		mesh.surface_add_vertex(point + Vector3(side_x * width, side_y * width, 0.0))
		mesh.surface_set_color(Color(1.0, 1.0, 1.0, alpha))
		mesh.surface_set_uv(Vector2(1.0, t))
		mesh.surface_add_vertex(point + Vector3(-side_x * width, -side_y * width, 0.0))
	mesh.surface_end()
	node.visible = true


func clear_side(side: int) -> void:
	ensure_setup()
	for limb in LIMBS.size():
		var strip: Dictionary = _strips[side * LIMBS.size() + limb]
		(strip["points"] as Array).clear()
		(strip["lives"] as Array).clear()
		(strip["max_lives"] as Array).clear()
		strip["timer"] = 0.0
		(strip["mesh"] as ImmediateMesh).clear_surfaces()
		(strip["node"] as MeshInstance3D).visible = false


func clear_all() -> void:
	ensure_setup()
	for side in 2:
		clear_side(side)


func point_count() -> int:
	var total := 0
	for strip: Dictionary in _strips:
		total += (strip["points"] as Array).size()
	return total
