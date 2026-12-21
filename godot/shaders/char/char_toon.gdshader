shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, depth_draw_opaque;
// Cel-shaded character material for the fighter rigs (char/ ownership).
//
// Lighting is art-directed, not PBR: a fixed light direction feeds a three-tone
// cel ramp (shadow / mid / light) with two configurable thresholds. Tones can
// come from a sampled gradient (ramp_texture) or from the three uniform
// fallback colours, so ToonMaterial can always drive it from fighter palette
// data even if no ramp texture is authored.
//
// Slots driven by the game at runtime (see ToonMaterial in render_ext):
//   * emission_*        form energy (additive, feeds bloom when enabled)
//   * flash_amount      damage flash towards flash_color
//   * dissolve          form-swap / teleport dissolve (procedural noise, no
//                       texture and no screen reads -> GL Compatibility safe)
//
// GL Compatibility notes: unshaded + shadows_disabled, no screen/SDF
// textures, no instancing features. All noise is analytic in the fragment
// shader, so the material has zero texture dependencies by default.

group_uniforms albedo;
uniform vec3 base_color : source_color = vec3(0.88, 0.86, 0.82);
uniform vec3 mid_color : source_color = vec3(0.52, 0.48, 0.58);
// Cool, desaturated shadow by default: tinted towards blue-violet instead of
// black so silhouettes stay readable against the dark torii arena.
uniform vec3 shadow_color : source_color = vec3(0.22, 0.20, 0.34);
uniform float saturation : hint_range(0.0, 2.0) = 1.1;

group_uniforms ramp;
// Sample a 1D gradient (x = remapped NdotL) for art-controlled tone steps.
// Keep use_ramp_texture = false to fall back to the uniform three tones.
uniform bool use_ramp_texture = false;
uniform sampler2D ramp_texture : hint_default_white, filter_linear;
uniform vec3 light_dir = vec3(-0.35, 0.62, 0.70);
// shadow->mid step and mid->light step over remapped NdotL.
uniform float step_lo : hint_range(0.0, 1.0) = 0.34;
uniform float step_hi : hint_range(0.0, 1.0) = 0.64;
// 0 = razor-sharp anime steps, higher = softened banding.
uniform float edge_softness : hint_range(0.0, 0.25) = 0.015;

group_uniforms rim;
uniform vec3 rim_color : source_color = vec3(1.0, 0.84, 0.45);
uniform vec3 rim_direction = vec3(0.30, 0.42, 0.85);
uniform float rim_power : hint_range(0.0, 8.0) = 2.4;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.55;

group_uniforms specular;
uniform vec3 specular_color : source_color = vec3(1.0);
uniform float spec_strength : hint_range(0.0, 2.0) = 0.0;
uniform float spec_power : hint_range(1.0, 128.0) = 32.0;
// Hard threshold keeps the highlight as an anime "glint" instead of a PBR sheen.
uniform float spec_threshold : hint_range(0.0, 1.0) = 0.85;

group_uniforms emission;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy : hint_range(0.0, 4.0) = 0.0;

group_uniforms game;
uniform vec3 flash_color : source_color = vec3(1.0, 0.32, 0.26);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
uniform float dissolve_scale : hint_range(0.5, 32.0) = 6.0;
uniform vec3 dissolve_edge_color : source_color = vec3(0.55, 0.75, 1.0);
uniform float dissolve_edge_width : hint_range(0.0, 0.25) = 0.06;

varying vec3 v_normal_w;
varying vec3 v_world_pos;

float _hash13(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453123);
}

// Cheap 3D value noise: stable under rotation of world position, good enough
// for a dissolve mask, and free of any texture fetch (GL Compatibility safe).
float _value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = _hash13(i);
	float n100 = _hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = _hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = _hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = _hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = _hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = _hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = _hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
		f.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal_w = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(v_normal_w);
	vec3 light = normalize(light_dir);
	// Remap to 0..1 so both lit and unlit sides ramp through the tones.
	float ndl = dot(n, light) * 0.5 + 0.5;

	// --- Cel ramp -------------------------------------------------------
	vec3 tone;
	if (use_ramp_texture) {
		tone = texture(ramp_texture, vec2(clamp(ndl, 0.0, 1.0), 0.5)).rgb;
	} else {
		float s_lo = smoothstep(step_lo - edge_softness, step_lo + edge_softness, ndl);
		float s_hi = smoothstep(step_hi - edge_softness, step_hi + edge_softness, ndl);
		tone = mix(shadow_color, mid_color, s_lo);
		tone = mix(tone, base_color, s_hi);
	}

	float luma = dot(tone, vec3(0.299, 0.587, 0.114));
	vec3 col = mix(vec3(luma), tone, saturation);

	// --- Fresnel rim ----------------------------------------------------
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float facing = clamp(dot(n, view_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - facing, rim_power);
	float back = clamp(dot(n, normalize(rim_direction)) * 0.5 + 0.5, 0.0, 1.0);
	col = mix(col, rim_color, clamp(fresnel * back * rim_strength, 0.0, 1.0));

	// --- Hard anime specular --------------------------------------------
	if (spec_strength > 0.001) {
		vec3 h = normalize(light + view_dir);
		float spec = pow(clamp(dot(n, h), 0.0, 1.0), spec_power);
		col += specular_color * step(spec_threshold, spec) * spec_strength;
	}

	// --- Emissive slot (form energy) ------------------------------------
	col += emission_color * emission_energy;

	// --- Dissolve (threshold + edge burn) --------------------------------
	if (dissolve > 0.0) {
		float dn = _value_noise(v_world_pos * dissolve_scale);
		if (dn < dissolve) {
			discard;
		}
		float band = 1.0 - smoothstep(dissolve, dissolve + dissolve_edge_width, dn);
		col = mix(col, dissolve_edge_color, band * 0.85);
		col += dissolve_edge_color * band * 0.6;
	}

	// --- Damage flash (applied last so it overrides everything) ----------
	col = mix(col, flash_color, clamp(flash_amount, 0.0, 1.0));

	ALBEDO = col;
}
