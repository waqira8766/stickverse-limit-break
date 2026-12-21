shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Pooled GPUParticles quad (sparks / embers). Extra helper shader beyond the
// brief because Godot's particle draw passes still need an emissive shape:
// COLOR is the per-particle colour produced by ParticleProcessMaterial.
// mode 0 = elongated hot spark with white core, mode 1 = round ember mote.
// Billboard is applied in vertex: Godot 4 spatial shaders have no `billboard`
// render mode (that is a BaseMaterial3D property).

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float mode : hint_range(0.0, 1.0) = 0.0;
uniform float brightness : hint_range(0.0, 3.0) = 1.0;

varying vec2 v_uv;
varying vec4 v_color;
varying float v_seed;

void vertex() {
	v_uv = UV;
	v_color = COLOR;
	// GPUParticles expose no RANDOM built-in on the draw pass; derive a stable
	// per-particle seed from the particle's model-space origin.
	v_seed = fract(dot(MODEL_MATRIX[3].xyz, vec3(12.9898, 78.233, 37.719)));
	// Screen-aligned billboard that keeps the particle's scale/translation.
	mat4 mv = MODELVIEW_MATRIX;
	mv[0] = vec4(length(mv[0].xyz), 0.0, 0.0, 0.0);
	mv[1] = vec4(0.0, length(mv[1].xyz), 0.0, 0.0);
	mv[2] = vec4(0.0, 0.0, length(mv[2].xyz), 0.0);
	MODELVIEW_MATRIX = mv;
}

void fragment() {
	vec2 p = v_uv - 0.5;
	float across = abs(p.x) * 2.0;
	float along = abs(p.y) * 2.0;
	float alpha = 0.0;
	vec3 col = v_color.rgb;

	if (mode < 0.5) {
		float body = 1.0 - smoothstep(0.05, 1.0, length(vec2(across * 1.65, along * 0.85)));
		float core = 1.0 - smoothstep(0.0, 0.55, length(vec2(across * 3.0, along * 1.15)));
		float flicker = 0.82 + 0.18 * sin(v_seed * 43.0);
		alpha = (body * 0.6 + core * 0.9) * v_color.a * flicker;
		col = mix(v_color.rgb, vec3(1.0), core * 0.72);
	} else {
		float d = length(v_uv - 0.5) * 2.0;
		float glow = 1.0 - smoothstep(0.0, 1.0, d);
		float core = 1.0 - smoothstep(0.0, 0.42, d);
		float flicker = 0.65 + 0.35 * sin(v_seed * 61.0);
		alpha = (glow * 0.42 + core * 0.72) * v_color.a * flicker;
		col = mix(v_color.rgb, vec3(1.0), core * 0.5);
	}

	if (alpha < 0.005) {
		discard;
	}
	ALBEDO = col * brightness;
	ALPHA = clamp(alpha * clamp(quality_scale, 0.3, 1.0) * brightness, 0.0, 1.0);
}
