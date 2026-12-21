shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// Instanced bone-box silhouette. One MultiMesh of BoxMesh segments; custom
// data = energy RGB + per-instance fade alpha (written by afterimages.gd).
// Port of AFTERIMAGE_VERTEX/FRAGMENT, with the fade moved CPU-side so the
// MultiMesh needs no birth/life buffers.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float alpha_gain : hint_range(0.0, 1.0) = 0.38;
uniform float y_gradient : hint_range(0.0, 1.0) = 0.55;

varying vec4 v_tint;
varying float v_local_y;

void vertex() {
	v_tint = INSTANCE_CUSTOM;
	v_local_y = VERTEX.y;
}

void fragment() {
	if (v_tint.a < 0.004) {
		discard;
	}
	vec3 col = mix(v_tint.rgb * (1.0 - y_gradient), v_tint.rgb, smoothstep(-0.5, 0.5, v_local_y));
	ALBEDO = col;
	ALPHA = v_tint.a * alpha_gain;
}
