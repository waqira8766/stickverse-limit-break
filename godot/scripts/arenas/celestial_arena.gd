class_name CelestialArena
extends Node3D
## Procedural Celestial Torii stage — port of src/arenas/CelestialArena.ts.
##
## Built entirely in code (merged primitive meshes + runtime-painted
## ImageTextures; no editor import, no external assets, no network). The
## platform floor carries a StaticBody3D so fighters and ragdolls land on the
## stage. PRESENTATION ONLY: update(dt, elapsed) never touches combat state —
## all placement variation comes from the seeded Rng stream (0xa2e75011, the
## TS arena seed) so rebuilds are reproducible.

const U := preload("res://scripts/arenas/arena_mesh_util.gd")
const EventBus := preload("res://scripts/core/event_bus.gd")

const ARENA_SEED := 0xa2e75011
## Debris palette handed to VFX/physics on a lantern break (TS spawnDebris).
const LANTERN_DEBRIS_PALETTE := ["#6d615f", "#918982", "#403a44"]

@export_range(0, 3, 1) var quality: int = 2:
	set(value):
		quality = clampi(value, 0, 3)
## Multiplier on ambient particle counts (matches the TS particleBudget).
@export_range(0.05, 2.0, 0.05) var particle_budget: float = 1.0
## World-space transforms of the breakable stone lanterns (also readable via
## `breakables`, which carries the gameplay-facing x/z/radius/height fields).
@export var lantern_transforms: Array[Transform3D] = []

var scenery: Node3D
var fx: Node3D
var environment_node: WorldEnvironment
var environment: Environment
var sky_material: ProceduralSkyMaterial
var floor_body: StaticBody3D
## Array of Dictionaries: {index, x, z, radius, height, scale, broken, node}.
var breakables: Array = []

var _rng: Rng
var _q: Dictionary = {}
var _cloud_sea: MeshInstance3D
var _second_cloud: MeshInstance3D
var _cloud_material: StandardMaterial3D
var _petal_mm: MultiMesh
var _petal_data: Array = []
var _banner_cloths: Array = []
var _bird_mm: MultiMesh
var _bird_data: Array = []
var _ember_mm: MultiMesh
var _ember_data: Array = []
var _dust_mm: MultiMesh
var _dust_data: Array = []
var _glow_mm: MultiMesh
var _window_mm: MultiMesh
var _lantern_window_instances: Array = []
var _bell: Node3D
var _bell_swing := 0.0
var _bell_velocity := 0.0
# Textures painted once per arena and shared by every builder.
var _floor_tex: ImageTexture
var _stone_tex: ImageTexture
var _wood_tex: ImageTexture
var _glow_tex: ImageTexture


func _ready() -> void:
	name = "CelestialArena"
	_rng = Rng.new(ARENA_SEED)
	_q = U.quality_info(quality)
	_floor_tex = U.floor_texture()
	_stone_tex = U.stone_texture()
	_wood_tex = U.wood_texture()
	_glow_tex = U.glow_texture(U.rgb("#ffc983"))
	scenery = Node3D.new()
	scenery.name = "Scenery"
	fx = Node3D.new()
	fx.name = "Fx"
	add_child(scenery)
	add_child(fx)
	_build_environment()
	_build_lights()
	_build_lighting_props()
	_build_stage()
	_build_torii()
	_build_shrines()
	_build_lanterns()
	_build_banners()
	_build_floating_rocks()
	_build_bell()
	_build_particles()


# ------------------------------------------------------------- public API

## Presentation-only frame update. dt/elapsed are the renderer clock (seconds);
## nothing here reads OS time or writes simulation state.
func update(dt: float, elapsed: float) -> void:
	# Cloud sea drift (positions echo the TS shader drift).
	_cloud_sea.position.x = sin(elapsed * 0.004) * 3.0
	_second_cloud.position.x = cos(elapsed * 0.0031) * 6.0
	_cloud_material.uv1_offset = Vector3(elapsed * 0.0035, elapsed * 0.0028, 0.0)

	for i in _petal_data.size():
		var p: Dictionary = _petal_data[i]
		var t: float = elapsed * float(p["speed"]) + float(p["phase"])
		var x: float = float(p["base_x"]) + sin(t * 0.6) * float(p["swing"]) + sin(t * 1.7) * 0.2
		var y: float = fposmod(fposmod(float(p["base_y"]) - elapsed * float(p["speed"]) * 0.5, 14.0) + 14.0, 14.0) - 0.5
		var z: float = float(p["base_z"]) + cos(t * 0.4) * float(p["swing"]) * 0.4
		var basis := Basis.from_euler(Vector3(t * 0.9, t * 0.7, t * 1.3)) * Basis.from_scale(Vector3.ONE * float(p["size"]))
		_petal_mm.set_instance_transform(i, Transform3D(basis, Vector3(x, y, z)))

	for banner: Dictionary in _banner_cloths:
		var cloth: MeshInstance3D = banner["cloth"]
		var phase: float = banner["phase"]
		cloth.rotation.z = float(banner["base_rotation"]) + sin(elapsed * 0.9 + phase) * 0.035 + sin(elapsed * 2.3 + phase) * 0.012
		cloth.rotation.x = sin(elapsed * 0.6 + phase) * 0.02

	for i in _ember_data.size():
		var p: Dictionary = _ember_data[i]
		var phase: float = p["phase"]
		var speed: float = p["speed"]
		var pos := Vector3(
			float(p["x"]) + sin(elapsed * 0.2 + phase) * 0.001,
			float(p["base_y"]) + sin(elapsed * speed + phase) * 0.9 + fposmod(elapsed * speed * 0.25, 2.0),
			float(p["z"]))
		var basis := Basis.from_scale(Vector3.ONE * float(p["scale"]))
		var color := Color(1.0, 1.0, 1.0, 0.22 + (sin(elapsed * 2.1 + phase) * 0.5 + 0.5) * 0.4)
		_ember_mm.set_instance_transform(i, Transform3D(basis, pos))
		_ember_mm.set_instance_color(i, color)

	for i in _dust_data.size():
		var p: Dictionary = _dust_data[i]
		var pos := Vector3(float(p["x"]), float(p["y"]), float(p["z"]))
		var basis := Basis.from_scale(Vector3.ONE * float(p["scale"]))
		_dust_mm.set_instance_transform(i, Transform3D(basis, pos))
		_dust_mm.set_instance_color(i, Color(1.0, 0.88, 0.71, 0.08 + (sin(elapsed * 0.3 + float(p["phase"])) * 0.5 + 0.5) * 0.1))

	for i in _bird_data.size():
		var p: Dictionary = _bird_data[i]
		var a: float = elapsed * float(p["speed"]) + float(p["phase"])
		var pos := Vector3(cos(a) * float(p["radius"]), float(p["y"]) + sin(a * 2.1) * 0.7, -22.0 + sin(a) * float(p["radius"]) * 0.35)
		var basis := Basis.from_euler(Vector3(0.0, -a + PI / 2.0, 0.0)) * Basis.from_scale(Vector3.ONE * float(p["scale"]))
		_bird_mm.set_instance_transform(i, Transform3D(basis, pos))

	# Bell damped spring (runs on presentation dt, never on sim ticks).
	if _bell_swing != 0.0 or _bell_velocity != 0.0:
		_bell_velocity += (-_bell_swing * 6.0 - _bell_velocity * 1.4) * dt
		_bell_swing += _bell_velocity * dt
		if absf(_bell_swing) < 0.0005 and absf(_bell_velocity) < 0.0005:
			_bell_swing = 0.0
			_bell_velocity = 0.0
		_bell.rotation.z = _bell_swing

	# Lantern glow pulse (alpha per instance; broken lanterns stay at zero scale).
	for i in breakables.size():
		var lantern: Dictionary = breakables[i]
		if bool(lantern["broken"]):
			continue
		var pulse := 0.3 + sin(elapsed * 2.4 + float(lantern["z"])) * 0.06
		_glow_mm.set_instance_color(i, Color(1.0, 1.0, 1.0, pulse))


## API parity with the TS sky-dome follow; the procedural sky is infinite, so
## this is a stable no-op the StageManager can keep calling.
func follow_camera(_camera_position: Vector3) -> void:
	pass


## Nudge the shrine bell (KO / ultimate beats).
func ring_bell(strength := 1.0) -> void:
	_bell_velocity += strength * 0.05


## Break a stone lantern: hides the prop, zeroes its glow/window instances and
## emits SvcEvents Names.VFX {kind:"lantern_break", ...} so VFX/physics can
## spawn debris without coupling to the arena. Returns the lantern record, or
## an empty Dictionary for unknown/already-broken lanterns.
func break_lantern(index: int) -> Dictionary:
	if index < 0 or index >= breakables.size():
		return {}
	var lantern: Dictionary = breakables[index]
	if bool(lantern["broken"]):
		return {}
	lantern["broken"] = true
	(lantern["node"] as MeshInstance3D).visible = false
	_glow_mm.set_instance_transform(index, Transform3D(Basis(), Vector3(0.0, -999.0, 0.0)))
	for instance: int in _lantern_window_instances[index]:
		_window_mm.set_instance_transform(instance, Transform3D(Basis(), Vector3(0.0, -999.0, 0.0)))
	var payload := {
		"kind": "lantern_break",
		"index": index,
		"x": float(lantern["x"]),
		"y": float(lantern["height"]) * 0.6,
		"z": float(lantern["z"]),
		"height": float(lantern["height"]),
		"scale": float(lantern["scale"]),
		"color": "#918982",
		"palette": LANTERN_DEBRIS_PALETTE.duplicate(),
		"radius": float(lantern["radius"]),
	}
	var bus := _events()
	if bus != null:
		bus.emit_event(EventBus.Names.VFX, payload)
	return lantern


## Number of breakable stone lanterns on the platform (spec: 6).
func lantern_count() -> int:
	return breakables.size()


## Index of the closest unbroken lantern within radius, or -1 (TS parity).
func nearest_breakable(x: float, z: float, radius := 2.4) -> int:
	var best := -1
	var best_dist := radius
	for i in breakables.size():
		var l: Dictionary = breakables[i]
		if bool(l["broken"]):
			continue
		var d := Vector2(float(l["x"]) - x, float(l["z"]) - z).length()
		if d < best_dist:
			best_dist = d
			best = i
	return best


## Stage platform the fighters collide with (floor top at y = 0,
## matching SimConst.Arena.FLOOR_Y).
func floor_collider() -> StaticBody3D:
	return floor_body


func cloud_material() -> StandardMaterial3D:
	return _cloud_material


## Teardown: detaches the node and frees the whole subtree (Godot reference
## counting releases the merged meshes/materials/textures). The WorldEnvironment
## leaves with it, so whatever environment the scene used before is restored
## automatically. The free is deferred so dispose() can run on the node itself.
## After the call, is_instance_valid() stays true until the frame ends.
func dispose() -> void:
	breakables.clear()
	var parent := get_parent()
	if parent != null:
		parent.remove_child(self)
	call_deferred("free")


# ---------------------------------------------------------------- builders

func _build_environment() -> void:
	sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = U.rgb("#1a1938")
	sky_material.sky_horizon_color = U.rgb("#f3a466")
	sky_material.sky_curve = 0.12
	sky_material.sky_energy_multiplier = 1.0
	sky_material.ground_bottom_color = U.rgb("#55466d")
	sky_material.ground_horizon_color = U.rgb("#f3a466")
	sky_material.ground_curve = 0.08
	sky_material.ground_energy_multiplier = 1.0
	sky_material.sun_angle_max = 28.0
	sky_material.sun_curve = 0.12
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	# HemisphereLight stand-in: sky-tinted ambient with a warm floor bounce.
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = U.rgb("#aab8ff")
	environment.ambient_light_energy = 0.85
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = U.rgb("#3a304f")
	environment.fog_depth_begin = 38.0
	environment.fog_depth_end = 128.0
	environment.fog_sky_affect = 0.3
	environment_node = WorldEnvironment.new()
	environment_node.name = "ArenaEnvironment"
	environment_node.environment = environment
	add_child(environment_node)


func _build_lights() -> void:
	var shadows := bool(_q["shadows"])
	var light := DirectionalLight3D.new()
	light.name = "Sun"
	light.light_color = U.rgb("#ffd0a3")
	light.light_energy = 1.7
	light.shadow_enabled = shadows
	var dir := Vector3(-8.0, -16.0, -9.0).normalized()
	light.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), Vector3(8.0, 16.0, 9.0))
	add_child(light)

	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.light_color = U.rgb("#7a88ff")
	fill.light_energy = 0.5
	fill.transform = Transform3D(Basis.looking_at(Vector3(10.0, -8.0, 8.0).normalized(), Vector3.UP), Vector3(-10.0, 8.0, -8.0))
	add_child(fill)

	var rim := DirectionalLight3D.new()
	rim.name = "Rim"
	rim.light_color = U.rgb("#ff8c5a")
	rim.light_energy = 0.4
	rim.transform = Transform3D(Basis.looking_at(Vector3(2.0, -3.0, -14.0).normalized(), Vector3.UP), Vector3(-2.0, 3.0, 14.0))
	add_child(rim)


func _build_lighting_props() -> void:
	var warm := OmniLight3D.new()
	warm.name = "ToriiWarm"
	warm.light_color = U.rgb("#ffbd7a")
	warm.light_energy = 1.6
	warm.omni_range = 18.0
	warm.position = Vector3(0.0, 4.5, -7.0)
	add_child(warm)
	var front := OmniLight3D.new()
	front.name = "StageFront"
	front.light_color = U.rgb("#ffd7b0")
	front.light_energy = 1.5
	front.omni_range = 30.0
	front.position = Vector3(0.0, 4.2, 9.5)
	add_child(front)


func _build_stage() -> void:
	var stage := Node3D.new()
	stage.name = "Stage"
	scenery.add_child(stage)

	# --- Collision: 30 x 0.4 x 12 floor slab, top face at y = 0 (the
	# SimConst.Arena.FLOOR_Y fight surface; one flat box, no seam bumps).
	floor_body = StaticBody3D.new()
	floor_body.name = "StageCollision"
	var shape := CollisionShape3D.new()
	var slab_shape := BoxShape3D.new()
	slab_shape.size = Vector3(30.0, 0.4, 12.0)
	shape.shape = slab_shape
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.2, 0.0)
	stage.add_child(floor_body)

	# --- Materials (one bucket each keeps the stage at ~8 draw calls).
	var floor_mat := U.textured("#ffffff", _floor_tex)
	# Denser flagstone read across the 30 m slab (box faces tile UV 0..1).
	floor_mat.uv1_scale = Vector3(2.0, 2.0, 1.0)
	var stone_mat := U.textured("#b4a8b0", _stone_tex, false, 0.94)
	var wood_mat := U.textured("#c47b55", _wood_tex, false, 0.82)
	var dark_mat := U.shaded("#2c2839", 0.92)
	var moss_mat := U.shaded("#577052", 0.95)
	var inlay_mat := U.unshaded("#e8b963", 0.5, null, true)
	var sigil_mat := U.unshaded("#f0c575", 0.17, U.sigil_texture("sun", U.rgb("#f0c575")), true)

	var parts: Array = []
	# Floor slab: 30 x 0.4 x 12, top face exactly at y = 0.
	parts.append(_part(U.box(Vector3(30.0, 0.4, 12.0)), floor_mat, U.xf(Vector3(0.0, -0.2, 0.0))))
	# Heavy cliff underside hanging below the slab.
	parts.append(_part(U.cylinder(15.1, 13.4, 2.1, 56), stone_mat, U.xf(Vector3(0.0, -1.45, 0.0), Vector3.ZERO, Vector3(1.0, 1.0, 0.4))))
	for i in 10:
		var a := (float(i) / 10.0) * TAU + _rng.range(-0.14, 0.14)
		var r := _rng.range(8.2, 13.2)
		var rock := U.rock(_rng.range(1.7, 3.2), 0, 0.35, 0x4000 + i)
		parts.append(_part(rock, stone_mat if i % 3 != 0 else dark_mat, U.xf(
			Vector3(cos(a) * r, -2.5 - _rng.range(0.4, 1.8), sin(a) * r * 0.42),
			Vector3(_rng.range(0.0, PI), _rng.range(0.0, PI), 0.0),
			Vector3(1.2, _rng.range(0.6, 1.2), 1.0))))
	# Rectangular rim trim framing the slab top.
	for sz: float in [-1.0, 1.0]:
		parts.append(_part(U.box(Vector3(30.7, 0.34, 0.34)), dark_mat, U.xf(Vector3(0.0, 0.0, sz * 6.0))))
	for sx: float in [-1.0, 1.0]:
		parts.append(_part(U.box(Vector3(0.34, 0.34, 12.0)), dark_mat, U.xf(Vector3(sx * 15.0, 0.0, 0.0))))
	# Inlaid solar seals + radial tick marks (just above the slab top).
	parts.append(_part(U.annulus_xy(5.25, 5.34, 80), inlay_mat, U.xf(Vector3(0.0, 0.005, 0.0), Vector3(-PI / 2.0, 0.0, 0.0), Vector3(1.0, 0.48, 1.0))))
	parts.append(_part(U.annulus_xy(7.6, 7.66, 80), inlay_mat, U.xf(Vector3(0.0, 0.004, 0.0), Vector3(-PI / 2.0, 0.0, 0.0), Vector3(1.0, 0.48, 1.0))))
	parts.append(_part(U.quad(7.0, 7.0), sigil_mat, U.xf(Vector3(0.0, 0.01, 0.0), Vector3(-PI / 2.0, 0.0, 0.0))))
	for i in 16:
		var angle := (float(i) / 16.0) * TAU
		parts.append(_part(U.box(Vector3(0.035, 0.012, 0.32)), inlay_mat, U.xf(
			Vector3(cos(angle) * 8.35, 0.006, sin(angle) * 8.35 * 0.42), Vector3(0.0, -angle, 0.0))))
	# Edge moss and grass along the slab perimeter.
	for i in 26:
		var t := _rng.next()
		var px := 0.0
		var pz := 0.0
		match i % 4:
			0:
				px = lerpf(-14.2, 14.2, t)
				pz = -5.4
			1:
				px = lerpf(-14.2, 14.2, t)
				pz = 5.4
			2:
				px = -14.4
				pz = lerpf(-5.2, 5.2, t)
			3:
				px = 14.4
				pz = lerpf(-5.2, 5.2, t)
		for j in 3:
			parts.append(_part(U.cone(0.03, _rng.range(0.18, 0.38), 3), moss_mat, U.xf(
				Vector3(px + _rng.range(-0.25, 0.25), 0.12, pz + _rng.range(-0.25, 0.25)))))
	# Stone procession steps off the back edge (z = -6).
	for i in 4:
		parts.append(_part(U.box(Vector3(6.6 - i * 0.3, 0.28, 1.1)), stone_mat, U.xf(
			Vector3(0.0, -0.54 - i * 0.25, -6.7 - i * 1.05))))
	_add_merged(stage, parts, bool(_q["shadows"]))


func _build_torii() -> void:
	var root_xf := U.xf(Vector3(0.0, -0.8, -10.2))
	var red := U.shaded("#b9492f", 0.7)
	var dark := U.shaded("#2c2839", 0.92)
	var gold := U.shaded("#d5a44a", 0.42, 0.55)
	var paper := U.unshaded("#f5eedc", 1.0, null, true)
	var sigil := U.unshaded("#e6bd6a", 1.0, U.sigil_texture("sun", U.rgb("#e6bd6a")), true)
	var parts: Array = []
	for sx: float in [-1.0, 1.0]:
		parts.append(_part(U.cylinder(0.34, 0.46, 8.2, 12), red, root_xf * U.xf(Vector3(sx * 2.6, 4.1, 0.0), Vector3(0.0, 0.0, sx * 0.03))))
		parts.append(_part(U.cylinder(0.55, 0.62, 0.5, 12), dark, root_xf * U.xf(Vector3(sx * 2.6, 0.25, 0.0))))
		# Gold collar rings: Godot tori are already XZ-flat (no TS -PI/2 flip).
		parts.append(_part(U.torus(0.47, 0.07, 14), gold, root_xf * U.xf(Vector3(sx * 2.6, 5.3, 0.0))))
	parts.append(_part(U.box(Vector3(6.8, 0.4, 0.55)), red, root_xf * U.xf(Vector3(0.0, 5.6, 0.0))))
	parts.append(_part(U.box(Vector3(8.4, 0.45, 0.8)), red, root_xf * U.xf(Vector3(0.0, 7.8, 0.0))))
	parts.append(_part(U.box(Vector3(9.2, 0.28, 1.05)), dark, root_xf * U.xf(Vector3(0.0, 8.15, 0.0))))
	for sx: float in [-1.0, 1.0]:
		parts.append(_part(U.box(Vector3(1.4, 0.24, 0.95)), dark, root_xf * U.xf(Vector3(sx * 4.7, 8.38, 0.0), Vector3(0.0, 0.0, sx * 0.16))))
	# Plaque with the original solar sigil.
	parts.append(_part(U.box(Vector3(1.3, 1.15, 0.2)), dark, root_xf * U.xf(Vector3(0.0, 6.62, 0.38))))
	parts.append(_part(U.quad(1.0, 1.0), sigil, root_xf * U.xf(Vector3(0.0, 6.62, 0.495))))
	# Shimenawa rope with folded paper.
	var rope_points: Array = []
	for i in 17:
		var t := float(i) / 16.0
		rope_points.append(Vector3(-3.1 + t * 6.2, 5.15 - sin(t * PI) * 0.5, 0.35))
	parts.append(_part(U.tube_along(rope_points, 0.055, 5), gold, root_xf))
	for i in 5:
		var x := -2.4 + i * 1.2
		var y := 5.15 - sin(((x + 3.1) / 6.2) * PI) * 0.5 - 0.38
		var tilt := 0.06 if i % 2 == 0 else -0.06
		parts.append(_part(U.quad(0.22, 0.5), paper, root_xf * U.xf(Vector3(x, y, 0.37), Vector3(0.0, 0.0, tilt))))
	_add_merged(scenery, parts, bool(_q["shadows"]))

	# Second, smaller gate for depth.
	var small_xf := U.xf(Vector3(17.0, -2.2, -17.0), Vector3(0.0, -0.16, 0.0), Vector3.ONE * 0.72)
	var small_parts: Array = []
	for sx: float in [-1.0, 1.0]:
		small_parts.append(_part(U.cylinder(0.28, 0.34, 5.4, 10), red, small_xf * U.xf(Vector3(sx * 2.2, 2.7, 0.0))))
	small_parts.append(_part(U.box(Vector3(6.1, 0.36, 0.4)), red, small_xf * U.xf(Vector3(0.0, 4.4, 0.0))))
	small_parts.append(_part(U.box(Vector3(6.8, 0.3, 0.6)), dark, small_xf * U.xf(Vector3(0.0, 5.25, 0.0))))
	_add_merged(scenery, small_parts, bool(_q["shadows"]))


func _build_shrines() -> void:
	var stone := U.textured("#b4a8b0", _stone_tex, false, 0.94)
	var wood := U.shaded("#c47b55", 0.82)
	var roof := U.shaded("#283f45", 0.78)
	var dark := U.shaded("#2c2839", 0.92)
	var gold := U.shaded("#d5a44a", 0.42, 0.55)
	var window_mat := U.unshaded("#ffc177", 0.86)
	var lantern_mat := U.unshaded("#ffb45f", 0.9)

	for pagoda: Array in [[-19.0, -23.0, 1.1, 0.22], [22.0, -28.0, 1.25, -0.32]]:
		var px: float = pagoda[0]
		var pz: float = pagoda[1]
		var p_scale: float = pagoda[2]
		var p_rot: float = pagoda[3]
		var g := U.xf(Vector3(px, -3.6, pz), Vector3(0.0, p_rot, 0.0), Vector3.ONE * p_scale)
		var parts: Array = []
		parts.append(_part(U.box(Vector3(8.0, 1.8, 6.0)), stone, g * U.xf(Vector3(0.0, -0.6, 0.0))))
		for tier in 3:
			var y := 1.0 + tier * 3.2
			var width := 6.2 - tier * 0.9
			parts.append(_part(U.box(Vector3(width, 2.1, width * 0.72)), wood, g * U.xf(Vector3(0.0, y, 0.0))))
			parts.append(_part(U.cylinder(0.1, width * 0.95, 1.05, 4), roof, g * U.xf(
				Vector3(0.0, y + 1.55, 0.0), Vector3(0.0, PI / 4.0, 0.0), Vector3(1.0, 1.0, 0.74))))
			parts.append(_part(U.box(Vector3(width * 1.25, 0.13, width * 0.94)), dark, g * U.xf(Vector3(0.0, y + 2.02, 0.0))))
			parts.append(_part(U.box(Vector3(width * 1.08, 0.07, width * 0.82)), gold, g * U.xf(Vector3(0.0, y + 1.98, 0.0))))
			for sx: float in [-1.0, 1.0]:
				parts.append(_part(U.quad(0.5, 0.72), window_mat, g * U.xf(Vector3(sx * width * 0.32, y + 0.1, width * 0.365))))
			parts.append(_part(U.box(Vector3(0.08, 0.02, 0.08)), gold, g * U.xf(Vector3(0.0, y + 2.15 + tier * 0.05, 0.0))))
		# Top finial.
		parts.append(_part(U.cylinder(0.08, 0.14, 3.2, 8), gold, g * U.xf(Vector3(0.0, 10.3, 0.0))))
		for i in 3:
			parts.append(_part(U.torus(0.55 - i * 0.12, 0.035, 14), gold, g * U.xf(Vector3(0.0, 9.4 + i * 0.4, 0.0))))
		# Hanging lanterns.
		for sx: float in [-1.0, 1.0]:
			parts.append(_part(U.sphere(0.4, 10, 8), lantern_mat, g * U.xf(Vector3(sx * 3.7, 2.2, 1.9))))
			parts.append(_part(U.cylinder(0.012, 0.012, 2.1, 4), dark, g * U.xf(Vector3(sx * 3.7, 3.4, 1.9))))
		_add_merged(scenery, parts, bool(_q["shadows"]))

	# Remote mountain silhouettes.
	var ridge_mat := U.shaded("#493d5d", 1.0)
	var ridge_parts: Array = []
	for i in 9:
		var x := -70.0 + i * 18.0 + _rng.range(-4.0, 4.0)
		var z := -60.0 - _rng.range(0.0, 25.0)
		var h := _rng.range(14.0, 35.0)
		ridge_parts.append(_part(U.cone(_rng.range(11.0, 23.0), h, 5), ridge_mat, U.xf(
			Vector3(x, -20.0 + h * 0.4, z), Vector3(0.0, _rng.range(0.0, PI), 0.0))))
	_add_merged(scenery, ridge_parts, false)


func _build_lanterns() -> void:
	# Shared materials: the lantern bodies are one vertex-colored surface each
	# (stone texture x per-part tint), glows and windows are two MultiMeshes.
	var lantern_mat := U.textured("#ffffff", _stone_tex, false, 0.94)
	lantern_mat.vertex_color_use_as_albedo = true
	var stone := U.rgb("#b4a8b0")
	var dark := U.rgb("#2c2839")
	var gold := U.rgb("#d5a44a")
	var window_mat := U.unshaded("#ffd08a", 0.95)
	var glow_mat := U.additive("#ffb664", 0.4, _glow_tex)
	# Per-instance colors drive the glow pulse (vertex color = albedo).
	glow_mat.vertex_color_use_as_albedo = true

	# Six breakable stone lanterns flanking the fight line (spec: 6 props).
	var placements: Array = [
		[-7.2, -2.2, 1.0], [7.2, -2.2, 1.0], [-10.1, 1.2, 0.92], [10.1, 1.2, 0.92],
		[-12.2, -3.2, 0.85], [12.2, -3.2, 0.85],
	]
	var window_instances: Array = []
	for li in placements.size():
		var placement: Array = placements[li]
		var x: float = placement[0]
		var z: float = placement[1]
		var s: float = placement[2]
		var xf := U.xf(Vector3(x, 0.0, z), Vector3.ZERO, Vector3.ONE * s)
		var parts: Array = []
		# Dark base + shaft + cap ring + roof cone.
		parts.append(_part(U.cylinder(0.42, 0.5, 0.28, 8), lantern_mat, xf * U.xf(Vector3(0.0, 0.14, 0.0)), dark))
		parts.append(_part(U.cylinder(0.22, 0.28, 1.45, 8), lantern_mat, xf * U.xf(Vector3(0.0, 1.0, 0.0)), stone))
		parts.append(_part(U.torus(0.3, 0.055, 10), lantern_mat, xf * U.xf(Vector3(0.0, 1.72, 0.0)), dark))
		parts.append(_part(U.box(Vector3(0.8, 0.62, 0.8)), lantern_mat, xf * U.xf(Vector3(0.0, 2.0, 0.0)), stone))
		parts.append(_part(U.cone(0.72, 0.42, 4), lantern_mat, xf * U.xf(
			Vector3(0.0, 2.5, 0.0), Vector3(0.0, PI / 4.0, 0.0), Vector3(1.0, 1.0, 0.85)), dark))
		parts.append(_part(U.sphere(0.09, 8, 6), lantern_mat, xf * U.xf(Vector3(0.0, 2.77, 0.0)), gold))
		var body := U.merge_multi_surface(parts, bool(_q["shadows"]))
		body.name = "StoneLantern%d" % (li + 1)
		scenery.add_child(body)

		# Window quads: 4 per lantern, batched across all lanterns (1 draw call).
		for side in 4:
			var local := Vector3.ZERO
			var rot := Vector3.ZERO
			match side:
				0:
					local = Vector3(0.0, 2.01, 0.403)
				1:
					local = Vector3(0.0, 2.01, -0.403)
					rot = Vector3(0.0, PI, 0.0)
				2:
					local = Vector3(-0.403, 2.01, 0.0)
					rot = Vector3(0.0, -PI / 2.0, 0.0)
				3:
					local = Vector3(0.403, 2.01, 0.0)
					rot = Vector3(0.0, PI / 2.0, 0.0)
			window_instances.append(xf * U.xf(local, rot))

		breakables.append({
			"index": li,
			"x": x,
			"z": z,
			"radius": 0.95,
			"height": 2.85,
			"scale": s,
			"broken": false,
			"node": body,
		})
		lantern_transforms.append(xf)

	# Window MultiMesh (4 per lantern).
	var window_quad := U.quad(0.34, 0.36)
	var windows := U.make_multimesh(window_quad, window_mat, window_instances.size())
	scenery.add_child(windows)
	_window_mm = windows.multimesh
	for i in window_instances.size():
		_window_mm.set_instance_transform(i, window_instances[i])
	for li in breakables.size():
		var list: Array = []
		for w in 4:
			list.append(li * 4 + w)
		_lantern_window_instances.append(list)

	# Glow MultiMesh (1 per lantern), positioned just in front of each window.
	var glow_quad := U.quad(1.0, 1.0)
	var glows := U.make_multimesh(glow_quad, glow_mat, breakables.size(), true)
	scenery.add_child(glows)
	_glow_mm = glows.multimesh
	for li in breakables.size():
		var lantern: Dictionary = breakables[li]
		var xf: Transform3D = lantern_transforms[li]
		_glow_mm.set_instance_transform(li, xf * U.xf(Vector3(0.0, 2.02, 0.43)))
		_glow_mm.set_instance_color(li, Color(1.0, 1.0, 1.0, 0.4))


func _build_banners() -> void:
	var dark := U.shaded("#2c2839", 0.92)
	var entries: Array = [
		{"x": -11.6, "z": -4.4, "side": "sun"},
		{"x": 11.6, "z": -4.2, "side": "void"},
	]
	for entry: Dictionary in entries:
		var x: float = entry["x"]
		var z: float = entry["z"]
		var pole_xf := U.xf(Vector3(x, 0.0, z))
		var parts: Array = [
			_part(U.cylinder(0.07, 0.09, 6.4, 8), dark, pole_xf * U.xf(Vector3(0.0, 3.2, 0.0))),
			_part(U.box(Vector3(1.6, 0.08, 0.08)), dark, pole_xf * U.xf(Vector3(0.75, 6.2, 0.0))),
		]
		_add_merged(scenery, parts, false)
		var cloth_mat := U.textured("#ffffff", U.banner_texture(entry["side"]), true)
		var cloth := MeshInstance3D.new()
		cloth.name = "BannerCloth"
		cloth.mesh = U.quad(1.35, 4.0)
		cloth.material_override = cloth_mat
		cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cloth.position = pole_xf * Vector3(0.42, 4.05, 0.025)
		cloth.rotation = Vector3(0.0, 0.0, 0.02)
		scenery.add_child(cloth)
		_banner_cloths.append({"cloth": cloth, "base_rotation": 0.02, "phase": _rng.range(0.0, TAU)})


func _build_floating_rocks() -> void:
	var stone := U.textured("#b4a8b0", _stone_tex, false, 0.94)
	var moss := U.shaded("#577052", 0.95)
	var parts: Array = []
	for i in 6:
		var angle := (float(i) / 6.0) * TAU + _rng.range(-0.3, 0.3)
		var radius := _rng.range(17.0, 29.0)
		var rock_xf := U.xf(
			Vector3(cos(angle) * radius, _rng.range(-14.0, -5.0), sin(angle) * radius * 0.75),
			Vector3(_rng.range(0.0, PI), _rng.range(0.0, PI), _rng.range(0.0, PI)))
		var mat := moss if i % 3 == 0 else stone
		parts.append(_part(U.rock(_rng.range(1.1, 3.0), 1, 0.24, 0x6000 + i), mat, rock_xf))
		parts.append(_part(U.cone(0.12, 0.52, 3), moss, rock_xf * U.xf(Vector3(0.0, 0.15, 0.0))))
	_add_merged(scenery, parts, bool(_q["shadows"]))

	# Distant birds: one merged bird mesh, instanced 7 times.
	var bird_mat := U.unshaded("#1b1730", 1.0, null, true)
	var bird_parts: Array = []
	for sx: float in [-1.0, 1.0]:
		bird_parts.append(_part(U.quad(0.8, 0.09), bird_mat, U.xf(
			Vector3(sx * 0.38, 0.0, 0.0), Vector3(0.0, 0.0, sx * 0.24))))
	var merged := U.merge_multi_surface(bird_parts, false)
	var bird_mm_node := U.make_multimesh(merged.mesh, bird_mat, 7)
	fx.add_child(bird_mm_node)
	_bird_mm = bird_mm_node.multimesh
	for i in 7:
		_bird_data.append({
			"phase": _rng.range(0.0, TAU),
			"speed": _rng.range(0.15, 0.35),
			"radius": _rng.range(20.0, 36.0),
			"y": _rng.range(12.0, 21.0),
			"scale": _rng.range(0.7, 1.3),
		})
		_bird_mm.set_instance_transform(i, Transform3D(Basis(), Vector3(0.0, 15.0, -22.0)))


func _build_bell() -> void:
	_bell = Node3D.new()
	_bell.name = "BellGroup"
	_bell.position = Vector3(0.0, 4.0, -9.3)
	scenery.add_child(_bell)
	var gold := U.shaded("#d5a44a", 0.42, 0.55)
	var dark := U.shaded("#2c2839", 0.92)
	var profile: Array = []
	for i in 11:
		var t := float(i) / 10.0
		profile.append(Vector2(0.28 + t * 0.55 - pow(t, 3.0) * 0.2, -t * 1.25))
	var parts: Array = [
		_part(U.lathe(profile, 20), gold, Transform3D()),
		_part(U.torus(0.66, 0.05, 20), gold, U.xf(Vector3(0.0, -1.24, 0.0))),
		_part(U.cylinder(0.025, 0.025, 1.8, 4), dark, U.xf(Vector3(0.0, 1.1, 0.0))),
		_part(U.sphere(0.12, 8, 6), dark, U.xf(Vector3(0.0, -1.3, 0.0))),
	]
	var bell_mesh := U.merge_multi_surface(parts, bool(_q["shadows"]))
	_bell.add_child(bell_mesh)


func _build_particles() -> void:
	# Petals.
	var petal_count := int(round(160.0 * float(_q["terrain_detail"]) * (0.7 + particle_budget * 0.3)))
	var petal_mat := U.unshaded("#ffffff", 1.0, U.petal_texture(), true)
	petal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var petals := U.make_multimesh(U.quad(0.13, 0.055), petal_mat, petal_count)
	fx.add_child(petals)
	_petal_mm = petals.multimesh
	for i in petal_count:
		_petal_data.append({
			"base_x": _rng.range(-18.0, 18.0),
			"base_y": _rng.range(1.0, 13.0),
			"base_z": _rng.range(-10.0, 8.0),
			"speed": _rng.range(0.12, 0.42),
			"swing": _rng.range(0.3, 1.4),
			"phase": _rng.range(0.0, TAU),
			"size": _rng.range(0.65, 1.35),
		})
		_petal_mm.set_instance_transform(i, Transform3D())

	# Drifting embers near the shrine (glow quads, per-instance alpha pulse).
	var ember_count := int(round(24.0 * float(_q["terrain_detail"])))
	var ember_mat := U.additive("#ffbf74", 0.5, U.glow_texture(U.rgb("#ffd29a")))
	ember_mat.vertex_color_use_as_albedo = true
	var embers := U.make_multimesh(U.quad(0.2, 0.2), ember_mat, maxfi(ember_count, 1), true)
	fx.add_child(embers)
	_ember_mm = embers.multimesh
	for i in maxfi(ember_count, 1):
		_ember_data.append({
			"x": _rng.range(-13.0, 13.0),
			"base_y": _rng.range(0.2, 6.5),
			"z": _rng.range(-8.0, 2.0),
			"phase": _rng.range(0.0, TAU),
			"speed": _rng.range(0.15, 0.5),
			"scale": _rng.range(0.3, 1.0),
		})
		_ember_mm.set_instance_transform(i, Transform3D())
		_ember_mm.set_instance_color(i, Color(1.0, 1.0, 1.0, 0.4))

	# Broad dust washes above the floor.
	var dust_mat := U.additive("#ffe0b6", 0.18, U.glow_texture(U.rgb("#ffe0b6")))
	dust_mat.vertex_color_use_as_albedo = true
	var dust := U.make_multimesh(U.quad(1.0, 1.0), dust_mat, 4, true)
	fx.add_child(dust)
	_dust_mm = dust.multimesh
	for i in 4:
		_dust_data.append({
			"x": _rng.range(-6.0, 6.0),
			"y": _rng.range(0.4, 2.4),
			"z": _rng.range(-6.0, 0.0),
			"phase": _rng.range(0.0, TAU),
			"scale": _rng.range(2.0, 4.6),
		})
		_dust_mm.set_instance_transform(i, Transform3D())
		_dust_mm.set_instance_color(i, Color(1.0, 1.0, 1.0, 0.18))

	# Cloud sea: two large planes with the shader-ready cloud material. The
	# uv1 offset is scrolled in update(); W8 can swap the material wholesale.
	_cloud_material = U.textured("#ffffff", U.cloud_texture(), false, 1.0)
	_cloud_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cloud_material.set_flag(BaseMaterial3D.FLAG_DISABLE_FOG, true)
	_cloud_material.uv1_scale = Vector3(6.0, 6.0, 1.0)
	var sea_mesh := PlaneMesh.new()
	sea_mesh.size = Vector2(520, 520)
	_cloud_sea = MeshInstance3D.new()
	_cloud_sea.name = "CloudSea"
	_cloud_sea.mesh = sea_mesh
	_cloud_sea.material_override = _cloud_material
	_cloud_sea.position = Vector3(0.0, -19.0, 0.0)
	_cloud_sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cloud_sea)
	var second_mesh := PlaneMesh.new()
	second_mesh.size = Vector2(420, 420)
	_second_cloud = MeshInstance3D.new()
	_second_cloud.name = "CloudSea2"
	_second_cloud.mesh = second_mesh
	_second_cloud.material_override = _cloud_material
	_second_cloud.position = Vector3(0.0, -14.0, 0.0)
	_second_cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_second_cloud)


# ---------------------------------------------------------------- internals

func _part(mesh: Mesh, material: Material, transform: Transform3D, color: Color = Color.WHITE, has_color := false) -> Dictionary:
	var part := {"mesh": mesh, "material": material, "transform": transform}
	if has_color:
		part["color"] = color
	return part


func _add_merged(parent: Node3D, parts: Array, cast_shadow := false) -> void:
	for mi: MeshInstance3D in U.merge_by_material(parts, cast_shadow):
		parent.add_child(mi)


func _events() -> EventBus:
	# SvcEvents autoload resolved by node path: the global identifier is not
	# registered in headless `-s` script mode, but the node always exists.
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("SvcEvents") as EventBus
	return null


static func maxfi(a: int, b: int) -> int:
	return a if a > b else b
