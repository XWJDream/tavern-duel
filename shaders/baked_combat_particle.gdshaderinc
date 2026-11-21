uniform sampler2D baked_particle_frames : filter_nearest, repeat_disable;
uniform bool baked_particle_stretched = false;
uniform float baked_particle_max_size = 0.5;
instance uniform int baked_particle_frame = 0;

// A quad's four texels store its local center, view-plane axes (or stretch
// direction and dimensions), vertex color, and atlas origin and extent.
void sample_baked_particle(int vertex_id, mat4 model_view, mat4 projection,
		inout vec3 vertex, inout vec2 uv, inout vec4 color) {
	ivec2 address = ivec2((vertex_id / 4) * 4, baked_particle_frame);
	vec4 center = texelFetch(baked_particle_frames, address, 0);
	vec4 axes = texelFetch(baked_particle_frames, address + ivec2(1, 0), 0);
	vec2 x = axes.xy;
	vec2 y = axes.zw;
	float scale = length(model_view[0].xyz);
	if (baked_particle_stretched) {
		vec2 velocity = (mat3(model_view) * axes.xyz).xy;
		vec2 up = dot(velocity, velocity) > 1e-8 ? normalize(velocity) : vec2(0.0, 1.0);
		x = vec2(up.y, -up.x) * axes.w;
		y = up * center.w;
	}

	vec4 clip = projection * model_view * vec4(center.xyz, 1.0);
	vec2 extent = (abs(x) + abs(y)) * abs(vec2(projection[0].x, projection[1].y)) * scale;
	float fraction = max(extent.x, extent.y) / max(clip.w, 1e-6);
	float size_scale = clip.w > 0.0 && fraction > baked_particle_max_size
		? baked_particle_max_size / fraction : 1.0;
	vec2 offset = (x * (2.0 * uv.x - 1.0) + y * (1.0 - 2.0 * uv.y)) * size_scale;
	vertex = center.xyz + transpose(mat3(model_view)) * vec3(offset / scale, 0.0);
	color = texelFetch(baked_particle_frames, address + ivec2(2, 0), 0);
	vec4 atlas = texelFetch(baked_particle_frames, address + ivec2(3, 0), 0);
	uv = atlas.xy + atlas.zw * uv;
}
