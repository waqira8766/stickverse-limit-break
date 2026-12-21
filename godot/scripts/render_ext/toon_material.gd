class_name ToonMaterial
extends RefCounted
## Factory for the char/ anime character material set (shaders/char/).
##
## Builds ShaderMaterial instances for `char_toon.gdshader` plus an
## inverted-hull outline pass with `char_outline.gdshader`, driven from fighter
## palette + form data (CONTRACTS.md shapes). Presentation only: nothing here
## touches simulation state.
##
## Caching: a template material per (palette, form) hash is kept in
## `_template_cache`; callers get a duplicate that shares the same Shader
## resource, so flash / dissolve stay per-fighter while shader data stays hot.
## If the shaders fail to load or compile, `attach()` falls back to plain
## StandardMaterial3D so a rig never renders invisible (W6 contract).

const SHADER_TOON_PATH := "res://shaders/char/char_toon.gdshader"
const SHADER_OUTLINE_PATH := "res://shaders/char/char_outline.gdshader"

# Threshold defaults for the three-tone ramp; tuned for the fixed light rig.
const DEFAULT_STEP_LO := 0.34
const DEFAULT_STEP_HI := 0.64

static var _template_cache: Dictionary = {}
static var _shader_toon: Shader = null
static var _shader_outline: Shader = null


## Body material with cel-ramp defaults. Without configure() it renders a
## neutral warm-white toon surface useful for preview scenes.
static func create() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	var shader := _load_shader(SHADER_TOON_PATH)
	if shader == null:
		return mat # shader-less material; attach() falls back to Standard
	mat.shader = shader
	return mat


## Configures tones, rim, emissive and form energy from palette/form data.
## `palette` accepts the RigStyleData palette (StringName keys, Color values)
## or nested JSON hex strings. `form` is one entry of the fighter JSON
## `forms` array (may be empty for base form).
static func configure(mat: ShaderMaterial, palette: Dictionary, form: Dictionary) -> void:
	if mat == null:
		return
	var base := _col(palette, "primary", "primary", Color(0.88, 0.86, 0.82))
	# Skin surfaces look better ramped from the skin tone when present.
	if palette.has(&"skin") or palette.has("skin"):
		base = _col(palette, "skin", "skin", base)
	var shadow := _cool_shadow(base)
	var mid := base.lerp(shadow, 0.42)

	mat.set_shader_parameter("base_color", base)
	mat.set_shader_parameter("mid_color", mid)
	mat.set_shader_parameter("shadow_color", shadow)

	var accent := _col(palette, "accent", "accent", base.lightened(0.2))
	var rim := accent
	var emissive := accent
	if not form.is_empty():
		# Form energy wins over base palette: aura colours the rim, and the
		# emissive slot carries the form glow (e.g. SSJ gold).
		rim = _col(form, "aura", "aura", rim)
		emissive = rim
		var appearance: Variant = form.get("appearance", {})
		if appearance is Dictionary and not (appearance as Dictionary).is_empty():
			rim = _col(appearance as Dictionary, "accent", "accent", rim)
	mat.set_shader_parameter("rim_color", rim)
	mat.set_shader_parameter("emission_color", emissive)
	mat.set_shader_parameter("emission_energy", 0.0 if form.is_empty() else 0.55)


## Shared template per palette+form; call duplicate-safe instance_for() for
## fighters that need independent flash/dissolve state.
static func get_template(palette: Dictionary, form: Dictionary) -> ShaderMaterial:
	var key := _cache_key(palette, form)
	if _template_cache.has(key):
		return _template_cache[key]
	var mat := create()
	configure(mat, palette, form)
	_template_cache[key] = mat
	return mat


## Instance a cached template: same Shader resource, independent uniforms.
static func instance_for(palette: Dictionary, form: Dictionary) -> ShaderMaterial:
	return get_template(palette, form).duplicate() as ShaderMaterial


## Damage flash, 0 = normal, 1 = full flash_color. Call every frame the
## flash is active; pass 0.0 to clear.
static func set_flash(mat: ShaderMaterial, amount: float) -> void:
	if mat == null:
		return
	var m := clampf(amount, 0.0, 1.0)
	mat.set_shader_parameter("flash_amount", m)


## Form-swap / teleport dissolve, 0 = intact, 1 = fully gone. Drives both the
## noise-thresholded discard and the edge burn.
static func set_dissolve(mat: ShaderMaterial, t: float) -> void:
	if mat == null:
		return
	mat.set_shader_parameter("dissolve", clampf(t, 0.0, 1.0))


## Applies the body material to `mesh` and adds an outline hull child.
## Returns the outline MeshInstance3D, or null if the fallback path was used.
## The caller owns geometry/lifetime; only materials are touched here.
static func attach(mesh: MeshInstance3D, palette: Dictionary, form: Dictionary,
		outline_width_scale: float = 1.0) -> MeshInstance3D:
	if mesh == null:
		return null
	var toon_shader := _load_shader(SHADER_TOON_PATH)
	if toon_shader == null:
		mesh.material_override = _fallback_standard(palette, form)
		return null
	var body := instance_for(palette, form)
	mesh.material_override = body

	var outline_shader := _load_shader(SHADER_OUTLINE_PATH)
	if outline_shader == null:
		return null # body renders toon; outline is decorative
	var hull := MeshInstance3D.new()
	hull.name = "OutlineHull"
	hull.mesh = mesh.mesh
	hull.scale = Vector3.ONE
	hull.transform = Transform3D.IDENTITY
	var outline := ShaderMaterial.new()
	outline.shader = outline_shader
	outline.set_shader_parameter("width_scale", outline_width_scale)
	_copy_game_uniforms(body, outline)
	hull.material_override = outline
	mesh.add_child(hull)
	return hull


## Fallback when shaders cannot compile: a readable StandardMaterial3D so the
## fighter never disappears. W6 can branch on `get_shader_or_null() == null`.
static func _fallback_standard(palette: Dictionary, form: Dictionary) -> StandardMaterial3D:
	var std := StandardMaterial3D.new()
	std.roughness = 0.9
	std.metallic = 0.0
	var base := _col(palette, "primary", "primary", Color(0.88, 0.86, 0.82))
	if not form.is_empty():
		base = _col(form, "aura", "aura", base)
	std.albedo_color = base
	if not form.is_empty():
		std.emission_enabled = true
		std.emission = base
		std.emission_energy_multiplier = 0.4
	return std


static func _copy_game_uniforms(body: ShaderMaterial, outline: ShaderMaterial) -> void:
	for u in ["flash_color", "flash_amount", "dissolve", "dissolve_scale",
			"dissolve_edge_color", "dissolve_edge_width"]:
		outline.set_shader_parameter(u, body.get_shader_parameter(u))


static func _load_shader(path: String) -> Shader:
	var cached: Shader = _shader_toon if path == SHADER_TOON_PATH else _shader_outline
	if cached != null:
		return cached
	if not ResourceLoader.exists(path):
		push_warning("ToonMaterial: missing shader %s; using fallback" % path)
		return null
	var loaded: Resource = ResourceLoader.load(path, "Shader")
	if loaded == null or not (loaded is Shader):
		push_warning("ToonMaterial: failed to load shader %s; using fallback" % path)
		return null
	if path == SHADER_TOON_PATH:
		_shader_toon = loaded
	else:
		_shader_outline = loaded
	return loaded


static func _cache_key(palette: Dictionary, form: Dictionary) -> String:
	var parts: Array[String] = []
	for k: Variant in palette.keys():
		parts.append("%s=%s" % [k, _col_value(palette.get(k))])
	var form_key := ""
	if not form.is_empty():
		var appearance: Variant = form.get("appearance", {})
		form_key = "%s|%s|%s|%s" % [
			str(form.get("name", "")),
			_col_value(form.get("aura", "")),
			_col_value((appearance as Dictionary).get("accent", "")) if appearance is Dictionary else "",
			_col_value((appearance as Dictionary).get("hairColor", "")) if appearance is Dictionary else "",
		]
	return "|".join(parts) + "#" + form_key


static func _col_value(raw: Variant) -> String:
	if raw is Color:
		return (raw as Color).to_html(true)
	return str(raw)


## Reads a colour from a palette-ish dictionary. Accepts Color or hex/name
## strings; keys are checked as-is then as StringName variants.
static func _col(dict: Dictionary, key_a: String, key_b: String, fallback: Color) -> Color:
	var raw: Variant = dict.get(key_a, dict.get(key_b, null))
	if raw is Color:
		return raw
	if raw is String and not (raw as String).is_empty():
		return Color.from_string(raw, fallback)
	return fallback


## Cool/desaturated shadow tone: desaturate to luminance, push towards
## blue-violet, then darken. Keeps dark fighters readable (no black blobs).
static func _cool_shadow(base: Color) -> Color:
	var g := base.get_luminance()
	var grey := Color(g, g, g)
	var cool := grey.lerp(Color(0.36, 0.42, 0.72), 0.28)
	cool = cool.darkened(0.38)
	# Near-black bases need lightening instead of more darkening.
	if g < 0.09:
		cool = grey.lerp(Color(0.30, 0.32, 0.52), 0.35)
	return cool
