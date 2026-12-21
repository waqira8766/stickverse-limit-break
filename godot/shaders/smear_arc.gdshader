shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Anime smear arc. One instanced quad carries position/rotation/radius in its
// transform. Per-instance COLOR = RGB + alpha, INSTANCE_CUSTOM = (span,
// thickness, seed, 0) so a burst never allocates a material. Port of
// SMEAR_FRAGMENT from src/vfx/shaders.ts.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float gain : hint_range(0.0, 2.0) = 1.0;

varying vec2 v_uv;
varying vec4 v_tint;
varying vec4 v_shape;

void vertex() {
	v_uv = UV;
	v_tint = COLOR;
	v_shape = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = (v_uv - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	if (ang < 0.0) {
		ang += 6.2831853;
	}
	float span = clamp(v_shape.x, 0.1, 3.15);
	float thickness = clamp(v_shape.y, 0.01, 0.4);

	float in_arc = step(0.0, ang) * step(ang, span);
	float edge = smoothstep(0.0, 0.18, ang) * (1.0 - smoothstep(max(span - 0.28, 0.0), span, ang));
	float band = 1.0 - smoothstep(0.0, thickness, abs(r - 0.55));
	float sharp = (1.0 - smoothstep(0.0, 0.025, abs(r - 0.64))) * 0.5;

	float a = (band + sharp) * in_arc * edge * v_tint.a * 0.9 * gain;
	if (a < 0.005) {
		discard;
	}
	ALBEDO = mix(v_tint.rgb, vec3(1.0), clamp(band * 0.35, 0.0, 1.0));
	ALPHA = clamp(a, 0.0, 0.95);
}
