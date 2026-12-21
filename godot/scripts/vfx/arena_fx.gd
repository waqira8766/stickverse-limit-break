class_name ArenaFx
extends RefCounted
## Arena atmosphere factory — presentation-only port of the TS theme layer
## dressing (src/arenas/themes/builders/*) for the Godot rebuild.
##
## Node/material contract for W13 (CelestialArena):
## - Construct with ArenaFx.new(); the object tracks every ShaderMaterial it
##   hands out. Keep one per arena instance and call
##   `arena_fx.update(delta, elapsed)` ONCE PER RENDERED FRAME with the
##   presentation clock (elapsed seconds). Never feed it sim ticks: atmosphere
##   deliberately drifts while hitstop pauses combat.
## - Every build_* returns a fresh MeshInstance3D that is NOT in the tree.
##   W13 owns add_child(), position/rotation and removal. Node names are
##   stable: "sky_dome", "theme_fog", "water_sheet", "spark_field",
##   "halftone_panel_%d".
## - Materials are unique per node (no sharing); W13 may retint via
##   material.set_shader_parameter(...) using the tables in
##   godot/docs/ARENA_SHADERS.md. Do NOT set "time" manually — update() owns it.
## - All returned nodes have cast_shadow OFF already.
## - Call dispose() on arena teardown so tracked materials/nodes can be freed.
## - No randomness except the Rng explicitly passed in (panel placement);
##   builds are otherwise pure functions of (sky_type/palette, count).

const SkyShader := preload("res://shaders/arena/sky_cloudsea.gdshader")
const FogShader := preload("res://shaders/arena/theme_fog_volume.gdshader")
const WaterShader := preload("res://shaders/arena/water_sheet.gdshader")
const SparkShader := preload("res://shaders/arena/energy_spark_field.gdshader")
const HalftoneShader := preload("res://shaders/arena/halftone_panel.gdshader")

# TS reference values: src/arenas/themes/types.ts THEME_ATMOSPHERES.
const DEFAULT_SKY := {
	"top": Color("#1a1938"),
	"mid": Color("#5a466f"),
	"horizon": Color("#f3a466"),
	"sun": Color("#ffe6b0"),
	"sun_dir": Vector3(-0.12, 0.12, -1.0),
}
const DEFAULT_PANEL_SIZE := Vector2(2.7, 3.4)
const DEFAULT_PANEL_TINTS: Array[Color] = [
	Color("#fff1dc"), Color("#ffd9e8"), Color("#e9ddff"), Color("#ffe9c9"),
]

# Per-theme sky tuning (cloud cover / stars). Unknown ids get "default".
const SKY_PRESETS := {
	"dragonball": {"cloud_density": 0.55, "cloud_scale": 1.0, "cloud_contrast": 0.55, "cloud_speed": 0.012, "star_amount": 0.35},
	"onepiece": {"cloud_density": 0.80, "cloud_scale": 0.9, "cloud_contrast": 0.40, "cloud_speed": 0.020, "star_amount": 0.0},
	"naruto": {"cloud_density": 0.65, "cloud_scale": 0.75, "cloud_contrast": 0.50, "cloud_speed": 0.008, "star_amount": 0.0},
	"jojo": {"cloud_density": 0.35, "cloud_scale": 1.2, "cloud_contrast": 0.65, "cloud_speed": 0.006, "star_amount": 0.80},
	"bleach": {"cloud_density": 0.50, "cloud_scale": 1.1, "cloud_contrast": 0.45, "cloud_speed": 0.010, "star_amount": 0.90},
	"default": {"cloud_density": 0.50, "cloud_scale": 1.0, "cloud_contrast": 0.50, "cloud_speed": 0.010, "star_amount": 0.0},
}

var _timed: Array[ShaderMaterial] = []
var _panels: Array[Dictionary] = []


## Sky dome. `sky_type` is the theme id ("dragonball".."bleach", or any
## other string for the neutral preset); `palette` may nest colors under
## "sky" and/or provide them flat. Accepts Color, "#rrggbb" strings, and
## snake_case or camelCase keys.
func build_sky(sky_type: String, palette: Dictionary) -> MeshInstance3D:
	var eff := _merge(palette, "sky")
	var preset: Dictionary = SKY_PRESETS.get(sky_type, SKY_PRESETS["default"])

	var mat := ShaderMaterial.new()
	mat.shader = SkyShader
	mat.set_shader_parameter("top_color", _col_any(eff, ["top", "top_color"], DEFAULT_SKY["top"]))
	mat.set_shader_parameter("mid_color", _col_any(eff, ["mid", "mid_color"], DEFAULT_SKY["mid"]))
	mat.set_shader_parameter("horizon_color", _col_any(eff, ["horizon", "horizon_color"], DEFAULT_SKY["horizon"]))
	mat.set_shader_parameter("sun_color", _col_any(eff, ["sun", "sun_color", "sunColor"], DEFAULT_SKY["sun"]))
	mat.set_shader_parameter("sun_dir", _vec_any(eff, ["sun_dir", "sunDir"], DEFAULT_SKY["sun_dir"]))
	mat.set_shader_parameter("cloud_density", _num_any(eff, ["cloud_density"], preset["cloud_density"]))
	mat.set_shader_parameter("cloud_scale", _num_any(eff, ["cloud_scale"], preset["cloud_scale"]))
	mat.set_shader_parameter("cloud_contrast", _num_any(eff, ["cloud_contrast"], preset["cloud_contrast"]))
	mat.set_shader_parameter("cloud_speed", _num_any(eff, ["cloud_speed"], preset["cloud_speed"]))
	mat.set_shader_parameter("star_amount", _num_any(eff, ["star_amount", "stars"], preset["star_amount"]))
	mat.set_shader_parameter("time", 0.0)

	var dome := SphereMesh.new()
	dome.radius = 220.0
	dome.height = 440.0
	dome.radial_segments = 48
	dome.rings = 32
	dome.material = mat

	var node := MeshInstance3D.new()
	node.name = "sky_dome"
	node.mesh = dome
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_track(mat)
	return node


## Translucent fog volume. Sits in a BoxMesh; depth-write off in-shader.
## Palette keys: "tint"/"color", "max_density", "scale", "band_frequency",
## "drift_speed", "size" (Vector3 or [x,y,z] array).
func build_fog(palette: Dictionary) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	mat.shader = FogShader
	mat.set_shader_parameter("tint", _col_any(palette, ["tint", "color", "fog_color"], Color("#4b2731")))
	mat.set_shader_parameter("max_density", _num_any(palette, ["max_density"], 0.45))
	mat.set_shader_parameter("scale", _num_any(palette, ["scale", "noise_scale"], 0.05))
	mat.set_shader_parameter("band_frequency", _num_any(palette, ["band_frequency"], 0.35))
	mat.set_shader_parameter("drift_speed", _num_any(palette, ["drift_speed"], 0.2))
	mat.set_shader_parameter("time", 0.0)

	var size := _vec_any(palette, ["size", "box_size"], Vector3(84.0, 26.0, 64.0))
	var box := BoxMesh.new()
	box.size = size
	box.material = mat

	var node := MeshInstance3D.new()
	node.name = "theme_fog"
	node.mesh = box
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_track(mat)
	return node


## Water sheet. `palette["kind"]` = "ocean" (default) or "waterfall"; the
## shader is identical, only tuning differs. Palette keys: "kind",
## "water_color"/"water", "deep_color"/"deep", "foam_color", "speed",
## "foam_amount", "wave_scale", "bump_strength", "glitter_power", "sun_dir",
## "size" (Vector2 or [w,h]).
func build_water(palette: Dictionary) -> MeshInstance3D:
	var kind := str(palette.get("kind", "ocean")).to_lower()
	var waterfall := kind == "waterfall"

	var size := _vec2_any(palette, ["size"], Vector2(190.0, 120.0) if not waterfall else Vector2(14.0, 26.0))
	var mat := ShaderMaterial.new()
	mat.shader = WaterShader
	mat.set_shader_parameter("water_color", _col_any(palette, ["water_color", "water"], Color("#2a7f9c")))
	mat.set_shader_parameter("deep_color", _col_any(palette, ["deep_color", "deep"], Color("#0a2a42")))
	mat.set_shader_parameter("foam_color", _col_any(palette, ["foam_color"], Color("#f2f7f4")))
	mat.set_shader_parameter("speed", _num_any(palette, ["speed"], 1.6 if waterfall else 0.6))
	mat.set_shader_parameter("foam_amount", _num_any(palette, ["foam_amount", "foam"], 0.55 if waterfall else 0.35))
	mat.set_shader_parameter("wave_scale", _num_any(palette, ["wave_scale"], 0.18 if waterfall else 0.08))
	mat.set_shader_parameter("bump_strength", _num_any(palette, ["bump_strength"], 0.7))
	mat.set_shader_parameter("glitter_power", _num_any(palette, ["glitter_power"], 120.0))
	mat.set_shader_parameter("sun_dir", _vec_any(palette, ["sun_dir", "sunDir"], Vector3(-0.3, 0.22, -1.0)))
	# uv_scale converts UV (0..1) to metres so wave density is mesh-independent.
	mat.set_shader_parameter("uv_scale", size)
	mat.set_shader_parameter("time", 0.0)

	var mesh: PlaneMesh
	if waterfall:
		# QuadMesh is the vertical variant (faces +Z toward the camera).
		mesh = QuadMesh.new()
	else:
		# PlaneMesh lies in XZ facing +Y.
		mesh = PlaneMesh.new()
	mesh.size = size
	mesh.material = mat

	var node := MeshInstance3D.new()
	node.name = "water_sheet"
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_track(mat)
	return node


## Rising ember/spark field. `count` is the target spark budget (grid is
## cols x rows >= count). Palette keys: "color"/"energy", "rise_speed",
## "ember_size", "field_size" (Vector2 or [x,z]), "rise_height", "sway".
func build_sparks(palette: Dictionary, count: int) -> MeshInstance3D:
	var budget := clampi(count, 4, 1600)
	var cols := maxi(1, int(ceilf(sqrt(float(budget)))))
	var rows := maxi(1, int(ceilf(float(budget) / float(cols))))
	var density := Vector2(float(cols), float(rows))

	var field := _vec2_any(palette, ["field_size", "spread"], Vector2(34.0, 14.0))
	var rise_height := _num_any(palette, ["rise_height"], 7.5)
	var ember := _num_any(palette, ["ember_size"], 0.09)

	var mat := ShaderMaterial.new()
	mat.shader = SparkShader
	mat.set_shader_parameter("color", _col_any(palette, ["color", "energy"], Color("#ffcf5c")))
	mat.set_shader_parameter("rise_speed", _num_any(palette, ["rise_speed"], 0.14))
	mat.set_shader_parameter("density", density)
	mat.set_shader_parameter("ember_size", ember)
	mat.set_shader_parameter("field_size", field)
	mat.set_shader_parameter("rise_height", rise_height)
	mat.set_shader_parameter("sway", _num_any(palette, ["sway"], 0.22))
	mat.set_shader_parameter("time", 0.0)

	var node := MeshInstance3D.new()
	node.name = "spark_field"
	node.mesh = _build_spark_mesh(cols, rows, ember, field, rise_height)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_track(mat)
	return node


## Floating halftone manga panels (jojo). Returns an Array of MeshInstance3D.
## All placement randomness comes from the passed deterministic Rng stream
## (derive one from the match seed in W13). Palette keys: "panel_tints"
## (Array of Color/"#rrggbb"), "ink_shadow", "ink_highlight", "paper_color",
## "panel_size", "poster_levels", "frame_width", "panel_bounds"
## ({"x": [lo,hi], "y": [lo,hi], "z": [lo,hi]}).
func build_panels(palette: Dictionary, count: int, rng: Rng) -> Array:
	var panels: Array = []
	if count <= 0 or rng == null:
		return panels

	var tints: Array = palette.get("panel_tints", DEFAULT_PANEL_TINTS)
	var panel_size := _vec2_any(palette, ["panel_size"], DEFAULT_PANEL_SIZE)
	var bounds: Dictionary = palette.get("panel_bounds", {})
	var x_span := _span(bounds, "x", -14.0, 14.0)
	var y_span := _span(bounds, "y", 2.0, 6.5)
	var z_span := _span(bounds, "z", -18.0, -8.0)

	for i in count:
		var mat := ShaderMaterial.new()
		mat.shader = HalftoneShader
		var tint := _pick_color(rng, tints, Color("#fff1dc"))
		mat.set_shader_parameter("tint", tint)
		mat.set_shader_parameter("ink_shadow", _col_any(palette, ["ink_shadow", "ink_dark"], Color("#2b0f3a")))
		mat.set_shader_parameter("ink_highlight", _col_any(palette, ["ink_highlight", "ink_light"], Color("#d95c9a")))
		mat.set_shader_parameter("paper_color", _col_any(palette, ["paper_color", "paper"], Color("#faf5e6")))
		mat.set_shader_parameter("panel_size", panel_size)
		# Palette values win; otherwise randomize per panel from the seeded Rng.
		var dot_size := _num_any(palette, ["dot_size"], 0.0)
		if dot_size <= 0.0:
			dot_size = rng.range(0.07, 0.13)
		mat.set_shader_parameter("dot_size", dot_size)
		var dot_angle := _num_any(palette, ["dot_angle"], 999.0)
		if absf(dot_angle) > 90.0:
			dot_angle = rng.range(-30.0, 30.0)
		mat.set_shader_parameter("dot_angle", dot_angle)
		mat.set_shader_parameter("poster_levels", int(_num_any(palette, ["poster_levels"], 3.0)))
		mat.set_shader_parameter("frame_width", _num_any(palette, ["frame_width"], 0.06))

		var quad := QuadMesh.new()
		quad.size = panel_size
		quad.material = mat

		var node := MeshInstance3D.new()
		node.name = "halftone_panel_%d" % i
		node.mesh = quad
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var base_y := rng.range(y_span.x, y_span.y)
		node.position = Vector3(rng.range(x_span.x, x_span.y), base_y, rng.range(z_span.x, z_span.y))
		# Face roughly toward the camera with hand-placed jitter, like the TS
		# panel clusters (no full billboarding — they read as manga props).
		node.rotation = Vector3(0.0, rng.range(-0.35, 0.35), rng.range(-0.12, 0.12))
		panels.append(node)

		# Gentle bob handled in update() from the presentation clock.
		_panels.append({
			"node": node,
			"base_y": base_y,
			"phase": rng.next() * TAU,
			"speed": rng.range(0.4, 0.9),
			"amp": rng.range(0.08, 0.22),
		})
	return panels


## --- one-call stage composition (W27 wiring API) --------------------------
##
## Builds the full atmosphere for a stage universe and returns it packed in a
## Node3D root the caller can add_child() directly. Composition per theme:
##   dragonball -> sparks + crater-warm fog;  onepiece -> water + glitter fog
##   naruto     -> water sheet + storm fog;  jojo      -> halftone panels + stars
##   bleach     -> stars sky + reishi motes; celestial -> cloudsea + calm fog
## Call update(dt, elapsed) once per rendered frame on the same instance;
## call dispose() (and queue_free() the returned root) on arena teardown.
func build_for_stage(stage_id: String, palette: Dictionary, quality: int = 2) -> Node3D:
	var root := Node3D.new()
	root.name = "ArenaFx_%s" % stage_id
	var sky_type := stage_id if SKY_PRESETS.has(stage_id) else "default"
	var budget: int = [40, 120, 320][clampi(quality, 0, 2)]

	root.add_child(build_sky(sky_type, palette))
	var fog_pal: Dictionary = palette.get("fog", palette)
	root.add_child(build_fog(fog_pal))

	match sky_type:
		"dragonball":
			root.add_child(build_sparks(_sub(palette, "energy", "spark"), budget))
		"onepiece":
			root.add_child(build_water(palette))
		"naruto":
			var water := build_water(palette)
			water.position.y = 0.02
			root.add_child(water)
		"jojo":
			var panels := build_panels(palette, clampi(quality + 1, 1, 3), Rng.new(stage_id.hash()))
			for p in panels:
				root.add_child(p)
		"bleach":
			root.add_child(build_sparks(_sub(palette, "energy", "mote"), budget / 2))
	return root


func _sub(palette: Dictionary, primary: String, fallback_key: String) -> Dictionary:
	if palette.has(primary):
		var v: Variant = palette[primary]
		if v is Color or v is String:
			return {fallback_key: v, "color": v}
	return {fallback_key: palette.get(fallback_key, palette.get("color", Color("#ffcf5c")))}


## Push the presentation clock into every time-animated material and bob
## the panels. Call once per rendered frame; `elapsed` is seconds since the
## arena loaded. `delta` is accepted for interface symmetry and unused.
func update(_delta: float, elapsed: float) -> void:
	for mat in _timed:
		mat.set_shader_parameter("time", elapsed)
	for entry in _panels:
		var node: MeshInstance3D = entry["node"]
		var base_y: float = entry["base_y"]
		var speed: float = entry["speed"]
		var phase: float = entry["phase"]
		var amp: float = entry["amp"]
		node.position.y = base_y + sin(elapsed * speed + phase) * amp


## Drop all tracked references so the arena can free its nodes cleanly.
func dispose() -> void:
	_timed.clear()
	_panels.clear()


# --- internals -------------------------------------------------------------

func _track(mat: ShaderMaterial) -> void:
	_timed.append(mat)


## Quad grid with 4 unique vertices per quad and continuous UV — the mesh
## format the spark shader's cell math requires (see shader header).
func _build_spark_mesh(cols: int, rows: int, ember: float, field: Vector2, rise_height: float) -> ArrayMesh:
	var positions := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var half := ember * 0.5
	var y_mid := rise_height * 0.5

	for r in rows:
		for c in cols:
			var base := positions.size()
			var cx := ((float(c) + 0.5) / float(cols) - 0.5) * field.x
			var cz := ((float(r) + 0.5) / float(rows) - 0.5) * field.y
			# Corners sit a hair inside the cell border: the shader computes
			# floor(UV * density) and float (c+1)/cols * cols is not exactly
			# c+1, so a shared edge could round into the neighbouring cell
			# and stretch a spark across two cells. The inset kills that.
			const CELL_INSET := 0.00025
			for corner in 4:
				var lx := 0.0 if corner == 0 or corner == 2 else 1.0
				var ly := 0.0 if corner < 2 else 1.0
				positions.append(Vector3(cx + (lx * 2.0 - 1.0) * half, y_mid + (ly * 2.0 - 1.0) * half, cz))
				uvs.append(Vector2(
					(float(c) + CELL_INSET + lx * (1.0 - 2.0 * CELL_INSET)) / float(cols),
					(float(r) + CELL_INSET + ly * (1.0 - 2.0 * CELL_INSET)) / float(rows)
				))
				normals.append(Vector3(0.0, 0.0, 1.0))
			indices.append_array(PackedInt32Array([base, base + 1, base + 2, base + 2, base + 1, base + 3]))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# The vertex shader displaces well beyond the baked positions, so cull
	# with the full field envelope instead of the vertex AABB.
	mesh.custom_aabb = AABB(
		Vector3(-field.x * 0.5 - 1.0, -1.0, -field.y * 0.5 - 1.0),
		Vector3(field.x + 2.0, rise_height + 2.0, field.y + 2.0)
	)
	return mesh


## Shallow merge of an optional nested sub-dictionary (e.g. palette["sky"])
## over the flat palette so lookups stay one-level.
func _merge(palette: Dictionary, sub_key: String) -> Dictionary:
	var eff := palette.duplicate()
	var sub: Variant = palette.get(sub_key, null)
	if sub is Dictionary:
		for key in (sub as Dictionary).keys():
			eff[key] = (sub as Dictionary)[key]
	return eff


func _col_any(dict: Dictionary, keys: Array, fallback: Color) -> Color:
	for key in keys:
		if dict.has(key):
			return _as_color(dict[key], fallback)
	return fallback


func _num_any(dict: Dictionary, keys: Array, fallback: float) -> float:
	for key in keys:
		if dict.has(key):
			var v: Variant = dict[key]
			if v is float or v is int:
				return float(v)
	return fallback


func _vec_any(dict: Dictionary, keys: Array, fallback: Vector3) -> Vector3:
	for key in keys:
		if dict.has(key):
			var v: Variant = dict[key]
			if v is Vector3:
				return v
			if v is Array and (v as Array).size() >= 3:
				return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return fallback


func _vec2_any(dict: Dictionary, keys: Array, fallback: Vector2) -> Vector2:
	for key in keys:
		if dict.has(key):
			var v: Variant = dict[key]
			if v is Vector2:
				return v
			if v is Vector3:
				return Vector2(v.x, v.y)
			if v is Array and (v as Array).size() >= 2:
				return Vector2(float(v[0]), float(v[1]))
	return fallback


## Range helper for panel bounds: {"x": [lo, hi]} or {"x_min": .., "x_max": ..}.
func _span(dict: Dictionary, key: String, fallback_lo: float, fallback_hi: float) -> Vector2:
	if dict.has(key):
		var v: Variant = dict[key]
		if v is Array and (v as Array).size() >= 2:
			return Vector2(float(v[0]), float(v[1]))
	var lo := _num_any(dict, [key + "_min", key + "Min"], fallback_lo)
	var hi := _num_any(dict, [key + "_max", key + "Max"], fallback_hi)
	return Vector2(lo, hi)


func _as_color(v: Variant, fallback: Color) -> Color:
	if v is Color:
		return v
	if v is String:
		return Color.from_string(v, fallback)
	if v is float or v is int:
		return Color(float(v), float(v), float(v))
	return fallback


func _pick_color(rng: Rng, items: Array, fallback: Color) -> Color:
	if items.is_empty():
		return fallback
	var picked: Variant = rng.pick(items)
	return _as_color(picked, fallback)
