class_name LightingRig
extends Node3D
## Three-light stage lighting for the Godot rebuild (presentation only).
##
## Cost contract: at most 3 OmniLight/DirectionalLight3D nodes total, and the
## ONLY shadow-casting light is the key directional. On GL Compatibility a
## directional shadow is a single extra shadow map; omni/spot shadows stay off
## at every preset. All values are presentation state — nothing here may feed
## simulation (AGENTS.md determinism rule).
##
## Preset indices match QualitySettings.TIERS:
##   0 = low ("Swift"), 1 = medium, 2 = high, 3 = ultra.
## low: no realtime directional shadow — blob shadows (ShadowBlob) carry the
## ground contact. medium+: key light directional shadows on, sized by preset.

# Energy levels (lux-ish for directional, raw for omni). Kept low so the three
# lights sum to roughly one "sun" — GL Compatibility forward shading is cheap
# per light but we still want a ≤3-light budget.
const KEY_ENERGY := 1.15
const FILL_ENERGY := 0.35
const RIM_ENERGY := 0.55
const AMBIENT_ENERGY := 0.35

# Directional shadow map size per preset tier (0 = disabled). Matches the
# shadowMap column of QualitySettings.PRESETS; medium uses 1024 in TS and the
# task brief allows directional shadows from medium+.
const SHADOW_SIZES := [0, 1024, 2048, 2048]

# Slow drift amplitudes — subtle enough to never read as a light change,
# deterministic: driven by elapsed time handed in via update(), not timers.
const DRIFT_YAW := 0.035 # radians of yaw wobble
const DRIFT_PERIOD := 11.0 # seconds
const FLICKER_DECAY := 6.5 # per second, exponential
const FLICKER_ENERGY := 0.45 # peak extra key energy at add_flash(1.0)

var key_light: DirectionalLight3D
var fill_light: OmniLight3D
var rim_light: OmniLight3D
var world_env: WorldEnvironment

var _flash := 0.0
var _base_key_energy := KEY_ENERGY
var _drift_phase := 0.0


func _init() -> void:
	key_light = DirectionalLight3D.new()
	key_light.light_energy = KEY_ENERGY
	key_light.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
	key_light.shadow_enabled = false
	key_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key_light.shadow_blur = 1.2
	# Tight ortho box around the ~22m fight strip; keeps 1024 maps usable.
	key_light.directional_shadow_max_distance = 24.0
	key_light.directional_shadow_fade_start = 0.9
	add_child(key_light)

	fill_light = OmniLight3D.new()
	fill_light.light_energy = FILL_ENERGY
	fill_light.omni_range = 26.0
	fill_light.shadow_enabled = false
	fill_light.position = Vector3(-7.0, 5.5, 6.0)
	add_child(fill_light)

	rim_light = OmniLight3D.new()
	rim_light.light_energy = RIM_ENERGY
	rim_light.omni_range = 22.0
	rim_light.shadow_enabled = false
	rim_light.position = Vector3(0.0, 4.2, -8.5) # behind the fighters
	add_child(rim_light)

	# Ambient comes free via WorldEnvironment background energy — no light node.
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.04, 0.05, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.7)
	env.ambient_light_energy = AMBIENT_ENERGY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_env.environment = env
	add_child(world_env)

	set_theme_palette_name("celestial")


## preset: 0 low, 1 medium, 2 high, 3 ultra (QualitySettings.TIERS index).
## low: realtime shadows off, blob shadows only. medium+: one directional map.
func apply_quality(preset: int) -> void:
	var tier: int = clampi(preset, 0, SHADOW_SIZES.size() - 1)
	var size: int = SHADOW_SIZES[tier]
	if size <= 0:
		key_light.shadow_enabled = false
	else:
		key_light.shadow_enabled = true
		# DirectionalLight3D has no per-light shadow map size property in
		# Godot 4.8; the atlas size is a server-level setting.
		RenderingServer.directional_shadow_atlas_set_size(size, true)


## palette: Dictionary with optional "key", "fill", "rim", "ambient" Colors, or
## a theme name string resolved against THEME_PALETTES.
func set_theme_palette(palette: Dictionary) -> void:
	key_light.light_color = palette.get("key", Color(1.0, 0.95, 0.85))
	fill_light.light_color = palette.get("fill", Color(0.6, 0.7, 1.0))
	rim_light.light_color = palette.get("rim", Color(0.4, 0.75, 1.0))
	if world_env.environment:
		world_env.environment.ambient_light_color = palette.get("ambient", Color(0.5, 0.55, 0.7))
		world_env.environment.background_color = palette.get("background", Color(0.04, 0.05, 0.09))


func set_theme_palette_name(theme: String) -> void:
	set_theme_palette(THEME_PALETTES.get(theme, THEME_PALETTES["celestial"]))


## Call from the game on hits for an impact flicker (presentation only).
func add_flash(strength: float) -> void:
	_flash = clampf(_flash + strength, 0.0, 1.5)


## Subtle drift + impact flicker. dt is presentation delta (render side) — this
## node animates light only, never simulation state, so delta is safe here.
func update(dt: float, elapsed: float) -> void:
	_drift_phase = elapsed
	_flash = maxf(_flash - FLICKER_DECAY * dt * _flash, 0.0)
	var drift := sin(TAU * _drift_phase / DRIFT_PERIOD) * DRIFT_YAW
	key_light.rotation.y = deg_to_rad(28.0) + drift
	_base_key_energy = KEY_ENERGY + 0.05 * sin(TAU * _drift_phase / (DRIFT_PERIOD * 1.7))
	key_light.light_energy = _base_key_energy + FLICKER_ENERGY * _flash
	# Flicker also warms the key slightly for a punchier read on hits.
	key_light.light_color = key_light.light_color.lerp(Color(1.0, 0.9, 0.8), _flash * 0.4)

# Per-arena palettes: key / fill / rim / ambient. Rim is intentionally the most
# saturated channel — it is the "anime edge" light. These are original picks,
# not sampled from any licensed source.
const THEME_PALETTES := {
	"celestial": {
		"key": Color(1.0, 0.94, 0.82),
		"fill": Color(0.55, 0.66, 1.0),
		"rim": Color(0.95, 0.72, 1.0),
		"ambient": Color(0.52, 0.56, 0.74),
		"background": Color(0.05, 0.05, 0.10),
	},
	"dragonball": {
		"key": Color(1.0, 0.98, 0.90),
		"fill": Color(0.75, 0.85, 1.0),
		"rim": Color(1.0, 0.78, 0.25),
		"ambient": Color(0.60, 0.62, 0.72),
		"background": Color(0.10, 0.20, 0.42),
	},
	"onepiece": {
		"key": Color(1.0, 0.93, 0.78),
		"fill": Color(0.45, 0.78, 0.95),
		"rim": Color(0.30, 0.95, 0.80),
		"ambient": Color(0.52, 0.62, 0.68),
		"background": Color(0.06, 0.22, 0.34),
	},
	"naruto": {
		"key": Color(1.0, 0.90, 0.74),
		"fill": Color(0.72, 0.72, 0.90),
		"rim": Color(1.0, 0.55, 0.30),
		"ambient": Color(0.58, 0.55, 0.60),
		"background": Color(0.12, 0.10, 0.14),
	},
	"jojo": {
		"key": Color(0.95, 0.88, 1.0),
		"fill": Color(0.45, 0.40, 0.85),
		"rim": Color(1.0, 0.35, 0.55),
		"ambient": Color(0.45, 0.42, 0.60),
		"background": Color(0.07, 0.05, 0.12),
	},
	"bleach": {
		"key": Color(0.88, 0.94, 1.0),
		"fill": Color(0.50, 0.60, 0.85),
		"rim": Color(0.55, 0.85, 1.0),
		"ambient": Color(0.45, 0.52, 0.66),
		"background": Color(0.03, 0.05, 0.08),
	},
}
