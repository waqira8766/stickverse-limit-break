class_name ShadowBlob
extends MeshInstance3D
## Soft fake ground shadow under a fighter — port of the FighterView.ts blob
## (plane at y=0.012, radial texture, scale/opacity driven by height).
##
## Presentation only, purely ADDITIVE: this node draws a dark translucent disc.
## It must NEVER gate or hide the fighter itself (KO lesson: a hidden fighter
## looks dead). Fighter visibility is owned by the fighter view, not here.
## Independent of LightingRig: works with realtime shadows on or off.

# FighterView.ts: PlaneGeometry(1.75, 1.05) → base half-extents used here as a
# full-size XZ footprint; scale clamps from src/fighters/FighterView.ts:302.
const BASE_SIZE := Vector2(1.75, 1.05)
const GROUND_Y := 0.012
const SCALE_MIN := 0.55
const SCALE_MAX := 1.1
const SCALE_FALLOFF := 0.09 # scale = 1 - height * 0.09
const OPACITY_MIN := 0.14
const OPACITY_MAX := 0.75
const OPACITY_FALLOFF := 0.1 # opacity = 0.75 - height * 0.1

var _shader_material: ShaderMaterial


func _init() -> void:
	var quad := QuadMesh.new()
	quad.size = BASE_SIZE
	quad.orientation = PlaneMesh.FACE_Y
	mesh = quad
	position = Vector3(0.0, GROUND_Y, 0.0)
	# Draw after opaque ground; no shadows received/cast by the blob itself.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform vec4 blob_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.75;

void fragment() {
	// Soft radial gradient: solid center, feathered edge (UV 0..1 quad).
	float d = distance(UV, vec2(0.5));
	float a = smoothstep(0.5, 0.12, d);
	ALBEDO = blob_color.rgb;
	ALPHA = a * opacity;
}
"""
	_shader_material = ShaderMaterial.new()
	_shader_material.shader = shader
	_shader_material.render_priority = 1
	material_override = _shader_material

	visible = false


## x/z: ground position under the fighter. facing: visual yaw in radians
## (blob is elliptical, so it rotates with the fighter like TS rotation.z).
func set_target(x: float, z: float, facing: float) -> void:
	position = Vector3(x, GROUND_Y, z)
	# QuadMesh FACE_Y bakes the plane in the XZ of local space; rotate around Y.
	rotation = Vector3(0.0, facing, 0.0)


## y: fighter height above ground. Applies the exact TS clamps:
## scale = clamp(1 - h*0.09, 0.55, 1.1), opacity = clamp(0.75 - h*0.1, 0.14, 0.75)
func set_height(y: float) -> void:
	var h := maxf(y, 0.0)
	var s: float = clampf(1.0 - h * SCALE_FALLOFF, SCALE_MIN, SCALE_MAX)
	scale = Vector3(s, 1.0, s)
	if _shader_material:
		_shader_material.set_shader_parameter(
			"opacity", clampf(OPACITY_MAX - h * OPACITY_FALLOFF, OPACITY_MIN, OPACITY_MAX))


## Toggle the blob itself. Never call this to hide a fighter — it only mutes
## the ground contact shadow.
func set_enabled(enabled: bool) -> void:
	visible = enabled


func is_enabled() -> bool:
	return visible
