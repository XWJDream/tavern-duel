shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha, fog_disabled;
// Mobile-only display of an already composed LDR card cache in the encoded
// spatial target. StandardMaterial3D would decode this texture a second time.
uniform sampler2D card_texture : filter_linear_mipmap, repeat_enable;
void fragment() {
 vec4 card = texture(card_texture, UV);
 ALBEDO = card.rgb;
 ALPHA = card.a;
}
