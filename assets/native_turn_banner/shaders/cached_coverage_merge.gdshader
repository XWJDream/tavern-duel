shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D rgb_rt : filter_nearest, repeat_disable;
uniform sampler2D mask_rt : filter_nearest, repeat_disable;

void fragment() {
	ivec2 stage_size = textureSize(rgb_rt, 0);
	ivec2 mask_size = textureSize(mask_rt, 0);
	// The centered mask keeps the same pixel density as the full color target.
	ivec2 pixel = ivec2(UV * vec2(stage_size)) - (stage_size - mask_size) / 2;
	float coverage = 0.0;
	if (all(greaterThanEqual(pixel, ivec2(0))) && all(lessThan(pixel, mask_size))) {
		coverage = texelFetch(mask_rt, pixel, 0).r;
	}
	COLOR = vec4(texture(rgb_rt, UV).rgb, coverage);
}
