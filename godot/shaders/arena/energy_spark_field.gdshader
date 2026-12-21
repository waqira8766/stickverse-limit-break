// Energy spark field — procedural rising embers/lantern sparks.
// Port of the dragonball builder's rising spark points
// (src/arenas/themes/builders/dragonball.ts) to a GPU field.
//
// Mesh contract (built by ArenaFx.build_sparks):
// - A quad grid where each quad owns 4 UNIQUE vertices (no vertex sharing
//   across quads). UV spans 0..1 over the whole grid, so
//   floor(UV * density) is the cell id and fract(UV * density) is the
//   cell-local corner. No instancing, no particles — GL Compatibility safe.
// - The vertex shader repositions every quad into one rising spark, so the
//   CPU uploads nothing per frame.
//
// Render: additive, depth-write off, both cull sides (thin glowing quads).

shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform float time : hint_range(0.0, 3600.0) = 0.0;
uniform vec3 color : source_color = vec3(1.0, 0.81, 0.36);
uniform float rise_speed : hint_range(0.01, 4.0) = 0.14;
uniform vec2 density = vec2(9.0, 5.0); // spark columns x rows in the grid
uniform float ember_size : hint_range(0.02, 1.0) = 0.09;
uniform vec2 field_size = vec2(34.0, 14.0); // world metres the grid covers (x, z)
uniform float rise_height : hint_range(0.5, 30.0) = 7.5;
uniform float sway : hint_range(0.0, 1.0) = 0.22;

varying vec2 v_local; // cell-local corner, 0..1
varying float v_rise; // 0..1 position in the spark's rise cycle
varying float v_tint; // per-spark brightness variation

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	vec2 cell = floor(UV * density);
	vec2 local = fract(UV * density);

	float phase = hash12(cell);
	float size_var = 0.6 + 0.8 * hash12(cell + vec2(7.7, 3.1));
	v_tint = 0.7 + 0.6 * hash12(cell + vec2(1.3, 9.2));
	// Each spark loops on its own speed so the field never pulses in sync.
	float rise = fract(time * rise_speed * (0.75 + 0.5 * hash12(cell + vec2(4.4, 2.2))) + phase);
	v_rise = rise;

	// Cell centre mapped onto the world field (x spread + depth z), plus a
	// jittered sway so rising embers wobble on their tracks.
	vec2 base = ((cell + 0.5) / density - 0.5) * field_size;
	base.x += sin(time * 1.6 + phase * 40.0) * sway;
	base.y += cos(time * 1.2 + phase * 30.0) * sway * 0.6;

	// Camera-facing quad: local.x spans world X, local.y spans world Y.
	vec3 local_pos = vec3(
		base.x + (local.x - 0.5) * ember_size * size_var,
		rise * rise_height + (local.y - 0.5) * ember_size * size_var,
		base.y
	);
	v_local = local;
	// Explicit model-view override: writes to VERTEX are view-space.
	VERTEX = (MODELVIEW_MATRIX * vec4(local_pos, 1.0)).xyz;
}

void fragment() {
	// Soft round ember: bright core, quick falloff, fades near the ground
	// and near the top of the rise so sparks appear/disappear gently.
	float d = length(v_local - vec2(0.5));
	float core = smoothstep(0.5, 0.08, d);
	float fade = smoothstep(0.0, 0.12, v_rise) * (1.0 - smoothstep(0.65, 1.0, v_rise));
	float hot = smoothstep(0.35, 0.0, d); // white-hot centre

	vec3 col = mix(color, vec3(1.0), hot * 0.45);
	ALBEDO = col * v_tint;
	ALPHA = core * fade;
}
