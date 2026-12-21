shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// Ground impact decal: ink splat + radial cracks on a flat instanced quad
// (transform rotates it onto the floor; custom data = RGB + alpha).
// Port of src/vfx/shaders.ts DECAL_FRAGMENT, no textures.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float gain : hint_range(0.0, 2.0) = 1.0;
uniform float crack_count : hint_range(0.0, 6.0) = 6.0;

varying vec2 v_uv;
varying vec4 v_tint;
varying float v_seed;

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
	v_tint = INSTANCE_CUSTOM;
	// Stable pseudo-seed from the instance position, so two decals at the same
	// point during hitstop are identical without a custom-data channel.
	v_seed = fract(dot(MODEL_MATRIX[3].xyz, vec3(0.1031, 0.1730, 0.0973)));
}

void fragment() {
	vec2 p = (v_uv - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	float n = fbm3(vec2(ang * 1.5 + v_seed * 7.0, r * 3.5 - v_seed * 3.0));
	float splat = 1.0 - smoothstep(0.2, 1.0, r + (n - 0.5) * 0.5);

	float cracks = 0.0;
	int spokes = int(clamp(crack_count, 0.0, 6.0));
	for (int i = 0; i < 6; i++) {
		if (i >= spokes) {
			break;
		}
		float ca = float(i) * 1.0471976 + v_seed * 2.0;
		float da = mod(ang - ca + 3.14159265, 6.2831853) - 3.14159265;
		float len = 0.55 + hash21(vec2(v_seed * 17.0, float(i))) * 0.55;
		float spoke = (1.0 - smoothstep(0.0, 0.045, abs(da))) * smoothstep(0.12, len, r);
		cracks = max(cracks, spoke);
	}

	float halo = (1.0 - smoothstep(0.0, 0.16, abs(r - 0.35))) * 0.1;
	float a = (splat * 0.28 + cracks * 0.45 + halo) * v_tint.a * gain;
	if (a < 0.004) {
		discard;
	}
	vec3 col = mix(vec3(0.02, 0.018, 0.03), v_tint.rgb * 0.55, clamp(cracks * 0.8 + splat * 0.15, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.85);
}
