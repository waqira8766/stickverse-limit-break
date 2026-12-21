shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Radial streak shards + hot central flash on a billboard quad.
// The pooled MeshInstance3D sets `color` and `life` (1 -> 0) per frame.

uniform vec3 color : source_color = vec3(1.0, 0.85, 0.5);
uniform float life : hint_range(0.0, 1.0) = 1.0;
uniform float heat : hint_range(0.0, 1.0) = 1.0; // 0 = cool ember, 1 = white-hot

void vertex() {
	// Camera-facing billboard, keeping the quad's world position.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	// Hot core: tight gaussian falloff.
	float core = exp(-r * r * 18.0);
	// Mid flare.
	float flare = smoothstep(0.9, 0.2, r) * 0.25;
	// Streak shards: 6 spokes, sharp along the spoke, soft across.
	float a6 = abs(fract(ang / 6.2831853 * 3.0 + 0.5) - 0.5) * 2.0;
	float streak = pow(max(0.0, 1.0 - a6 * 1.4), 2.0) * smoothstep(0.95, 0.15, r);

	float a = (core + flare * (0.4 + 0.6 * heat) + streak) * life;
	vec3 col = mix(color, vec3(1.0), clamp(core * (0.4 + 0.6 * heat), 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
