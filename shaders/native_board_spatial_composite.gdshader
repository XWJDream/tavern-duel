shader_type canvas_item;
render_mode blend_premul_alpha;

uniform sampler2D transmission_texture : filter_linear, repeat_disable;
uniform sampler2D board_texture : filter_linear, repeat_disable;
varying float source_is_accumulated;

void vertex() {
	source_is_accumulated = COLOR.a > 1.5 ? 1.0 : 0.0;
	if (source_is_accumulated > 0.5) {
		COLOR.a = 1.0;
	}
}

void fragment() {
	if (source_is_accumulated > 0.5) {
		vec3 transmission = texture(transmission_texture, UV).rgb;
		vec3 board = texture(board_texture, UV).rgb;
		COLOR = vec4(COLOR.rgb + transmission * board, 1.0);
	} else {
		COLOR.rgb *= COLOR.a;
	}
}
