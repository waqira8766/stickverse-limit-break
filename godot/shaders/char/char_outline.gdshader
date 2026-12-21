shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, depth_draw_opaque;
// Inverted-hull ink outline for the fighter rigs (char/ ownership).
//
// The mesh is drawn with front faces culled, so only the expanded backfaces
// remain visible around the silhouette. Expansion happens along the view-space
// normal and is scaled by camera distance, which keeps the stroke a consistent
// on-screen width as the fighter moves towards or away from the camera
// (no viewport uniform and no screen-texture reads -> GL Compatibility safe).
//
// W6 attaches this to a duplicated MeshInstance3D via ToonMaterial.attach().
// The game drives flash_amount / dissolve on BOTH body and outline materials
// so the whole fighter flashes and dissolves as one piece.

group_uniforms outline;
uniform vec3 outline_color : source_color = vec3(0.045, 0.035, 0.07);
// World-units of extrusion at 1 m camera distance; scaled by view depth so
// pixel width stays roughly constant with distance.
uniform float outline_width : hint_range(0.0, 0.2) = 0.012;
// Per-object multiplier (bulk/scale compensation, emphasis on bosses).
uniform float width_scale : hint_range(0.0, 4.0) = 1.0;
// Distance fade: shrink the hull past this depth so far fighters lose the
// stroke instead of growing thin noisy lines.
uniform float fade_start : hint_range(1.0, 100.0) = 18.0;
uniform float fade_end : hint_range(1.0, 120.0) = 34.0;
uniform float outline_energy : hint_range(0.0, 2.0) = 1.0;

group_uniforms game;
uniform vec3 flash_color : source_color = vec3(1.0, 0.32, 0.26);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
uniform float dissolve_scale : hint_range(0.5, 32.0) = 6.0;
uniform vec3 dissolve_edge_color : source_color = vec3(0.55, 0.75, 1.0);
uniform float dissolve_edge_width : hint_range(0.0, 0.25) = 0.06;

varying vec3 v_view_pos;

float _hash13(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453123);
}

float _value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = _hash13(i);
	float n100 = _hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = _hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = _hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = _hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = _hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = _hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = _hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
		f.z);
}

void vertex() {
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 n_view = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Extrude in view space by depth * width: perspective divides by depth,
	// so the on-screen stroke width stays constant regardless of distance.
	float dist = max(-view_pos.z, 0.05);
	float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	float width = outline_width * width_scale * dist * fade;
	// Guard against degenerate normals (non-uniform node scales) by falling
	// back to a tiny depth-only push so the hull never inverts.
	float push = max(width, 0.0005);
	view_pos.xyz += n_view * push;
	VERTEX = (inverse(MODELVIEW_MATRIX) * view_pos).xyz;
	v_view_pos = view_pos.xyz;
}

void fragment() {
	vec3 col = outline_color * outline_energy;

	if (dissolve > 0.0) {
		float dn = _value_noise(v_view_pos * dissolve_scale);
		if (dn < dissolve) {
			discard;
		}
		float band = 1.0 - smoothstep(dissolve, dissolve + dissolve_edge_width, dn);
		col = mix(col, dissolve_edge_color, band * 0.9);
	}

	col = mix(col, flash_color, clamp(flash_amount, 0.0, 1.0));
	ALBEDO = col;
}
