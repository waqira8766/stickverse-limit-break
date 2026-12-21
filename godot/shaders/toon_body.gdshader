shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, shadows_disabled;
// Three-tone cel body for the stickman rigs. Lighting is art-directed (fixed
// light direction) instead of PBR so the two hard steps survive any quality
// preset and the GL Compatibility renderer. `form_aura_tint` is the form slot:
// W6 sets it on transform, leaving base colours untouched.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform vec3 base_color : source_color = vec3(0.88, 0.86, 0.82);
uniform vec3 mid_color : source_color = vec3(0.52, 0.48, 0.58);
uniform vec3 shade_color : source_color = vec3(0.16, 0.13, 0.22);
uniform vec3 light_dir = vec3(-0.35, 0.62, 0.70);
uniform float step_hi : hint_range(0.0, 1.0) = 0.58;
uniform float step_lo : hint_range(0.0, 1.0) = 0.28;
uniform vec3 rim_color : source_color = vec3(1.0, 0.84, 0.45);
uniform vec3 rim_direction = vec3(0.30, 0.42, 0.85);
uniform float rim_power : hint_range(0.0, 4.0) = 1.6;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.55;
uniform float saturation : hint_range(0.0, 2.0) = 1.15;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy : hint_range(0.0, 4.0) = 0.0;
uniform vec3 form_aura_tint : source_color = vec3(0.0);
uniform float form_aura_energy : hint_range(0.0, 3.0) = 0.0;

varying vec3 v_normal_w;
varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal_w = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(v_normal_w);
	vec3 light = normalize(light_dir);
	float ndl = dot(n, light) * 0.5 + 0.5;

	// Two hard steps -> exactly three flat tones (the anime cel ramp).
	vec3 col = shade_color;
	if (ndl >= step_lo) {
		col = mid_color;
	}
	if (ndl >= step_hi) {
		col = base_color;
	}

	// Backlit rim: saturation lift towards the energy colour instead of a
	// white specular sheen, which reads flat on a stick silhouette.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float facing = clamp(dot(n, view_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - facing, rim_power);
	float back = clamp(dot(n, normalize(rim_direction)) * 0.5 + 0.5, 0.0, 1.0);
	float rim = fresnel * back * rim_strength * clamp(quality_scale, 0.0, 1.5);
	col = mix(col, rim_color, clamp(rim, 0.0, 1.0));

	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(luma), col, saturation);

	// Emissive + form-aura slots. Values above 1.0 feed the bloom pass on
	// presets that enable it.
	col += emission_color * emission_energy;
	col += form_aura_tint * form_aura_energy * (0.35 + 0.65 * fresnel);

	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
