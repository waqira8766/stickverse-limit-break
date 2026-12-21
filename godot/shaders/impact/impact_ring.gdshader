shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Expanding ring shockwave on a unit quad. The pooled MeshInstance3D sets
// `color`, `life` (1 -> 0) and `ring_radius` (grows over ~0.35 s) per frame;
// the script orients the quad flat (ground xz) or camera-facing (vertical).
// mode: 0 = ground (keep world transform, flat), 1 = vertical (billboard).

uniform vec3 color : source_color = vec3(1.0, 0.9, 0.7);
uniform float life : hint_range(0.0, 1.0) = 1.0;
uniform float ring_radius : hint_range(0.0, 1.2) = 0.5;
uniform float ring_speed : hint_range(0.5, 6.0) = 2.5; // documented; growth is script-driven so determinism holds
uniform float thickness : hint_range(0.02, 0.25) = 0.08;
uniform int mode : hint_range(0, 1) = 1;

void vertex() {
	if (mode == 0) {
		// Ground mode: keep the script's world transform (quad lies on xz).
		MODELVIEW_MATRIX = VIEW_MATRIX * MODEL_MATRIX;
	} else {
		// Vertical mode: billboard toward camera.
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	}
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	// Hard leading edge...
	float edge = 1.0 - smoothstep(0.0, thickness, abs(r - ring_radius * 0.92));
	// ...with a fading trail behind it toward the center.
	float trail = smoothstep(ring_radius * 0.15, ring_radius * 0.92, r) * 0.5;
	float a = (edge + trail * (1.0 - ring_radius * 0.35)) * life;
	if (a < 0.004) {
		discard;
	}
	ALBEDO = mix(color, vec3(1.2), edge * 0.6);
	ALPHA = clamp(a, 0.0, 0.95);
}
