shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Host-only affine composition. The filtered board is produced by the recovered
// FullScreenFX pass graph, and original result C/T is never blurred/desaturated.
uniform sampler2D _FilteredBackground : filter_linear, repeat_disable;
uniform sampler2D _ResultColor : filter_linear, repeat_disable;
uniform sampler2D _ResultTransmission : filter_linear, repeat_disable;
uniform bool _LegacyBoundedWorld=false;
vec3 legacy_world_decode(vec3 value) {
 return mix(value / 12.92, pow((value + vec3(0.055)) / 1.055, vec3(2.4)), greaterThan(value, vec3(0.04045)));
}
uniform bool _HasResult=false;
void fragment(){
 vec3 background=texture(_FilteredBackground,UV).rgb;
 if(_HasResult){
  vec3 c=texture(_ResultColor,UV).rgb;
  vec3 t=texture(_ResultTransmission,UV).rgb;
  if(_LegacyBoundedWorld){c=legacy_world_decode(c);t=legacy_world_decode(t);}
  background=c+t*background;
 }
 COLOR=vec4(background,1.0);
}
