shader_type canvas_item;
#include "res://shaders/legacy_color_domain.gdshaderinc"
render_mode unshaded,blend_disabled;
// SOURCE_TEXT_SHADOW: original Hidden/TextShadow, OSX globalgamemanagers.assets PathID44.
// Original DstColor / OneMinusSrcAlpha replay against pre-shadow RGB and alpha.
uniform sampler2D destination_texture:filter_nearest,repeat_disable;
uniform sampler2D stage_before_text:hint_screen_texture,filter_nearest,repeat_disable;
uniform bool use_stage_backbuffer=false;
uniform vec2 shadow_offset;
uniform vec4 shadow_color LEGACY_COLOR_VALUE =vec4(.1,.1,.1,.627451);
void fragment(){
 float s=texture(TEXTURE,UV+shadow_offset).a+texture(TEXTURE,UV-shadow_offset).a;
 s+=texture(TEXTURE,UV+vec2(shadow_offset.x,-shadow_offset.y)).a+texture(TEXTURE,UV+vec2(-shadow_offset.x,shadow_offset.y)).a;
 s+=texture(TEXTURE,UV+vec2(shadow_offset.x,0)).a+texture(TEXTURE,UV-vec2(shadow_offset.x,0)).a;
 s+=texture(TEXTURE,UV+vec2(0,shadow_offset.y)).a+texture(TEXTURE,UV-vec2(0,shadow_offset.y)).a;
 s*=.125;
 vec3 source_rgb=s*shadow_color.rgb*shadow_color.a;
 float source_alpha=s*s*shadow_color.a;
 vec4 dst=use_stage_backbuffer?texture(stage_before_text,SCREEN_UV):texture(destination_texture,SCREEN_UV);
 COLOR=vec4(dst.rgb*(source_rgb+vec3(1.0-source_alpha)),dst.a);
}
