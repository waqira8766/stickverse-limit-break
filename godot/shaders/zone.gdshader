shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// Collapsed-space zone: dark ground plane with a procedural spiral field,
// nested rings and rim. Port of src/vfx/shaders.ts ZONE_FRAGMENT.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform vec3 color : source_color = vec3(0.66, 0.60, 1.0);
uniform float time = 0.0;
uniform float alpha : hint_range(0.0, 1.0) = 1.0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float gain : hint_range(0.0, 2.0) = 1.0;

varying vec2 v_uv;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(13.1, 7.7);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	v_uv = UV;
}

void fragment() {
	vec2 p = (v_uv - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	float swirl = 0.5 + 0.5 * sin(ang * 3.0 + r * 10.0 - time * 2.2);
	float n = fbm3(vec2(ang * 1.4 + time * 0.05, r * 3.0 - time * 0.15));
	float field = (1.0 - smoothstep(0.15, 1.0, r)) * smoothstep(0.05, 0.5, r);
	field *= (0.35 + 0.65 * swirl) * (0.5 + 0.5 * n);
	float ring = (1.0 - smoothstep(0.0, 0.05, abs(r - 0.82))) + 0.55 * (1.0 - smoothstep(0.0, 0.035, abs(r - 0.58)));

	float a = (field * 0.45 + ring * 0.7) * alpha * (0.65 + 0.35 * progress) * gain;
	if (a < 0.005) {
		discard;
	}
	vec3 col = mix(vec3(0.015, 0.01, 0.035), color, clamp(ring * 0.7 + field * 0.45, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.9);
}
