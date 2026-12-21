shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Shockwave ring on a unit quad. The MultiMesh transform carries position,
// rotation (flat ground vs vertical screen ring) and radius; per-instance
// custom data carries RGB + fading alpha. Port of RING_FRAGMENT.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float gain : hint_range(0.0, 2.0) = 1.0;
uniform float tick_density : hint_range(16.0, 96.0) = 64.0;

varying vec2 v_uv;
varying vec4 v_tint;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	v_uv = UV;
	v_tint = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = (v_uv - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	float outer = 1.0 - smoothstep(0.0, 0.045, abs(r - 0.9));
	float inner = (1.0 - smoothstep(0.0, 0.03, abs(r - 0.72))) * 0.6;
	float band = (1.0 - smoothstep(0.0, 0.55, abs(r - 0.82))) * 0.12;

	float lanes = max(tick_density, 16.0);
	float tick = hash21(vec2(floor((ang / 6.2831853 + 0.5) * lanes), 91.0));
	tick = step(0.78, tick) * (1.0 - smoothstep(0.0, 0.025, abs(r - 0.84)));

	float a = (outer + inner + band + tick * 0.6) * v_tint.a * gain;
	if (a < 0.005) {
		discard;
	}
	vec3 col = mix(v_tint.rgb, vec3(1.0), clamp(outer * 0.5 + inner * 0.2, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.95);
}
