shader_type canvas_item;
// Full-screen hit flash: posterized negative inversion + chromatic aberration
// split. Used for parries and finisher frames. Apply to a full-rect ColorRect
// on top of the scene. `amount` drives both strength and lifetime fade.

uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float invert : hint_range(0.0, 1.0) = 1.0; // 1 = negative inversion, 0 = plain flash
uniform float aberration : hint_range(0.0, 8.0) = 2.0; // chromatic split in pixels
uniform float flash_white : hint_range(0.0, 1.0) = 0.35;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = (uv - vec2(0.5)) * aberration * amount / vec2(textureSize(screen_tex, 0).x);
	// Chromatic split toward the screen center.
	float rr = texture(screen_tex, uv + dir).r;
	float gg = texture(screen_tex, uv).g;
	float bb = texture(screen_tex, uv - dir).b;
	vec3 col = vec3(rr, gg, bb);

	// Posterized negative inversion, scaled by `amount * invert`.
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	float poster = floor(lum * 5.0) / 5.0;
	vec3 neg = vec3(1.0) - poster;
	col = mix(col, neg, clamp(amount * invert, 0.0, 1.0) * step(0.35, poster + 0.001));

	// Additive white flash punch.
	col += vec3(flash_white) * amount;
	COLOR = vec4(col, clamp(amount, 0.0, 1.0));
}
