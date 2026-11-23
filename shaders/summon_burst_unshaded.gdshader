shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform sampler2D albedo_map : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
#include "res://shaders/summon_burst.gdshaderinc"

void vertex() {
	summon_vertex(VERTEX_ID, INV_VIEW_MATRIX, VERTEX, UV, COLOR);
}

void fragment() {
	vec4 source = texture(albedo_map, UV) * albedo_tint;
	ALBEDO = source.rgb;
	ALPHA = source.a;
}
