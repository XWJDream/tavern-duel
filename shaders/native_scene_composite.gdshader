shader_type canvas_item;
render_mode blend_premul_alpha;
// All ordinary game draw commands retain their old SrcAlpha/OneMinusSrcAlpha
// result by premultiplying once. The spatial RT is already accumulated RGB;
// its draw command uses alpha=2 as an explicit vertex-stage marker, stripped
// before texturing. This keeps exact existing command order and no extra copy.
varying float source_is_accumulated;
// The desktop underlay is drawn into the arena's numeric HDR target.
uniform bool encode_hdr_underlay = false;
vec3 source_srgb(vec3 linear_rgb) {
 return mix(linear_rgb * 12.92, 1.055 * pow(max(linear_rgb, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055,
  greaterThan(linear_rgb, vec3(0.0031308)));
}
void vertex() {
 source_is_accumulated=COLOR.a>1.5?1.0:0.0;
 if(source_is_accumulated>0.5) COLOR.a=1.0;
}
void fragment() {
 if(source_is_accumulated<0.5) {
  if(encode_hdr_underlay) COLOR.rgb=source_srgb(COLOR.rgb);
  COLOR.rgb*=COLOR.a;
 }
}
