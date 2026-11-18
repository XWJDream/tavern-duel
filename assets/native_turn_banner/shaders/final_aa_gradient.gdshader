shader_type canvas_item;
#include "res://shaders/legacy_color_domain.gdshaderinc"
render_mode unshaded,blend_mix;
uniform sampler2D legacy_text_texture : filter_linear, repeat_disable;
uniform float source_color_alpha=1.0;
uniform vec2 aa_offset;
uniform float aa_edge=0.5;
uniform vec4 upper_color LEGACY_COLOR_VALUE =vec4(1);
uniform vec4 lower_color LEGACY_COLOR_VALUE =vec4(1);
void fragment(){
 vec4 center=texture(legacy_text_texture,UV);
 float alpha=texture(legacy_text_texture,UV+aa_offset).a+texture(legacy_text_texture,UV-aa_offset).a;
 alpha+=texture(legacy_text_texture,UV+vec2(aa_offset.x,-aa_offset.y)).a+texture(legacy_text_texture,UV+vec2(-aa_offset.x,aa_offset.y)).a;
 vec4 tint=mix(upper_color,lower_color,UV.y);
 COLOR=vec4(center.rgb,alpha*aa_edge*source_color_alpha)*tint;
 // GL's normalized framebuffer clamps source alpha before blending. HDR2D
 // otherwise extrapolates the destination when the four taps sum above one.
 COLOR.a=LEGACY_COVERAGE(COLOR.a);
}
