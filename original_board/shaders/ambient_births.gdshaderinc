// Rows contain immutable source particles in birth order. The four quad corners
// sample the same particle at the current simulation time, including stop tails.
uniform sampler2D ambient_births : filter_nearest, repeat_disable;
uniform int ambient_next = 0;
uniform bool ambient_reverse = false;
uniform bool ambient_horizontal = false;
uniform mat4 ambient_frame;
uniform mat3 ambient_motion;
uniform mat3 ambient_axes;
uniform float ambient_time;
uniform vec4 ambient_size_curve;
uniform vec4 ambient_color_start;
uniform vec4 ambient_color_end;
uniform vec4 ambient_alpha;
uniform float ambient_max_size = 0.5;

#ifdef AMBIENT_SPRAY
uniform vec3 ambient_limit;

vec3 limit_velocity(vec3 v, float amount) {
	float speed = length(v);
	return speed > ambient_limit.x ? v * (mix(speed,ambient_limit.x,amount) / speed) : v;
}
#endif

void ambient_vertex(int vertex_id, vec2 uv, mat4 view, mat4 inverse_view, mat4 projection,
		inout vec3 vertex, inout vec4 color) {
	int capacity = textureSize(ambient_births, 0).y;
	int order = vertex_id / 4;
	int row = (ambient_next + (ambient_reverse ? capacity - 1 - order : order)) % capacity;
	vec4 shape = texelFetch(ambient_births, ivec2(0, row), 0);
	vec4 velocity = texelFetch(ambient_births, ivec2(1, row), 0);
	float age = ambient_time - shape.w;
	if (age < 0.0 || age >= velocity.w) {
		vertex = vec3(0.0);
		color = vec4(0.0);
		return;
	}
	vec4 force = texelFetch(ambient_births, ivec2(2, row), 0);
	vec4 params = texelFetch(ambient_births, ivec2(3, row), 0);
	float phase = age / velocity.w;
	float t2 = phase * phase;
	float t3 = t2 * phase;
	float size = params.z * dot(ambient_size_curve, vec4(
		2.0*t3-3.0*t2+1.0, t3-2.0*t2+phase, -2.0*t3+3.0*t2, t3-t2));
	// Sum the source solver's 1/120 s semi-implicit Euler steps analytically.
	float steps = floor(age * 120.0);
	float remainder = age - steps / 120.0;
	float integrated = steps * (steps + 1.0) / 28800.0 + remainder * (steps / 120.0 + remainder);
	vec3 displacement = velocity.xyz * age + force.xyz * integrated;
#ifdef AMBIENT_SPRAY
	vec3 speed = velocity.xyz;
	displacement = vec3(0.0);
	for (int step = 0; step < int(steps); step++) {
		speed = limit_velocity(speed + force.xyz / 120.0, ambient_limit.y);
		displacement += speed / 120.0;
	}
	speed = limit_velocity(speed + force.xyz * remainder, 1.0 - pow(1.0 - ambient_limit.y, remainder * 120.0));
	displacement += speed * remainder;
#endif
	vec3 center = (ambient_frame * vec4(shape.xyz,1.0)).xyz + ambient_motion * displacement;
	float angle = params.x + params.y * age;
	vec3 right = ambient_horizontal ? ambient_axes[0] : inverse_view[0].xyz;
	vec3 up = ambient_horizontal ? ambient_axes[2] : inverse_view[1].xyz;
	float stretch = 1.0;
#ifdef AMBIENT_SPRAY
	vec3 normal = normalize(cross(right,up));
	vec3 world_speed = ambient_motion * speed;
	vec3 planar = world_speed - normal*dot(world_speed,normal);
	if (dot(planar,planar) > 1e-8) {
		up = normalize(planar);
		right = normalize(cross(up,normal));
	}
	angle = 0.0;
	stretch = ambient_limit.z;
#endif
	vec3 x = (right*cos(angle) + up*sin(angle)) * (0.5*size*length(ambient_motion[0]));
	vec3 y = (up*cos(angle) - right*sin(angle)) * (stretch*0.5*size*length(ambient_horizontal ? ambient_motion[2] : ambient_motion[1]));
	vec4 clip = projection * view * vec4(center, 1.0);
	vec4 cx = projection * view * vec4(x,0.0);
	vec4 cy = projection * view * vec4(y,0.0);
	// Bound the projected extent, also for the horizontal particles' tilted quads.
	vec2 lo = vec2(1e20);
	vec2 hi = -lo;
	for (int k=0; k<4; k++){
		vec4 p = clip + ((k%2==0) ? cx : -cx) + ((k<2) ? cy : -cy);
		vec2 ndc = p.xy / max(p.w,0.00001);
		lo=min(lo,ndc); hi=max(hi,ndc);
	}
	float fraction = max(hi.x-lo.x,hi.y-lo.y)*0.5;
	float clamp_scale = min(1.0, ambient_max_size/max(fraction,0.00001));
	vertex = center + clamp_scale * ((2.0*uv.x-1.0)*x + (1.0-2.0*uv.y)*y);
	color = texelFetch(ambient_births, ivec2(4, row), 0) * vec4(
		mix(ambient_color_start.rgb, ambient_color_end.rgb, phase),
		phase < ambient_alpha.w ? mix(ambient_alpha.x, ambient_alpha.y, phase/ambient_alpha.w)
			: mix(ambient_alpha.y, ambient_alpha.z, (phase-ambient_alpha.w)/(1.0-ambient_alpha.w)));
	color = floor(clamp(color,vec4(0.0),vec4(1.0))*255.0)/255.0;
}
