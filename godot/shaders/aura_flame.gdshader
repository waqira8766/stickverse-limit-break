shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Crossed additive flame planes (2 per fighter). Port of src/vfx/shaders.ts
// AURA_FRAGMENT. No texture: procedural fbm tongues, four modes matching the
// base aura / Shiro void / lightning forms / wing shells. Edges and grazing
// angles fade so the quads never read as rectangular cards.

uniform float quality_scale : hint_range(0.0, 1.5) = 1.0;
uniform float intensity : hint_range(0.0, 1.6) = 0.0;
uniform float mode : hint_range(0.0, 3.0) = 0.0;
uniform vec3 color_a : source_color = vec3(1.0, 0.83, 0.30);
uniform vec3 color_b : source_color = vec3(1.0, 0.48, 0.16);
uniform float heat : hint_range(0.0, 1.0) = 0.22;

varying vec2 v_uv;
varying vec3 v_normal_w;
varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(13.1, 7.7);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	v_uv = UV;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal_w = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float h = clamp(v_uv.y, 0.0, 1.0);
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float facing = abs(dot(normalize(v_normal_w), view_dir));
	float rim = pow(1.0 - facing, 1.4);

	// Fade all four quad edges; crossed planes must dissolve into the scene.
	float seam = smoothstep(0.0, 0.28, v_uv.x) * (1.0 - smoothstep(0.72, 1.0, v_uv.x));
	float vertical = 1.0 - smoothstep(0.5, 1.0, h);
	float flame = 0.0;
	float t = TIME;

	if (mode < 0.5) {
		// Solar column: high-contrast tongues with real holes between them.
		float tt = t * (1.2 + h * 1.4);
		float n1 = fbm3(vec2(v_uv.x * 8.0, h * 3.6 - tt * 1.4));
		float n2 = 0.0;
		if (quality_scale > 0.6) {
			n2 = fbm3(vec2(v_uv.x * 16.0 + 3.7, h * 6.5 - tt * 2.3));
		}
		float tongues = smoothstep(0.5, 0.9, n1 * 0.72 + n2 * 0.42 + 0.1 * sin(v_uv.x * 22.0 - tt * 3.0));
		flame = pow(tongues, 1.5) * vertical;
	} else if (mode < 1.5) {
		// Void mantle: thin counter-rotating wisps.
		float tt = t * 0.9;
		float wisp = sin(v_uv.x * 22.0 + h * 14.0 - tt * 2.2 + sin(h * 10.0 + tt) * 2.4);
		wisp = smoothstep(0.62, 1.0, wisp * 0.5 + 0.5);
		float n = fbm3(vec2(v_uv.x * 6.0 + tt * 0.3, h * 2.4 - tt * 0.8));
		flame = wisp * smoothstep(0.48, 0.9, n) * vertical;
	} else if (mode < 2.5) {
		// God-Ki lightning: vertical filaments with stochastic flashes.
		float tt = t * 1.6;
		float n = fbm3(vec2(v_uv.x * 4.0, h * 2.4 - tt));
		float column = fract(v_uv.x * 6.0 + (n - 0.5) * 0.9);
		float filament = pow(1.0 - smoothstep(0.0, 0.42, abs(column - 0.5)), 3.0);
		float flash = smoothstep(0.78, 0.98, fbm3(vec2(v_uv.x * 11.0 + tt, h * 5.0 - tt * 2.4)));
		flame = (filament * 0.7 + flash * 0.5) * (0.45 + 0.55 * vertical);
	} else {
		// Form wing shell: one swept feather fan per plane, rooted near the
		// inner-bottom of the quad; the mirrored twin covers the other side.
		vec2 p = vec2(v_uv.x - 0.18, v_uv.y - 0.16);
		float flap = 0.05 * sin(t * 2.4);
		float ang = atan(p.y - flap, p.x * 1.35);
		float r = length(vec2(p.x * 1.15, p.y * 0.95));
		float feathers = 0.0;
		for (int i = 0; i < 3; i++) {
			float lobe = 0.30 + float(i) * 0.42 + flap * 0.6;
			float rib = 1.0 - smoothstep(0.04, 0.30, abs(ang - lobe));
			float along = smoothstep(0.10, 0.42, r) * (1.0 - smoothstep(0.55, 0.98, r));
			feathers = max(feathers, rib * along * (0.45 + 0.55 * (1.0 - float(i) * 0.18)));
		}
		flame = feathers * smoothstep(0.0, 0.05, p.x);
	}

	// Fade edge-on planes and the silhouette so additive accumulation never
	// becomes a flat slab around the character.
	float plane_fade = smoothstep(0.05, 0.6, facing);
	float alpha = (0.01 + flame * 0.45) * intensity * plane_fade * seam * vertical;
	if (alpha < 0.004) {
		discard;
	}
	vec3 col = mix(color_a, color_b, clamp(flame * 0.7 + h * 0.2, 0.0, 1.0));
	col = mix(col, vec3(1.0), flame * heat);
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.3);
}
