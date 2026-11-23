shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform sampler2D transmission_texture : filter_linear, repeat_disable;
uniform sampler2D bounded_color_texture : filter_linear, repeat_disable;
uniform bool legacy_bounded_world = false;

vec3 legacy_world_decode(vec3 value) {
	return mix(value / 12.92, pow((value + vec3(0.055)) / 1.055, vec3(2.4)),
			greaterThan(value, vec3(0.04045)));
}

void fragment() {
	// The X, replacement plate and text all use SrcAlpha / OneMinusSrcAlpha.
	// Their accumulated transmission is scalar. The canvas can blend the
	// premultiplied color directly over the live board and banner particles.
	float transmission = texture(transmission_texture, UV).r;
	vec3 radiance = COLOR.rgb;
	if (legacy_bounded_world) {
		transmission = legacy_world_decode(vec3(transmission)).r;
		radiance = legacy_world_decode(texture(bounded_color_texture, UV).rgb);
	}
	COLOR = vec4(radiance, 1.0 - transmission);
}
