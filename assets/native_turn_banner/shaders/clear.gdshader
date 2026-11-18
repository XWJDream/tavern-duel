shader_type canvas_item;
#include "res://shaders/legacy_color_domain.gdshaderinc"
render_mode unshaded,blend_disabled;
uniform vec4 clear_rgba=vec4(0);
void fragment(){COLOR=clear_rgba;}
