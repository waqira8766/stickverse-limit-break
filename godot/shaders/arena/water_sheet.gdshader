// Water sheet — stylized onepiece ocean AND naruto waterfall in one shader.
// Port of the ocean/waterfall dressing from src/arenas/themes/builders/
// {onepiece,naruto}.ts, replacing baked textures with procedural noise.
//
// Contract:
// - Ocean: horizontal PlaneMesh. Waterfall: vertical QuadMesh. The only
//   difference is the mesh + uniform values (uv_scale, speed, foam_amount).
// - Opaque and unshaded: foam and glitter are written into ALBEDO, so depth
//   sorting is trivial and the sheet depth-writes normally.
// - Cost: 6 single-octave value-noise taps (2 scrolling layers x 3 taps for
//   a finite-difference pseudo-normal) — no fbm, no textures, no derivatives
//   beyond fwidth.

shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float time : hint_range(0.0, 3600.0) = 0.0;
uniform vec3 water_color : source_color = vec3(0.16, 0.50, 0.61);
uniform vec3 deep_color : source_color = vec3(0.03, 0.16, 0.26);
uniform vec3 foam_color : source_color = vec3(0.95, 0.97, 0.94);
uniform float speed : hint_range(0.0, 8.0) = 0.6;
uniform float foam_amount : hint_range(0.0, 1.0) = 0.35;
uniform vec3 sun_dir = vec3(-0.3, 0.22, -1.0);
uniform vec2 uv_scale = vec2(40.0, 40.0);
uniform float wave_scale : hint_range(0.01, 0.5) = 0.08;
uniform float bump_strength : hint_range(0.0, 4.0) = 0.7;
uniform float glitter_power : hint_range(8.0, 512.0) = 120.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec2 v_uv;
varying vec3 v_view_to_frag; // world-space camera -> fragment

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Two scrolling layers. uv_scale converts UV to metres so noise density is
// identical on a 190 m ocean and a 12 m waterfall.
float wave_height(vec2 uv_metres) {
	vec2 p = uv_metres * wave_scale;
	float a = vnoise(p + vec2(time * speed, time * speed * 0.6));
	float b = vnoise(p * 2.3 + vec2(-time * speed * 1.3, time * speed * 0.4) + vec2(8.2, 3.1));
	return a * 0.65 + b * 0.35;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_uv = UV;
	v_view_to_frag = v_world_pos - CAMERA_POSITION_WORLD;
}

void fragment() {
	vec2 uv_metres = v_uv * uv_scale;

	// Finite-difference pseudo-normal from the wave height field.
	float h0 = wave_height(uv_metres);
	float eps = 0.35; // sample gap in metres
	float dhdx = (wave_height(uv_metres + vec2(eps, 0.0)) - h0) / eps;
	float dhdy = (wave_height(uv_metres + vec2(0.0, eps)) - h0) / eps;

	// Tangent frame robust for both a +Y plane (ocean) and a +Z quad (fall).
	vec3 n = normalize(v_world_normal);
	vec3 up_ref = abs(n.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 tangent = normalize(cross(up_ref, n));
	vec3 bitangent = cross(n, tangent);
	vec3 wn = normalize(n - tangent * dhdx * bump_strength - bitangent * dhdy * bump_strength);

	vec3 view_dir = normalize(-v_view_to_frag); // fragment -> camera
	float ndv = clamp(dot(wn, view_dir), 0.0, 1.0);

	// Fresnel rim: grazing angles pick up the bright surface tone.
	float fresnel = pow(1.0 - ndv, 3.0);
	vec3 col = mix(deep_color, water_color, clamp(fresnel * 1.5 + h0 * 0.25, 0.0, 1.0));
	col += water_color * pow(fresnel, 3.0) * 0.35;

	// Sun glitter: tight Blinn lobe over the distorted normal.
	vec3 sun = normalize(sun_dir);
	vec3 half_vec = normalize(view_dir + sun);
	float glitter = pow(max(dot(wn, half_vec), 0.0), glitter_power);
	col += mix(water_color, vec3(1.0), 0.75) * glitter * 1.4;

	// Foam threshold on wave crests; foam_amount slides the cutoff.
	float crest = h0 * (0.65 + 0.35 * fresnel);
	float threshold = mix(0.95, 0.60, foam_amount);
	float foam = smoothstep(threshold, threshold + 0.08, crest);
	col = mix(col, foam_color, foam);

	ALBEDO = col;
	ALPHA = 1.0;
}
