// Halftone manga panel — jojo theme floating set-dressing panels.
// Procedural port of the baked halftonePanelTexture from
// src/arenas/themes/textures.ts (onepiece/naruto/jojo texture family).
//
// Contract:
// - Draw on a vertical QuadMesh; UV spans 0..1 over the panel.
// - Unshaded both-sides: panels are lit ambience, not surfaces.
// - Per-panel look comes from unique ShaderMaterials (tint / dot angle /
//   dot size randomized by ArenaFx.build_panels with the seeded Rng).
// - Static by design (no time uniform): panels bob via node transform.

shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec3 tint : source_color = vec3(1.0, 0.95, 0.88);
uniform vec3 ink_shadow : source_color = vec3(0.16, 0.06, 0.23);
uniform vec3 ink_highlight : source_color = vec3(0.85, 0.35, 0.72);
uniform vec3 paper_color : source_color = vec3(0.98, 0.95, 0.90);
uniform vec2 panel_size = vec2(2.7, 3.4); // metres, for round dots + frame
uniform float dot_size : hint_range(0.02, 0.5) = 0.10;
uniform float dot_angle : hint_range(-90.0, 90.0) = 15.0;
uniform int poster_levels : hint_range(2, 8) = 3;
uniform float frame_width : hint_range(0.0, 0.3) = 0.06;

void fragment() {
	// Metre-space UV so dots stay round regardless of panel aspect.
	vec2 p = UV * panel_size;

	// Rotated halftone grid.
	float ang = radians(dot_angle);
	vec2 rp = mat2(vec2(cos(ang), -sin(ang)), vec2(sin(ang), cos(ang))) * p;
	vec2 cell_uv = rp / dot_size;
	vec2 cell = floor(cell_uv);
	vec2 in_cell = fract(cell_uv);
	float d = length(in_cell - vec2(0.5));

	// Posterized luminance of the panel tint drives the tone level.
	float lum = clamp(dot(tint, vec3(0.299, 0.587, 0.114)), 0.0, 1.0);
	float levels = float(poster_levels);
	float tone = floor(lum * levels) / levels; // 0 = darkest, 1 = lightest

	// Two-tone mapping: dark bands use shadow ink with grown dots, light
	// bands keep small highlight-ink dots over paper.
	float coverage = 1.0 - tone;
	float radius = sqrt(coverage) * 0.5; // area-preserving dot growth
	vec3 ink = mix(ink_shadow, ink_highlight, smoothstep(0.34, 0.66, tone));
	vec3 paper = mix(paper_color, tint, 0.18);

	// Analytic dot + smooth edge (no texture filtering needed).
	float aa = max(fwidth(d) * 1.5, 0.008);
	float dot_mask = smoothstep(radius + aa, radius - aa, d);
	vec3 col = mix(paper, ink, dot_mask);

	// Solid ink frame around the panel edge (0 width = disabled).
	float edge = min(min(p.x, panel_size.x - p.x), min(p.y, panel_size.y - p.y));
	float frame = 1.0 - smoothstep(frame_width - aa, frame_width + aa, edge);
	col = mix(col, ink_shadow, frame * step(0.001, frame_width));

	ALBEDO = col;
	ALPHA = 1.0;
}
