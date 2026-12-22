class_name StageManager
extends Node3D
## Uniform facade over the fight stages — port of src/arenas/StageManager.ts.
##
## - "celestial-torii" wraps a bare CelestialArena platform.
## - The five universe stages reuse the SAME platform (built once, kept
##   across switches) plus one ArenaThemes dressing layer at a time.
##   set_stage() frees the previous layer and its lights before building
##   the next, so nothing stacks across switches.
## - Atmosphere (sky retint + fog + theme lights) is captured from the
##   platform baseline and restored when the theme goes away.
## - PRESENTATION ONLY: update(dt, elapsed) runs on the render clock and
##   never reads OS time or writes combat state.
##
## Spawn contract (fight_scene.gd): instantiate with NO arguments (ClassDB
## or `load("res://scripts/arenas/stage_manager.gd").new()`); the platform
## and theme build in _ready() using the default quality/stage. `create()`
## is the explicit factory used by tooling and tests.

const CORE_STAGE_ID := "celestial-torii"
const STAGE_IDS: Array[String] = [
	"celestial-torii", "dragonball", "onepiece", "naruto", "jojo", "bleach",
]
## Project-relative stages catalog path.
const STAGES_JSON_PATHS: Array[String] = ["res://data/stages.json"]

const ArenaScript := preload("res://scripts/arenas/celestial_arena.gd")
const Themes := preload("res://scripts/arenas/arena_themes.gd")
const U := preload("res://scripts/arenas/arena_mesh_util.gd")

## Offline catalogue used only if stages.json is missing on disk.
const FALLBACK_STAGES := [
	{
		"id": "celestial-torii", "name": "Celestial Torii", "universe": "celestial",
		"description": "Floating shrine island above a sea of sunset clouds.",
		"music": "battle", "theme_card_color": "#f2b134",
		"palette": {"sky_top": "#2b1a5e", "sky_bottom": "#ff9e5e", "fog": "#e8a06a", "key": "#fff4d6", "fill": "#7a5ac2", "rim": "#ffd27a", "accent": "#e0455e"},
	},
	{
		"id": "dragonball", "name": "Broken Planet", "universe": "dragonball",
		"description": "Cratered wasteland ringed by molten energy and floating rubble.",
		"music": "battle", "theme_card_color": "#ff8c42",
		"palette": {"sky_top": "#3a2c8f", "sky_bottom": "#f5a623", "fog": "#c2703d", "key": "#fff0c2", "fill": "#8a5a2b", "rim": "#ffb347", "accent": "#ff5733"},
	},
	{
		"id": "onepiece", "name": "Grand Line Harbor", "universe": "onepiece",
		"description": "Sunlit sea horizon with ship silhouettes and festival pennants.",
		"music": "battle", "theme_card_color": "#2ec4b6",
		"palette": {"sky_top": "#1fb5c9", "sky_bottom": "#ffe08a", "fog": "#9fe8dd", "key": "#fffbe6", "fill": "#2a9d8f", "rim": "#ffd700", "accent": "#e63946"},
	},
	{
		"id": "naruto", "name": "Valley of Guardians", "universe": "naruto",
		"description": "Twin colossal statues behind a storm-fed waterfall.",
		"music": "battle", "theme_card_color": "#4aa3df",
		"palette": {"sky_top": "#2596be", "sky_bottom": "#ffd1a1", "fog": "#7a8b99", "key": "#eef7ff", "fill": "#4a7a5e", "rim": "#7fd4e8", "accent": "#e07b39"},
	},
	{
		"id": "jojo", "name": "Morioh Night Carnival", "universe": "jojo",
		"description": "Ferris wheel silhouette, string lights and floating manga panels.",
		"music": "cinematic", "theme_card_color": "#a24bd6",
		"palette": {"sky_top": "#4b1f7a", "sky_bottom": "#ff77c8", "fog": "#b04ad6", "key": "#fff0f8", "fill": "#7a3fa8", "rim": "#ff9ede", "accent": "#ffd23f"},
	},
	{
		"id": "bleach", "name": "Soul Society Rooftops", "universe": "bleach",
		"description": "White plaster rooftops and towers under a cold moon.",
		"music": "cinematic", "theme_card_color": "#3d5a9e",
		"palette": {"sky_top": "#1a2a52", "sky_bottom": "#bcd7f5", "fog": "#8fa8cc", "key": "#f4faff", "fill": "#31456e", "rim": "#9fc2ff", "accent": "#4a7fd4"},
	},
]

## Presentation tier 0=low..3=ultra (arena budgets only; never sim state).
var quality: int = 2
## Active stage id. Read freely; switch via set_stage().
var stage_id: String = CORE_STAGE_ID
## The shared CelestialArena platform, present on every stage while live.
var arena: ArenaScript = null
## Active theme dressing node (ArenaThemes ThemeLayer), null on the core stage.
var theme_layer: Node3D = null

var _built := false
var _pending_stage_id := ""
var _descriptors := {}
var _sky_baseline := {}
var _fog_baseline := {}
var _theme_lights: Array = []
var _theme_id := ""


func _init(p_quality := 2, p_stage_id := CORE_STAGE_ID) -> void:
	quality = clampi(p_quality, 0, 3)
	stage_id = p_stage_id if STAGE_IDS.has(p_stage_id) else CORE_STAGE_ID
	name = "StageManager"


## Factory matching the TS StageManager.create(scene, quality, stageId):
## builds the manager under `parent` (add_child fires _ready → full build).
## `parent` may be null; the caller then owns add_child().
static func create(parent: Node3D, p_quality := 2, p_stage_id := CORE_STAGE_ID) -> Node3D:
	var script: GDScript = load("res://scripts/arenas/stage_manager.gd")
	var manager: Node3D = script.new(p_quality, p_stage_id)
	if parent != null:
		parent.add_child(manager)
	return manager


func _ready() -> void:
	if _built:
		return
	_built = true
	_load_descriptors()
	if _pending_stage_id != "":
		if STAGE_IDS.has(_pending_stage_id):
			stage_id = _pending_stage_id
		_pending_stage_id = ""
	# One platform for every stage (TS parity): rebuilding it would double
	# the painted-texture cost for zero visual gain. add_child() here means
	# the arena's _ready build has run before the theme captures the
	# sky/fog baseline.
	arena = ArenaScript.new()
	arena.quality = quality
	add_child(arena)
	if stage_id != CORE_STAGE_ID:
		_activate_theme(stage_id)


# ----------------------------------------------------------------- public API

## Descriptor for the active stage: the stages.json entry plus the TS
## StageDescriptor fields ("label", "is_core"). Never empty.
func stage_descriptor() -> Dictionary:
	return _descriptor_for(stage_id)


## Switch stages. Unknown ids are ignored; same-id calls are no-ops. The
## shared platform is kept — only the dressing layer + lights are swapped.
func set_stage(id: String) -> void:
	if not _built:
		_pending_stage_id = id
		return
	if id == stage_id or not STAGE_IDS.has(id):
		return
	_deactivate_theme()
	stage_id = id
	if stage_id != CORE_STAGE_ID:
		_activate_theme(stage_id)


## Render-frame presentation update (presentation clock, never sim ticks).
func update(dt: float, elapsed: float) -> void:
	if arena != null:
		arena.update(dt, elapsed)
	if theme_layer != null and theme_layer.has_method("update"):
		theme_layer.call("update", dt, elapsed)


## Active theme id, or "" on the core stage.
func theme() -> String:
	return _theme_id


## Change the presentation tier. Affects builds made after the call; the
## live platform is not rebuilt (quality never branches simulation).
func set_quality(p_quality: int) -> void:
	quality = clampi(p_quality, 0, 3)
	if arena != null:
		arena.quality = quality


## Teardown: frees the dressing layer, theme lights and the platform, and
## restores the captured sky/fog baseline. Safe to call twice; later calls
## are no-ops. The manager node itself stays (empty) for its owner to free.
func dispose() -> void:
	_deactivate_theme()
	if arena != null and is_instance_valid(arena):
		arena.dispose()
	arena = null
	_built = false
	stage_id = CORE_STAGE_ID


# ---- destructible/bell hooks (TS parity; safe no-ops with no platform) ----

## Number of breakable stone lanterns on the shared platform.
func lantern_count() -> int:
	return arena.lantern_count() if arena != null else 0


## Index of the closest unbroken lantern within `radius`, or -1.
func nearest_breakable(x: float, z: float, radius := 2.4) -> int:
	return arena.nearest_breakable(x, z, radius) if arena != null else -1


## Break a lantern: hides the prop and returns its record ({x, height, z,
## radius, scale, palette, ...}), or {} for unknown/already-broken indices.
func break_lantern(index: int) -> Dictionary:
	return arena.break_lantern(index) if arena != null else {}


## Breakable lantern records ({index, x, z, radius, height, scale, broken,
## node}).
func breakables() -> Array:
	return arena.breakables if arena != null else []


## Nudge the shrine bell (KO / ultimate beats).
func ring_bell(strength := 1.0) -> void:
	if arena != null:
		arena.ring_bell(strength)


## Stage collision floor (30 x 0.4 x 12 slab, top face at y = 0), or null.
func floor_collider() -> StaticBody3D:
	return arena.floor_collider() if arena != null else null


## TS followCamera parity — the procedural sky is infinite, so this is a
## stable no-op the camera can keep calling.
func follow_camera(camera_position: Vector3) -> void:
	if arena != null:
		arena.follow_camera(camera_position)


# ------------------------------------------------------------------ internals

func _descriptor_for(id: String) -> Dictionary:
	var entry: Dictionary = _descriptors.get(id, {})
	if entry.is_empty():
		for fallback: Dictionary in FALLBACK_STAGES:
			if String(fallback["id"]) == id:
				entry = fallback
				break
	var out: Dictionary = entry.duplicate(true)
	out["id"] = id
	out["label"] = String(out.get("name", id))
	out["is_core"] = id == CORE_STAGE_ID
	return out


func _load_descriptors() -> void:
	if not _descriptors.is_empty():
		return
	var text := ""
	for path: String in STAGES_JSON_PATHS:
		if FileAccess.file_exists(path):
			text = FileAccess.get_file_as_string(path)
			if not text.is_empty():
				break
	if text.is_empty():
		return
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		for entry: Variant in parsed:
			if entry is Dictionary and String((entry as Dictionary).get("id", "")) != "":
				_descriptors[String((entry as Dictionary)["id"])] = entry


func _activate_theme(id: String) -> void:
	_capture_baseline()
	_theme_id = id
	var rng := Rng.new(Rng.hash_text("arena-theme:" + id))
	theme_layer = Themes.build_theme(self, id, rng, quality)
	if theme_layer.get_parent() == null:
		add_child(theme_layer)
	_apply_atmosphere(Themes.atmosphere(id))


func _deactivate_theme() -> void:
	if theme_layer != null:
		var layer := theme_layer
		theme_layer = null
		layer.free()
	_theme_id = ""
	for light in _theme_lights:
		if is_instance_valid(light):
			(light as Node).free()
	_theme_lights.clear()
	_restore_baseline()


## Remember the platform's own sky/fog once, before the first retint.
func _capture_baseline() -> void:
	if arena == null or not _sky_baseline.is_empty():
		return
	_sky_baseline = {
		"sky_top": arena.sky_material.sky_top_color,
		"sky_horizon": arena.sky_material.sky_horizon_color,
		"ground_bottom": arena.sky_material.ground_bottom_color,
		"ground_horizon": arena.sky_material.ground_horizon_color,
	}
	_fog_baseline = {
		"color": arena.environment.fog_light_color,
		"begin": arena.environment.fog_depth_begin,
		"end": arena.environment.fog_depth_end,
	}


func _apply_atmosphere(atmo: Dictionary) -> void:
	if arena == null:
		return
	var sky: Dictionary = atmo.get("sky", {})
	arena.sky_material.sky_top_color = U.rgb(String(sky.get("top", "#241433")))
	arena.sky_material.sky_horizon_color = U.rgb(String(sky.get("horizon", "#ffb35c")))
	arena.sky_material.ground_bottom_color = U.rgb(String(sky.get("mid", "#6b2f42")))
	arena.sky_material.ground_horizon_color = U.rgb(String(sky.get("horizon", "#ffb35c")))
	var fog: Dictionary = atmo.get("fog", {})
	arena.environment.fog_light_color = U.rgb(String(fog.get("color", "#4b2731")))
	arena.environment.fog_depth_begin = float(fog.get("near", 38.0))
	arena.environment.fog_depth_end = float(fog.get("far", 128.0))
	for spec: Dictionary in atmo.get("lights", []):
		var light: Light3D = null
		if String(spec.get("kind", "point")) == "directional":
			var sun := DirectionalLight3D.new()
			var pos := _vec3(spec.get("position", [0.0, 10.0, -10.0]))
			sun.light_energy = float(spec.get("energy", 1.0))
			# Shine from the spec position toward the stage centre.
			sun.transform = Transform3D(Basis.looking_at(-pos.normalized(), Vector3.UP), pos)
			light = sun
		else:
			var point := OmniLight3D.new()
			point.light_energy = float(spec.get("energy", 1.0))
			point.omni_range = float(spec.get("distance", 45.0))
			point.position = _vec3(spec.get("position", [0.0, 8.0, -20.0]))
			light = point
		light.light_color = U.rgb(String(spec.get("color", "#ffffff")))
		light.shadow_enabled = false
		light.name = "arena-theme-light-%s" % _theme_id
		var parent_node: Node3D = theme_layer if theme_layer != null else self
		parent_node.add_child(light)
		_theme_lights.append(light)


func _restore_baseline() -> void:
	if arena == null or _sky_baseline.is_empty():
		return
	arena.sky_material.sky_top_color = _sky_baseline["sky_top"] as Color
	arena.sky_material.sky_horizon_color = _sky_baseline["sky_horizon"] as Color
	arena.sky_material.ground_bottom_color = _sky_baseline["ground_bottom"] as Color
	arena.sky_material.ground_horizon_color = _sky_baseline["ground_horizon"] as Color
	arena.environment.fog_light_color = _fog_baseline["color"] as Color
	arena.environment.fog_depth_begin = float(_fog_baseline["begin"])
	arena.environment.fog_depth_end = float(_fog_baseline["end"])


static func _vec3(value: Variant) -> Vector3:
	if value is Vector3:
		return value
	if value is Array and (value as Array).size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO
