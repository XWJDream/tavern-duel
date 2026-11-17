shader_type canvas_item;
render_mode unshaded, blend_disabled;

void fragment() {
	// The affine compositor samples board RGB independently of board alpha.
	COLOR = vec4(texture(TEXTURE, UV).rgb, 1.0);
}
