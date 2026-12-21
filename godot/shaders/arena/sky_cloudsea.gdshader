// Skydome + cloud sea — port of the SKY_FRAG cloud band from
// src/arenas/CelestialArena.ts, retuned for the GL Compatibility renderer.
//
// Contract:
// - Draw on an inward-facing sphere (cull_front) centred on the arena.
// - Presentation only; `time` is pushed per rendered frame by ArenaFx.
// - Cheap by design: 2 x 5-octave value-noise fbm, one hash for stars,
//   zero texture reads, zero screen/compute features.
//
// The atan() azimuth has one hard seam like the TS original; place the dome
// so the seam falls behind the fight camera.

shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

uniform float time : hint_range(0.0, 3600.0) = 0.0;
uniform vec3 sun_dir = vec3(0.0, 0.2, -1.0);
uniform vec3 top_color : source_color = vec3(0.10, 0.08, 0.22);
uniform vec3 mid_color : source_color = vec3(0.36, 0.18, 0.27);
uniform vec3 horizon_color : source_color = vec3(1.0, 0.70, 0.36);
uniform vec3 sun_color : source_color = vec3(1.0, 0.90, 0.69);
uniform float cloud_density : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_scale : hint_range(0.2, 4.0) = 1.0;
uniform float cloud_contrast : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_speed : hint_range(0.0, 0.2) = 0.01;
uniform float star_amount : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_dir;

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

// 5 octaves (under the 6-octave budget): painterly needs the mid octaves more
// than the dust, so amplitude decays faster than classic 0.5 fbm.
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(13.7, 7.1);
		a *= 0.52;
	}
	return v;
}

void vertex() {
	// Dome is translation-only, so the local position IS the view direction.
	v_dir = normalize(VERTEX);
}

void fragment() {
	vec3 rd = normalize(v_dir);
	vec3 sun = normalize(sun_dir);

	// Vertical three-stop gradient: horizon -> mid -> top.
	float h = clamp(rd.y, -1.0, 1.0);
	vec3 col = mix(horizon_color, mid_color, smoothstep(-0.02, 0.34, h));
	col = mix(col, top_color, smoothstep(0.28, 0.85, h));

	// Sun halo + disc, drawn under the clouds so bands veil it.
	float sd = dot(rd, sun);
	float sun_disc = smoothstep(0.9985, 0.9996, sd);
	float sun_halo = pow(max(sd, 0.0), 48.0) * 0.6 + pow(max(sd, 0.0), 8.0) * 0.12;
	col += sun_color * sun_halo;

	// Scrolling fbm cloud band, horizontally stretched like the TS sea.
	vec2 sky_uv = vec2(atan(rd.z, rd.x) * 1.35, rd.y * 4.2) * cloud_scale;
	float drift = time * cloud_speed;
	float cloud_a = fbm(sky_uv * vec2(1.1, 2.6) + vec2(drift, 0.0));
	float cloud_b = fbm(sky_uv * vec2(2.2, 4.1) + vec2(drift * 1.7 + 8.2, 2.3));
	float band = cloud_a * 0.65 + cloud_b * 0.45;
	// density moves the coverage threshold, contrast sharpens the transition.
	float threshold = mix(0.78, 0.38, cloud_density);
	float softness = mix(0.36, 0.08, cloud_contrast);
	float cloud = smoothstep(threshold, threshold + softness, band);
	cloud *= smoothstep(0.02, 0.18, h) * (1.0 - smoothstep(0.58, 0.85, h));
	vec3 cloud_shade = mix(mid_color * 0.75, horizon_color * 0.85, smoothstep(0.0, 0.5, h));
	vec3 cloud_light = mix(cloud_shade, sun_color, pow(max(sd, 0.0), 3.0) * 0.8);
	col = mix(col, cloud_light, cloud * 0.72);

	// Optional early stars, gated by star_amount (night/dusk skies only).
	if (star_amount > 0.001) {
		vec2 star_uv = floor(vec2(atan(rd.z, rd.x) * 90.0, h * 160.0));
		float star = step(0.9975, hash12(star_uv)) * smoothstep(0.35, 0.75, h);
		star *= 0.5 + 0.5 * sin(time * 1.5 + hash12(star_uv + 7.0) * 30.0);
		col += vec3(0.8, 0.86, 1.0) * star * 0.7 * star_amount;
	}

	// Horizon glow band: warm bleed where the sky meets the cloud sea.
	col += horizon_color * pow(1.0 - max(h, 0.0), 12.0) * 0.25;
	col += sun_color * sun_disc * 1.5;

	ALBEDO = col;
	ALPHA = 1.0;
}
