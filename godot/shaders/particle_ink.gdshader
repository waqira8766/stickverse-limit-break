shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// Pooled ink smoke quad (normal blend). Extra helper shader beyond the brief:
// one procedural value-noise blot with the fighter's energy colour on the rim.
// Port of src/vfx/shaders.ts INK_FRAGMENT. Billboard in vertex (no spatial
// `billboard` render mode in Godot 4).

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float brightness : hint_range(0.0, 2.0) = 1.0;
uniform float softness : hint_range(0.0, 1.0) = 0.55;

varying vec2 v_uv;
varying vec4 v_color;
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
	v_color = COLOR;
	v_seed = fract(dot(MODEL_MATRIX[3].xyz, vec3(12.9898, 78.233, 37.719)));
	mat4 mv = MODELVIEW_MATRIX;
	mv[0] = vec4(length(mv[0].xyz), 0.0, 0.0, 0.0);
	mv[1] = vec4(0.0, length(mv[1].xyz), 0.0, 0.0);
	mv[2] = vec4(0.0, 0.0, length(mv[2].xyz), 0.0);
	MODELVIEW_MATRIX = mv;
}

void fragment() {
	vec2 p = v_uv - 0.5;
	float d = length(p) * 2.0;
	float n = fbm3(v_uv * 3.4 + v_seed * 13.0);
	float n2 = 0.0;
	if (quality_scale > 0.5) {
		n2 = fbm3(v_uv * 7.5 - v_seed * 7.0 + vec2(4.7));
	}
	float shape = 1.0 - smoothstep(0.1, 1.0, d + (n - 0.5) * softness + (n2 - 0.5) * 0.2);
	float a = shape * v_color.a * 0.7 * brightness;
	if (a < 0.006) {
		discard;
	}
	vec3 rim = v_color.rgb * (0.3 + 0.7 * smoothstep(0.35, 0.95, d));
	vec3 col = mix(vec3(0.035, 0.028, 0.05), rim, smoothstep(0.2, 0.8, n));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.85);
}
