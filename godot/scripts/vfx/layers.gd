extends Node3D
## Pooled impact geometry — port of src/vfx/ImpactLayers.ts and
## ProjectileLayer.ts.
##
## Rings, smear arcs and ground decals are three fixed-capacity MultiMeshes
## (one draw call each); projectiles and zones are small fixed pools of
## MeshInstance3D quads. Spawning only writes instance data, so a rematch or a
## quality change never allocates nodes or materials. Presentation only.

const RING_SHADER := preload("res://shaders/shockwave_ring.gdshader")
const SMEAR_SHADER := preload("res://shaders/smear_arc.gdshader")
const DECAL_SHADER := preload("res://shaders/ground_decal.gdshader")
const PROJECTILE_SHADER := preload("res://shaders/projectile.gdshader")
const ZONE_SHADER := preload("res://shaders/zone.gdshader")

const RING_CAPACITY := 30
const SMEAR_CAPACITY := 22
const DECAL_CAPACITY := 16
const PROJECTILE_CAPACITY := 8
const ZONE_CAPACITY := 4

var ring_capacity := RING_CAPACITY
var smear_capacity := SMEAR_CAPACITY
var decal_capacity := DECAL_CAPACITY
var projectile_capacity := PROJECTILE_CAPACITY
var zone_capacity := ZONE_CAPACITY

var _built := false
var _quality := 1.0

var _ring_items: Array = []
var _smear_items: Array = []
var _decal_items: Array = []
var _ring_cursor := 0
var _smear_cursor := 0
var _decal_cursor := 0

var _ring_mm: MultiMesh
var _ring_node: MultiMeshInstance3D
var _ring_mat: ShaderMaterial

var _smear_mm: MultiMesh
var _smear_node: MultiMeshInstance3D
var _smear_mat: ShaderMaterial

var _decal_mm: MultiMesh
var _decal_node: MultiMeshInstance3D
var _decal_mat: ShaderMaterial

var _projectile_slots: Array = []
var _zone_slots: Array = []
var _projectile_seen := {}


func _ready() -> void:
	ensure_setup()


func ensure_setup() -> void:
	if _built:
		return
	_built = true

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE

	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mat.render_priority = 5
	_ring_node = _make_multimesh(quad, _ring_mat, ring_capacity, false, true)
	_ring_mm = _ring_node.multimesh
	for i in ring_capacity:
		_ring_items.append({
			"active": false, "pos": Vector3.ZERO, "color": Color.WHITE,
			"start": 0.25, "end": 1.4, "life": 0.32, "age": 0.0,
			"alpha": 0.7, "mode": 1,
		})

	_smear_mat = ShaderMaterial.new()
	_smear_mat.shader = SMEAR_SHADER
	_smear_mat.render_priority = 8
	_smear_node = _make_multimesh(quad, _smear_mat, smear_capacity, true, true)
	_smear_mm = _smear_node.multimesh
	for i in smear_capacity:
		_smear_items.append({
			"active": false, "pos": Vector3.ZERO, "color": Color.WHITE,
			"alpha": 0.7, "angle": 0.0, "span": 1.4, "thickness": 0.09,
			"radius": 1.0, "life": 0.18, "age": 0.0, "seed": 0.0,
		})

	_decal_mat = ShaderMaterial.new()
	_decal_mat.shader = DECAL_SHADER
	_decal_mat.render_priority = 1
	_decal_node = _make_multimesh(quad, _decal_mat, decal_capacity, false, true)
	_decal_mm = _decal_node.multimesh
	for i in decal_capacity:
		_decal_items.append({
			"active": false, "pos": Vector3.ZERO, "color": Color.WHITE,
			"radius": 1.0, "life": 7.0, "age": 0.0, "alpha": 0.65,
		})

	for i in projectile_capacity:
		_projectile_slots.append(_make_projectile_slot(i))
	for i in zone_capacity:
		_zone_slots.append(_make_zone_slot(i))

	set_quality_scale(_quality)


func _make_multimesh(mesh: Mesh, mat: Material, capacity: int, use_colors: bool, use_custom: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_colors
	mm.use_custom_data = use_custom
	mm.mesh = mesh
	mm.instance_count = capacity
	mm.visible_instance_count = 0

	var node := MultiMeshInstance3D.new()
	node.name = "vfx_layer_%d" % capacity
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 64.0
	node.visible = false
	add_child(node)
	return node


func _make_projectile_slot(index: int) -> Dictionary:
	var mat := ShaderMaterial.new()
	mat.shader = PROJECTILE_SHADER
	mat.render_priority = 9
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var node := MeshInstance3D.new()
	node.name = "vfx_projectile_%d" % index
	node.mesh = quad
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 16.0
	node.visible = false
	add_child(node)
	return {"node": node, "mat": mat, "id": -1, "active": false, "mode": -1}


func _make_zone_slot(index: int) -> Dictionary:
	var mat := ShaderMaterial.new()
	mat.shader = ZONE_SHADER
	mat.render_priority = 2
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var node := MeshInstance3D.new()
	node.name = "vfx_zone_%d" % index
	node.mesh = quad
	node.material_override = mat
	node.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 32.0
	node.visible = false
	add_child(node)
	return {"node": node, "mat": mat, "id": -1, "active": false}


func set_quality_scale(scale: float) -> void:
	_quality = clampf(scale, 0.0, 1.5)
	if not _built:
		return
	for mat: ShaderMaterial in [_ring_mat, _smear_mat, _decal_mat]:
		mat.set_shader_parameter("quality_scale", _quality)
	for slot: Dictionary in _projectile_slots:
		(slot["mat"] as ShaderMaterial).set_shader_parameter("quality_scale", _quality)
		(slot["mat"] as ShaderMaterial).set_shader_parameter("glow", 0.7 + 0.3 * _quality)
	for slot: Dictionary in _zone_slots:
		(slot["mat"] as ShaderMaterial).set_shader_parameter("quality_scale", _quality)


# --- shockwave rings -------------------------------------------------------

## mode 0 = flat on the floor, 1 = vertical ring facing the camera.
func spawn_ring(pos: Vector3, color: Color, start_radius := 0.25, end_radius := 1.4,
		life := 0.32, alpha := 0.7, mode := 1) -> void:
	ensure_setup()
	var slot := _acquire(_ring_items, _ring_cursor)
	_ring_cursor = (slot + 1) % ring_capacity
	var item: Dictionary = _ring_items[slot]
	item["active"] = true
	item["pos"] = pos
	item["color"] = color
	item["start"] = maxf(0.01, start_radius)
	item["end"] = maxf(start_radius, end_radius)
	item["life"] = maxf(0.05, life)
	item["age"] = 0.0
	item["alpha"] = alpha
	item["mode"] = mode


# --- smear arcs ------------------------------------------------------------

func spawn_smear(pos: Vector3, color: Color, radius := 1.0, angle := 0.0,
		span := 1.4, thickness := 0.09, life := 0.18, alpha := 0.72) -> void:
	ensure_setup()
	var slot := _acquire(_smear_items, _smear_cursor)
	_smear_cursor = (slot + 1) % smear_capacity
	var item: Dictionary = _smear_items[slot]
	item["active"] = true
	item["pos"] = pos
	item["color"] = color
	item["alpha"] = alpha
	item["angle"] = angle
	item["span"] = span
	item["thickness"] = thickness
	item["radius"] = maxf(0.1, radius)
	item["life"] = maxf(0.04, life)
	item["age"] = 0.0
	item["seed"] = fmod(float(slot) * 0.61, 1.0)


# --- ground decals ---------------------------------------------------------

func spawn_decal(pos: Vector3, color: Color, radius := 1.2, life := 7.0, alpha := 0.65) -> void:
	ensure_setup()
	var slot := _acquire(_decal_items, _decal_cursor)
	_decal_cursor = (slot + 1) % decal_capacity
	var item: Dictionary = _decal_items[slot]
	item["active"] = true
	item["pos"] = Vector3(pos.x, 0.026, pos.z)
	item["color"] = color
	item["radius"] = maxf(0.2, radius)
	item["life"] = maxf(0.2, life)
	item["age"] = 0.0
	item["alpha"] = alpha


func _acquire(items: Array, cursor: int) -> int:
	var count := items.size()
	for i in count:
		var idx := (cursor + i) % count
		if not bool(items[idx]["active"]):
			return idx
	return cursor % count


# --- frame update ----------------------------------------------------------

func update(dt: float) -> void:
	if not _built:
		return
	_update_rings(dt)
	_update_smears(dt)
	_update_decals(dt)


func _update_rings(dt: float) -> void:
	var write := 0
	for item: Dictionary in _ring_items:
		if not bool(item["active"]):
			continue
		var age := float(item["age"]) + dt
		item["age"] = age
		var life := float(item["life"])
		if age >= life:
			item["active"] = false
			continue
		var progress := clampf(age / life, 0.0, 1.0)
		var radius := lerpf(float(item["start"]), float(item["end"]), _ease_out_cubic(progress))
		var basis := Basis.IDENTITY
		if int(item["mode"]) == 0:
			basis = Basis(Vector3(1.0, 0.0, 0.0), -PI * 0.5)
		basis = basis * Basis.from_scale(Vector3(radius, radius, radius))
		_ring_mm.set_instance_transform(write, Transform3D(basis, item["pos"]))
		var color: Color = item["color"]
		_ring_mm.set_instance_custom_data(write, Color(color.r, color.g, color.b,
			float(item["alpha"]) * pow(1.0 - progress, 1.3)))
		write += 1
	_ring_mm.visible_instance_count = write
	_ring_node.visible = write > 0


func _update_smears(dt: float) -> void:
	var write := 0
	for item: Dictionary in _smear_items:
		if not bool(item["active"]):
			continue
		var age := float(item["age"]) + dt
		item["age"] = age
		var life := float(item["life"])
		if age >= life:
			item["active"] = false
			continue
		var progress := clampf(age / life, 0.0, 1.0)
		var radius := float(item["radius"]) * (3.5 + progress * 0.8)
		var basis := Basis(Vector3(0.0, 0.0, 1.0), float(item["angle"]) + progress * 0.35)
		basis = basis * Basis.from_scale(Vector3(radius, radius, radius))
		_smear_mm.set_instance_transform(write, Transform3D(basis, item["pos"]))
		var color: Color = item["color"]
		_smear_mm.set_instance_color(write, Color(color.r, color.g, color.b,
			float(item["alpha"]) * pow(1.0 - progress, 1.5)))
		_smear_mm.set_instance_custom_data(write, Color(float(item["span"]),
			float(item["thickness"]), float(item["seed"]), 0.0))
		write += 1
	_smear_mm.visible_instance_count = write
	_smear_node.visible = write > 0


func _update_decals(dt: float) -> void:
	var write := 0
	for item: Dictionary in _decal_items:
		if not bool(item["active"]):
			continue
		var age := float(item["age"]) + dt
		item["age"] = age
		var life := float(item["life"])
		if age >= life:
			item["active"] = false
			continue
		var fade_in := minf(1.0, age / 0.09)
		var fade_out := minf(1.0, (life - age) / 1.2)
		var grow := 0.82 + 0.18 * _ease_out_cubic(minf(1.0, age / 0.2))
		var radius := float(item["radius"]) * grow
		var basis := Basis(Vector3(1.0, 0.0, 0.0), -PI * 0.5)
		basis = basis * Basis.from_scale(Vector3(radius, radius, radius))
		_decal_mm.set_instance_transform(write, Transform3D(basis, item["pos"]))
		var color: Color = item["color"]
		_decal_mm.set_instance_custom_data(write, Color(color.r, color.g, color.b,
			float(item["alpha"]) * fade_in * fade_out))
		write += 1
	_decal_mm.visible_instance_count = write
	_decal_node.visible = write > 0


func _ease_out_cubic(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0)


# --- projectiles / zones (mirror Battle.projectiles / Battle.zones) --------

func sync_projectiles(projectiles: Array, time: float) -> void:
	ensure_setup()
	_projectile_seen.clear()
	for entry: Variant in projectiles:
		if not (entry is Dictionary):
			continue
		var data: Dictionary = entry
		if bool(data.get("consumed", false)):
			continue
		var id := int(data.get("id", -1))
		_projectile_seen[id] = true
		var slot := _find_slot(_projectile_slots, id)
		if slot < 0:
			slot = _acquire_slot(_projectile_slots)
		if slot < 0:
			continue
		var visual: Dictionary = _projectile_slots[slot]
		visual["id"] = id
		visual["active"] = true
		var kind := String(data.get("kind", "solar_lance"))
		var mode := 0 if kind == "solar_lance" else 1
		var mat: ShaderMaterial = visual["mat"]
		if int(visual["mode"]) != mode:
			visual["mode"] = mode
			mat.set_shader_parameter("mode", float(mode))
		var color := _as_color(data.get("color", null), Color("#ffd34d"))
		mat.set_shader_parameter("color", color)
		mat.set_shader_parameter("time", time)
		var max_life := maxf(1.0, float(data.get("maxLife", 1.0)))
		var ratio := float(data.get("life", max_life)) / max_life
		mat.set_shader_parameter("alpha", clampf(ratio * 9.0, 0.08, 1.0))
		mat.set_shader_parameter("quality_scale", _quality)

		var radius := maxf(0.12, float(data.get("radius", 0.3)))
		var node: MeshInstance3D = visual["node"]
		if mode == 0:
			node.scale = Vector3(radius * 5.2, radius * 1.75, 1.0)
		elif kind == "void_shard":
			node.scale = Vector3(radius * 1.9, radius * 1.9, 1.0)
		else:
			node.scale = Vector3(radius * 2.45, radius * 2.45, 1.0)
		var pos := Vector3(float(data.get("x", 0.0)), float(data.get("y", 0.0)), float(data.get("z", 0.0)))
		node.position = pos
		var vx := float(data.get("vx", 0.0))
		var vy := float(data.get("vy", 0.0))
		if absf(vx) + absf(vy) > 0.001:
			node.rotation = Vector3(0.0, 0.0, atan2(vy, vx))
		else:
			node.rotation = Vector3.ZERO
		node.visible = true

	for visual: Dictionary in _projectile_slots:
		if not bool(visual["active"]):
			continue
		if _projectile_seen.has(int(visual["id"])):
			continue
		visual["active"] = false
		(visual["node"] as MeshInstance3D).visible = false


func sync_zones(zones: Array, time: float) -> void:
	ensure_setup()
	var seen := {}
	for entry: Variant in zones:
		if not (entry is Dictionary):
			continue
		var data: Dictionary = entry
		var id := int(data.get("id", -1))
		seen[id] = true
		var slot := _find_slot(_zone_slots, id)
		if slot < 0:
			slot = _acquire_slot(_zone_slots)
		if slot < 0:
			continue
		var visual: Dictionary = _zone_slots[slot]
		visual["id"] = id
		visual["active"] = true
		var mat: ShaderMaterial = visual["mat"]
		mat.set_shader_parameter("color", _as_color(data.get("color", null), Color("#a99cff")))
		mat.set_shader_parameter("time", time)
		var delay := maxf(1.0, float(data.get("delay", 60.0)))
		mat.set_shader_parameter("progress", clampf(float(data.get("age", 0.0)) / delay, 0.0, 1.0))
		var fade := 0.5 if bool(data.get("exploded", false)) else minf(1.0, 0.35 + float(data.get("age", 0.0)) / 5.0)
		mat.set_shader_parameter("alpha", fade)
		mat.set_shader_parameter("quality_scale", _quality)
		var node: MeshInstance3D = visual["node"]
		node.position = Vector3(float(data.get("x", 0.0)), float(data.get("y", 0.0)) + 0.03, float(data.get("z", 0.0)))
		node.scale = Vector3.ONE * maxf(0.2, float(data.get("radius", 1.0))) * 2.25
		node.visible = true

	for visual: Dictionary in _zone_slots:
		if not bool(visual["active"]):
			continue
		if seen.has(int(visual["id"])):
			continue
		visual["active"] = false
		(visual["node"] as MeshInstance3D).visible = false


func _find_slot(slots: Array, id: int) -> int:
	for i in slots.size():
		var slot: Dictionary = slots[i]
		if bool(slot["active"]) and int(slot["id"]) == id:
			return i
	return -1


func _acquire_slot(slots: Array) -> int:
	for i in slots.size():
		if not bool(slots[i]["active"]):
			return i
	return -1


# --- housekeeping ----------------------------------------------------------

func clear() -> void:
	if not _built:
		return
	for item: Dictionary in _ring_items:
		item["active"] = false
	for item: Dictionary in _smear_items:
		item["active"] = false
	for item: Dictionary in _decal_items:
		item["active"] = false
	for visual: Dictionary in _projectile_slots:
		visual["active"] = false
		(visual["node"] as MeshInstance3D).visible = false
	for visual: Dictionary in _zone_slots:
		visual["active"] = false
		(visual["node"] as MeshInstance3D).visible = false
	_ring_mm.visible_instance_count = 0
	_smear_mm.visible_instance_count = 0
	_decal_mm.visible_instance_count = 0
	_ring_node.visible = false
	_smear_node.visible = false
	_decal_node.visible = false


func active_counts() -> Dictionary:
	var rings := 0
	var smears := 0
	var decals := 0
	for item: Dictionary in _ring_items:
		if bool(item["active"]):
			rings += 1
	for item: Dictionary in _smear_items:
		if bool(item["active"]):
			smears += 1
	for item: Dictionary in _decal_items:
		if bool(item["active"]):
			decals += 1
	var projectiles := 0
	for slot: Dictionary in _projectile_slots:
		if bool(slot["active"]):
			projectiles += 1
	var zones := 0
	for slot: Dictionary in _zone_slots:
		if bool(slot["active"]):
			zones += 1
	return {"rings": rings, "smears": smears, "decals": decals,
		"projectiles": projectiles, "zones": zones}


func _as_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String:
		return Color.from_string(value, fallback)
	return fallback
