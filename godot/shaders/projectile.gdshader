shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// One procedural quad per live projectile (solar spear / void orb). Port of
// src/vfx/shaders.ts PROJECTILE_FRAGMENT. Blend stays BLEND_MIX so the void's
// dark core works; the solar mode pre-multiplies towards white for the hot
// additive read without a second shader.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform vec3 color : source_color = vec3(1.0, 0.83, 0.30);
uniform float time = 0.0;
uniform float alpha : hint_range(0.0, 1.0) = 1.0;
uniform float mode : hint_range(0.0, 1.0) = 0.0;
uniform float glow : hint_range(0.0, 2.0) = 1.0;

varying vec2 v_uv;

void vertex() {
	v_uv = UV;
}

void fragment() {
	vec2 p = (v_uv - 0.5) * 2.0;
	float a = 0.0;
	vec3 col = color;

	if (mode < 0.5) {
		// Solar lance: spear head, white core and a flickering tail.
		float head = 1.0 - smoothstep(0.0, 0.52, length(vec2(p.x - 0.18, p.y * 2.3)));
		float core = (1.0 - smoothstep(0.0, 0.18, abs(p.y))) * smoothstep(-0.9, 0.2, p.x);
		float tail = (1.0 - smoothstep(0.0, 0.34, abs(p.y))) * smoothstep(-1.0, 0.0, p.x);
		tail *= 0.55 + 0.45 * sin(p.x * 18.0 - time * 24.0);
		a = (head * 0.85 + core * 0.55 + tail * 0.32) * alpha * glow;
		col = mix(color, vec3(1.0), head * 0.55 + core * 0.35);
	} else {
		// Void pulse: dark core held by a bright seam.
		float d = length(p);
		float orb = 1.0 - smoothstep(0.35, 0.72, d);
		float rim = (1.0 - smoothstep(0.0, 0.075, abs(d - 0.68))) * glow;
		float ring_d = abs(d - (0.9 + 0.05 * sin(time * 5.0)));
		float ring = 1.0 - smoothstep(0.0, 0.06, ring_d);
		a = (orb * 0.55 + rim * 0.8 + ring * 0.45) * alpha;
		col = mix(vec3(0.01, 0.005, 0.03), color, clamp(rim * 0.75 + ring * 0.55, 0.0, 1.0));
	}

	if (a < 0.004) {
		discard;
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
