shader_type canvas_item;
#include "res://shaders/legacy_color_domain.gdshaderinc"
render_mode unshaded, blend_mul;

uniform vec2 shadow_offset;
uniform vec4 shadow_color LEGACY_COLOR_VALUE = vec4(.1, .1, .1, .627451);

void fragment() {
	float s = texture(TEXTURE, UV + shadow_offset).a + texture(TEXTURE, UV - shadow_offset).a;
	s += texture(TEXTURE, UV + vec2(shadow_offset.x, -shadow_offset.y)).a + texture(TEXTURE, UV + vec2(-shadow_offset.x, shadow_offset.y)).a;
	s += texture(TEXTURE, UV + vec2(shadow_offset.x, 0)).a + texture(TEXTURE, UV - vec2(shadow_offset.x, 0)).a;
	s += texture(TEXTURE, UV + vec2(0, shadow_offset.y)).a + texture(TEXTURE, UV - vec2(0, shadow_offset.y)).a;
	s *= .125;
	vec3 source_rgb = s * shadow_color.rgb * shadow_color.a;
	float source_alpha = s * s * shadow_color.a;
	// DstColor / OneMinusSrcAlpha factors into a single destination multiplier.
	// Alpha 1 multiplies the destination alpha by one.
	COLOR = vec4(source_rgb + vec3(1.0 - source_alpha), 1.0);
}
