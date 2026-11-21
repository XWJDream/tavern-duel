shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform sampler2D rgb_rt : filter_nearest, repeat_disable;
uniform sampler2D mask_rt : filter_nearest, repeat_disable;
uniform float opacity = 1.0;

vec4 stage_texel(ivec2 xy, ivec2 stage_size, ivec2 mask_size) {
	ivec2 pixel = clamp(xy, ivec2(0), stage_size - ivec2(1));
	ivec2 mask_pixel = pixel - (stage_size - mask_size) / 2;
	float coverage = 0.0;
	if (all(greaterThanEqual(mask_pixel, ivec2(0))) && all(lessThan(mask_pixel, mask_size))) {
		coverage = texelFetch(mask_rt, mask_pixel, 0).r;
	}
	vec3 rgb = texelFetch(rgb_rt, pixel, 0).rgb;
	// Match the RGBA8 merge target before filtering. Extend its edge texels
	// when the sprite's bilinear footprint reaches outside the stage.
	return roundEven(clamp(vec4(rgb, coverage), vec4(0.0), vec4(1.0)) * 255.0) / 255.0;
}

void fragment() {
	ivec2 stage_size = textureSize(rgb_rt, 0);
	ivec2 mask_size = textureSize(mask_rt, 0);
	vec2 sample_pixel = UV * vec2(stage_size) - vec2(0.5);
	ivec2 base = ivec2(floor(sample_pixel));
	vec2 f = fract(sample_pixel);
	vec4 top = mix(stage_texel(base, stage_size, mask_size), stage_texel(base + ivec2(1, 0), stage_size, mask_size), f.x);
	vec4 bottom = mix(stage_texel(base + ivec2(0, 1), stage_size, mask_size), stage_texel(base + ivec2(1, 1), stage_size, mask_size), f.x);
	COLOR = mix(top, bottom, f.y) * opacity;
}
