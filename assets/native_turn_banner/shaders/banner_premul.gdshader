shader_type canvas_item;
#include "res://shaders/legacy_color_domain.gdshaderinc"
render_mode unshaded,blend_premul_alpha;
uniform float opacity=1.0;
void fragment(){COLOR=texture(TEXTURE,UV)*opacity;}
