extends Node3D
## Pooled particle bursts — port of src/vfx/ParticlePool.ts onto GPUParticles3D.
##
## Three fixed emitter pools (sparks / embers / ink smoke) configured entirely
## in code. Bursts never create nodes: they reposition a pooled emitter, set the
## process colour, seed it from a derived Rng and restart the one-shot. Quality
## presets change only the usable slot count, amount_ratio and particle budget,
## matching the README tables. Presentation only — seeds come from Rng.derive,
## never randi()/randf().

const ADD_SHADER := preload("res://shaders/particle_add.gdshader")
const INK_SHADER := preload("res://shaders/particle_ink.gdshader")

const KIND_SPARK := 0
const KIND_EMBER := 1
const KIND_INK := 2

const CAPACITY := {KIND_SPARK: 8, KIND_EMBER: 5, KIND_INK: 6}
const AMOUNT := {KIND_SPARK: 26, KIND_EMBER: 14, KIND_INK: 9}
const LIFETIME := {KIND_SPARK: 0.42, KIND_EMBER: 1.05, KIND_INK: 0.85}

const MAX_SLOTS := {
	"low": {KIND_SPARK: 4, KIND_EMBER: 3, KIND_INK: 3},
	"medium": {KIND_SPARK: 6, KIND_EMBER: 4, KIND_INK: 4},
	"high": {KIND_SPARK: 8, KIND_EMBER: 5, KIND_INK: 5},
	"ultra": {KIND_SPARK: 8, KIND_EMBER: 5, KIND_INK: 6},
}
const BUDGETS := {
	"low": {KIND_SPARK: 152, KIND_EMBER: 38, KIND_INK: 49},
	"medium": {KIND_SPARK: 300, KIND_EMBER: 75, KIND_INK: 98},
	"high": {KIND_SPARK: 400, KIND_EMBER: 100, KIND_INK: 130},
	"ultra": {KIND_SPARK: 480, KIND_EMBER: 140, KIND_INK: 160},
}

var _built := false
var _time := 0.0
var _density := 1.0
var _tier := "high"
var _slots := {}
var _meshes := {}
var _max_slots := {KIND_SPARK: 8, KIND_EMBER: 5, KIND_INK: 5}
var _budget := {KIND_SPARK: 400, KIND_EMBER: 100, KIND_INK: 130}


func _ready() -> void:
	ensure_setup()


func ensure_setup() -> void:
	if _built:
		return
	_built = true
	_meshes[KIND_SPARK] = _make_draw_mesh(Vector2(0.07, 0.30), 0.0, 7)
	_meshes[KIND_EMBER] = _make_draw_mesh(Vector2(0.16, 0.16), 1.0, 7)
	_meshes[KIND_INK] = _make_draw_mesh(Vector2(0.5, 0.5), -1.0, 3)
	for kind in [KIND_SPARK, KIND_EMBER, KIND_INK]:
		var pool: Array = []
		for i in int(CAPACITY[kind]):
			pool.append(_make_slot(kind, i))
		_slots[kind] = pool
	set_quality(_density, _tier)


func _make_draw_mesh(size: Vector2, mode: float, priority: int) -> QuadMesh:
	var mat := ShaderMaterial.new()
	if mode < 0.0:
		mat.shader = INK_SHADER
		mat.set_shader_parameter("softness", 0.55)
	else:
		mat.shader = ADD_SHADER
		mat.set_shader_parameter("mode", mode)
	mat.render_priority = priority
	var mesh := QuadMesh.new()
	mesh.size = size
	mesh.material = mat
	return mesh


func _make_slot(kind: int, index: int) -> Dictionary:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 90.0
	pm.gravity = Vector3(0.0, 0.3, 0.0)
	pm.damping_min = 1.0
	pm.damping_max = 1.8
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 1.8
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color = Color.WHITE
	pm.color_ramp = _fade_ramp(0.12)

	match kind:
		KIND_SPARK:
			pm.emission_sphere_radius = 0.13
			pm.spread = 62.0
			pm.initial_velocity_min = 2.5
			pm.initial_velocity_max = 8.0
			pm.gravity = Vector3(0.0, -7.0, 0.0)
			pm.damping_min = 1.4
			pm.damping_max = 2.6
			pm.scale_min = 0.7
			pm.scale_max = 1.35
		KIND_EMBER:
			pm.emission_sphere_radius = 0.32
			pm.spread = 75.0
			pm.initial_velocity_min = 0.4
			pm.initial_velocity_max = 1.6
			pm.gravity = Vector3(0.0, 0.6, 0.0)
			pm.damping_min = 0.8
			pm.damping_max = 1.4
			pm.scale_min = 0.6
			pm.scale_max = 1.1
		KIND_INK:
			pm.emission_sphere_radius = 0.28
			pm.spread = 140.0
			pm.initial_velocity_min = 0.3
			pm.initial_velocity_max = 1.2
			pm.gravity = Vector3(0.0, 0.3, 0.0)
			pm.damping_min = 1.2
			pm.damping_max = 2.0
			pm.scale_min = 0.6
			pm.scale_max = 1.4
			pm.angular_velocity_min = -90.0
			pm.angular_velocity_max = 90.0
			pm.color_ramp = _fade_ramp(0.05)

	var node := GPUParticles3D.new()
	node.name = "vfx_particles_%d_%d" % [kind, index]
	node.amount = int(AMOUNT[kind])
	node.lifetime = float(LIFETIME[kind])
	node.one_shot = true
	node.explosiveness = 0.9 if kind != KIND_INK else 0.5
	node.randomness = 0.55
	node.fixed_fps = 60
	node.local_coords = false
	node.emitting = false
	node.visibility_aabb = AABB(Vector3(-64.0, -32.0, -64.0), Vector3(128.0, 64.0, 128.0))
	node.process_material = pm
	node.draw_pass_1 = _meshes[kind]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 64.0
	add_child(node)
	return {"node": node, "pm": pm, "busy": 0.0, "ratio": 0.0}


func _fade_ramp(fade_in: float) -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, fade_in, 1.0])
	gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


func set_quality(density: float, tier: String) -> void:
	_density = clampf(density, 0.35, 1.4)
	_tier = tier if BUDGETS.has(tier) else "high"
	var slots: Dictionary = MAX_SLOTS[_tier]
	var budgets: Dictionary = BUDGETS[_tier]
	for kind in [KIND_SPARK, KIND_EMBER, KIND_INK]:
		_max_slots[kind] = int(slots[kind])
		_budget[kind] = int(budgets[kind])
		var pool: Array = _slots.get(kind, [])
		for index in range(_max_slots[kind], pool.size()):
			var slot: Dictionary = pool[index]
			var emitter: GPUParticles3D = slot["node"]
			emitter.emitting = false
			slot["busy"] = 0.0
			slot["ratio"] = 0.0
		var mesh: QuadMesh = _meshes.get(kind)
		if mesh != null and mesh.material is ShaderMaterial:
			(mesh.material as ShaderMaterial).set_shader_parameter("quality_scale", clampf(_density, 0.35, 1.2))
			(mesh.material as ShaderMaterial).set_shader_parameter("brightness", 0.85 + 0.15 * _density)


func advance(dt: float) -> void:
	_time += dt


func spark_burst(pos: Vector3, color: Color, power: float, dir_x: float, rng: Rng) -> void:
	_fire(KIND_SPARK, pos, color, power, Vector3(dir_x, 0.35, 0.0), 62.0, rng)


func ember_burst(pos: Vector3, color: Color, power: float, upward: float, rng: Rng) -> void:
	_fire(KIND_EMBER, pos, color, power, Vector3(0.0, maxf(0.2, upward), 0.0), 75.0, rng)


func ink_burst(pos: Vector3, color: Color, power: float, rng: Rng) -> void:
	_fire(KIND_INK, pos, color, power, Vector3(0.0, 1.0, 0.0), 150.0, rng)


func _fire(kind: int, pos: Vector3, color: Color, power: float,
		direction: Vector3, spread: float, rng: Rng) -> void:
	ensure_setup()
	var ratio := clampf(power, 0.1, 1.0)
	var budget_left := float(_budget[kind]) - _estimated(kind)
	if budget_left < float(AMOUNT[kind]) * 0.05:
		return
	ratio = minf(ratio, budget_left / float(AMOUNT[kind]))
	var limit := int(_max_slots[kind])
	var pick := -1
	var best := 1.0e30
	for i in limit:
		var slot: Dictionary = _slots[kind][i]
		if float(slot["busy"]) <= _time:
			pick = i
			break
		if float(slot["busy"]) < best:
			best = float(slot["busy"])
			pick = i
	if pick < 0:
		return

	var slot: Dictionary = _slots[kind][pick]
	var node: GPUParticles3D = slot["node"]
	var pm: ParticleProcessMaterial = slot["pm"]
	if node.is_inside_tree():
		node.global_position = pos
	else:
		node.position = pos
	if direction.length_squared() > 0.0001:
		pm.direction = direction.normalized()
	pm.spread = spread
	pm.color = color
	node.amount_ratio = clampf(ratio, 0.05, 1.0)
	node.seed = int(rng.next_uint())
	node.restart()
	node.emitting = true
	slot["busy"] = _time + float(node.lifetime) + 0.05
	slot["ratio"] = ratio


func _estimated(kind: int) -> float:
	var total := 0.0
	var pool: Array = _slots.get(kind, [])
	for slot: Dictionary in pool:
		if float(slot["busy"]) > _time:
			total += float(AMOUNT[kind]) * float(slot["ratio"])
	return total


func particle_count() -> int:
	return int(_estimated(KIND_SPARK) + _estimated(KIND_EMBER) + _estimated(KIND_INK))


func active_slot_count(kind: int) -> int:
	var count := 0
	var pool: Array = _slots.get(kind, [])
	for slot: Dictionary in pool:
		if float(slot["busy"]) > _time:
			count += 1
	return count


func clear() -> void:
	if not _built:
		return
	for kind in [KIND_SPARK, KIND_EMBER, KIND_INK]:
		var pool: Array = _slots.get(kind, [])
		for slot: Dictionary in pool:
			var node: GPUParticles3D = slot["node"]
			node.emitting = false
			slot["busy"] = 0.0
			slot["ratio"] = 0.0
