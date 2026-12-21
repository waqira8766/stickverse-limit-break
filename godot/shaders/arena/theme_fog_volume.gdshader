// Theme fog volume — unshaded translucent box that layers horizontal anime
// mist bands over the arena, ported from the fog half of the TS theme layer
// (src/arenas/themes/ArenaThemeLayer.ts) as a self-shaded volume.
//
// Contract:
// - Draw on a BoxMesh around the play space; the mesh IS the volume, no
//   raymarching, no depth texture (GL Compatibility safe).
// - Depth-tested against the world, depth-write OFF so it never occludes.
// - Presentation only; `time` is pushed per rendered frame by ArenaFx.

shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform float time : hint_range(0.0, 3600.0) = 0.0;
uniform vec3 tint : source_color = vec3(0.42, 0.35, 0.42);
uniform float max_density : hint_range(0.0, 1.0) = 0.45;
uniform float scale : hint_range(0.005, 0.2) = 0.05;
uniform float band_frequency : hint_range(0.05, 2.0) = 0.35;
uniform float drift_speed : hint_range(0.0, 2.0) = 0.2;

varying vec3 v_local;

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

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	// Horizontal noise sheet drifting sideways through the volume.
	float n = vnoise(v_local.xz * scale + vec2(time * drift_speed, time * drift_speed * 0.35));
	n = n * 0.7 + 0.3 * vnoise(v_local.xz * scale * 2.3 - vec2(time * drift_speed * 0.6, 0.0));

	// Posterized horizontal bands: 3 visible steps, wobbled by the noise so
	// band edges read as hand-inked rather than ruler-straight.
	float band_wave = sin(v_local.y * band_frequency * 6.28318 + n * 1.6);
	float band = floor(clamp(band_wave * 0.5 + 0.5, 0.0, 1.0) * 3.0 + 0.5) / 3.0;

	vec3 col = tint * mix(0.72, 1.08, band);
	float a = max_density * mix(0.3, 1.0, band) * (0.55 + 0.45 * n);

	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
