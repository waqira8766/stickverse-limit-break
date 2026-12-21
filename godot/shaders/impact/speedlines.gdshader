shader_type canvas_item;
// Radial ink speedlines from a focal point, two layers (thick + thin), crisp
// edges. Quality-gated via `layers` uniform (1 or 2). Apply to a full-rect
// ColorRect; pass screen-space focus of the action.

uniform vec2 focus = vec2(0.5, 0.5);
uniform float opacity : hint_range(0.0, 1.0) = 0.0;
uniform float line_count : hint_range(32.0, 128.0) = 72.0;
uniform float inner_radius : hint_range(0.0, 0.4) = 0.18;
uniform int layers : hint_range(1, 2) = 2;
uniform float aspect : hint_range(0.4, 3.0) = 1.0; // viewport aspect (w/h) for round focal falloff

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	vec2 p = UV - focus;
	p.x *= aspect;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float base = floor((ang / 6.2831853 + 0.5) * line_count);

	float line = 0.0;
	for (int l = 0; l < 2; l++) {
		if (l == 1 && layers < 2) {
			break;
		}
		float count = line_count * (l == 0 ? 1.0 : 2.3);
		float id = floor((ang / 6.2831853 + 0.5) * count);
		float seed = hash11(id + float(l) * 17.0);
		if (seed < 0.55) {
			continue; // gaps keep lines inky, not a solid fan
		}
		// Crisp angular line: hard edges, no blur.
		float half_w = (0.5 / count) * (l == 0 ? 0.55 : 0.3);
		float d = abs(fract((ang / 6.2831853 + 0.5) * count) - 0.5);
		float radial = step(inner_radius * (1.0 + float(l) * 0.5), r) * step(r, 1.1);
		line += step(d, half_w) * radial * (l == 0 ? 0.85 : 0.45);
	}
	float fade = smoothstep(1.05, inner_radius + 0.05, r); // fade near focus
	float a = clamp(line * opacity * fade, 0.0, 1.0);
	COLOR = vec4(vec3(1.0), a);
}
