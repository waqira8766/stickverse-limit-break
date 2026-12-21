shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;
// Inverted-hull ink outline. Attach to a duplicated fighter mesh (W6 owns the
// duplicate); the normal expansion keeps the stroke even on the cel materials.
// Form auras push `aura_energy` so transformed fighters get a coloured contour.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float outline_width : hint_range(0.0, 0.05) = 0.012;
uniform vec3 outline_color : source_color = vec3(0.035, 0.03, 0.055);
uniform float outline_energy : hint_range(0.0, 3.0) = 1.0;
uniform vec3 aura_color : source_color = vec3(0.0);
uniform float aura_energy : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	// Model-space expansion: uniform with the rig scale, and GL Compatibility
	// safe (no inverse-transpose needed for the thin hull).
	VERTEX += NORMAL * outline_width * max(quality_scale, 0.15);
}

void fragment() {
	ALBEDO = mix(outline_color, aura_color, clamp(aura_energy, 0.0, 1.0) * 0.85) * outline_energy;
}
