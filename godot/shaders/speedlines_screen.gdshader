shader_type canvas_item;
render_mode blend_mix, unshaded;
// Full-screen radial ink speed lines (AnimeScreenEffect replacement, 2D layer
// quad). No texture: two angular hash layers of crisp radial lines, gated by
// quality_scale. `seed` advances while the burst is alive so the lines churn.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float seed : hint_range(0.0, 32.0) = 3.17;
uniform float aspect : hint_range(0.1, 4.0) = 1.777;
uniform vec3 line_color : source_color = vec3(1.0);
uniform vec3 domain_color : source_color = vec3(0.43, 0.36, 1.0);
uniform float domain_amount : hint_range(0.0, 1.0) = 0.0;

float screen_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float speedline_mask(vec2 p, float r, float s, float lanes) {
	float ang = atan(p.y, p.x);
	float a = (ang / 6.2831853 + 0.5) * lanes;
	float lane = abs(fract(a) - 0.5);
	float h = screen_hash(vec2(floor(a), s));
	float width = 0.08 + 0.13 * h;
	float line = (1.0 - smoothstep(0.0, width, lane)) * step(0.68, h);
	float radial = smoothstep(0.07, 0.52, r) * (1.0 - smoothstep(0.62, 1.12, r));
	return line * radial;
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(max(aspect, 0.1), 1.0);
	float r = length(p);
	float lines = speedline_mask(p, r, seed, 78.0);
	if (quality_scale > 0.5) {
		lines = max(lines, speedline_mask(p, r, seed + 19.0, 43.0) * 0.65);
	}
	vec3 tint = mix(line_color, domain_color * 1.6, clamp(domain_amount, 0.0, 1.0) * 0.4);
	float a = clamp(lines * intensity * 0.85, 0.0, 0.9);
	COLOR = vec4(tint, a);
}
