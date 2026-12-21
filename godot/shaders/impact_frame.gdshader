shader_type canvas_item;
render_mode blend_mix, unshaded;
// Posterised negative / white-hot impact frame and local lens glow. This is
// the one screen-sampling pass: ScreenFx puts a BackBufferCopy before this
// quad and keeps it hidden except during frames, so idle cost is zero.
// `screen_mix` may be set to 0 by tooling that cannot read the back buffer;
// the fallback is a stylised ink frame built only from the radial mask.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float invert : hint_range(0.0, 1.0) = 0.0;
uniform float screen_mix : hint_range(0.0, 1.0) = 1.0;
uniform float posterize : hint_range(2.0, 16.0) = 6.0;
uniform vec3 tint : source_color = vec3(1.0, 0.97, 0.9);
uniform vec3 ink : source_color = vec3(0.02, 0.018, 0.035);
uniform vec4 impact0 = vec4(0.5, 0.5, 0.0, 0.2);
uniform vec4 impact1 = vec4(0.5, 0.5, 0.0, 0.2);
uniform vec4 impact2 = vec4(0.5, 0.5, 0.0, 0.2);
uniform vec4 impact3 = vec4(0.5, 0.5, 0.0, 0.2);
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

vec3 posterized_negative(vec3 c) {
	vec3 neg = vec3(1.0) - c;
	float inv_luma = dot(neg, vec3(0.299, 0.587, 0.114));
	neg = mix(neg, vec3(step(0.5, inv_luma)), 0.32);
	float steps = max(posterize, 2.0);
	return floor(neg * steps + 0.5) / steps;
}

float lens_ring(vec2 uv, vec4 imp) {
	if (imp.z <= 0.0001) {
		return 0.0;
	}
	float d = length(uv - imp.xy);
	float q = (d - imp.w * 0.62) / max(imp.w * 0.26, 0.001);
	return exp(-q * q) * imp.z;
}

void fragment() {
	vec4 src = vec4(0.0);
	if (screen_mix > 0.5) {
		src = texture(screen_tex, SCREEN_UV);
	}
	vec3 base = mix(vec3(0.06, 0.055, 0.08), src.rgb, screen_mix);
	float luma = dot(base, vec3(0.299, 0.587, 0.114));

	vec3 hot = mix(vec3(1.0), tint, 0.22) * (0.85 + 0.15 * smoothstep(0.0, 0.6, luma));
	vec3 neg = posterized_negative(base);
	vec3 frame = mix(hot, neg, clamp(invert, 0.0, 1.0));

	// Nested ink outline during an impact frame: keeps the negative from
	// looking like a photographic filter.
	if (invert > 0.01) {
		vec2 p = (SCREEN_UV - 0.5) * 2.0;
		float border = smoothstep(0.72, 0.98, abs(p.x)) + smoothstep(0.72, 0.98, abs(p.y));
		frame = mix(frame, ink, clamp(border, 0.0, 1.0) * 0.55 * invert);
	}

	float glow = lens_ring(SCREEN_UV, impact0) + lens_ring(SCREEN_UV, impact1);
	glow += lens_ring(SCREEN_UV, impact2) + lens_ring(SCREEN_UV, impact3);
	frame = mix(frame, tint, clamp(glow, 0.0, 1.0) * 0.45);

	vec3 col = mix(base, frame, clamp(strength, 0.0, 1.0));
	COLOR = vec4(col, 1.0);
}
