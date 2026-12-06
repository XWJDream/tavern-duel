shader_type canvas_item;
render_mode unshaded, blend_add;

float soft_glow(vec2 point, vec2 center, vec2 spread) {
	vec2 offset = (point - center) / spread;
	return exp(-dot(offset, offset) * 3.0);
}

void fragment() {
	vec2 p = UV;
	float flicker = 0.72 + 0.16 * sin(TIME * 4.7) + 0.11 * sin(TIME * 8.1);
	float glow = soft_glow(p, vec2(0.79, 0.68), vec2(0.65, 0.48)) * flicker * 0.26;
	float flame = 0.0;
	float rise = clamp((0.77 - p.y) / 0.45, 0.0, 1.0);
	for (int i = 0; i < 3; i++) {
		float f = float(i);
		float center = 0.65 + f * 0.095 + sin(TIME * (4.6 + f) + rise * 5.0 + f) * 0.045 * rise;
		float width = mix(0.09, 0.026, rise);
		float height = 0.33 + 0.12 * sin(TIME * (3.6 + f) + f * 2.3);
		float shape = max(0.0, 1.0 - abs(p.x - center) / width);
		flame += pow(shape, 1.5) * smoothstep(0.0, 0.1, rise) * (1.0 - smoothstep(height, height + 0.26, rise)) * 0.31;
	}
	float embers = 0.0;
	for (int i = 0; i < 3; i++) {
		float f = float(i);
		float age = fract(TIME * (0.23 + f * 0.025) + f * 0.36);
		vec2 ember = vec2(0.69 + f * 0.065 - age * 0.22 + sin(age * 7.0 + f) * 0.06, 0.70 - age * 0.59);
		embers += soft_glow(p, ember, vec2(0.014, 0.014)) * sin(age * 3.14159) * 0.64;
	}
	float edge = smoothstep(0.0, 0.16, p.x) * (1.0 - smoothstep(0.85, 1.0, p.x));
	edge *= smoothstep(0.0, 0.13, p.y) * (1.0 - smoothstep(0.85, 1.0, p.y));
	COLOR = vec4(1.0, 0.37 + flame * 0.5 + embers * 0.4, 0.06 + embers * 0.25, (glow + flame + embers) * edge);
}
