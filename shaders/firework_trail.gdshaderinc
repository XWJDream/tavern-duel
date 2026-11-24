// Event-only trails use the parent solver's original seeded births.
#ifdef TRAIL_LAYERED
uniform sampler2DArray trail_births : filter_nearest, repeat_disable;
#else
uniform sampler2D trail_births : filter_nearest, repeat_disable;
#endif
uniform int trail_first;
uniform int trail_count;
uniform int trail_capacity;
uniform float trail_time;
uniform float trail_spin;
uniform mat4 trail_frame;
uniform mat3 trail_motion;
uniform float trail_max_size;
uniform vec4 trail_size_keys[8]; // time, value, incoming and outgoing slope
uniform int trail_sizes;
uniform vec4 trail_rgb_keys[8]; // RGB and time
uniform vec2 trail_alpha_keys[8]; // time and alpha
uniform int trail_colors;
uniform int trail_alphas;
uniform bool trail_paired = false;
uniform vec4 trail_low_rgb[8];
uniform vec2 trail_low_alpha[8];
uniform int trail_low_colors;
uniform int trail_low_alphas;

vec4 trail_texel(ivec2 at) {
#ifdef TRAIL_LAYERED
	return texelFetch(trail_births, ivec3(at.x, 0, at.y), 0);
#else
	return texelFetch(trail_births, at, 0);
#endif
}

#ifdef TRAIL_HORIZONTAL
uniform vec3 trail_plane_right;
uniform vec3 trail_plane_up;
uniform float trail_near;

float projected_mote_extent(vec4 c, vec4 x, vec4 y, float scale) {
	vec2 lo = vec2(1e20);
	vec2 hi = vec2(-1e20);
	for (int i=0; i<4; i++) {
		vec4 p = c + scale*((i<2 ? -x : x)+(i%2==0 ? -y : y));
		vec2 screen = p.xy/p.w;
		lo=min(lo,screen);
		hi=max(hi,screen);
	}
	return 0.5*max(hi.x-lo.x,hi.y-lo.y);
}
#endif

float trail_size(float age) {
	vec4 a = trail_size_keys[0];
	for (int i = 1; i < trail_sizes; i++) {
		vec4 b = trail_size_keys[i];
		if (age <= b.x) {
			float span = b.x - a.x;
			float t = clamp((age-a.x)/span, 0.0, 1.0);
			float t2 = t*t;
			float t3 = t2*t;
			return (2.0*t3-3.0*t2+1.0)*a.y + (t3-2.0*t2+t)*span*a.w
				+ (-2.0*t3+3.0*t2)*b.y + (t3-t2)*span*b.z;
		}
		a = b;
	}
	return a.y;
}

vec4 trail_color(float age, bool low) {
	vec4 a = low ? trail_low_rgb[0] : trail_rgb_keys[0];
	vec3 rgb = a.rgb;
	for (int i = 1; i < (low ? trail_low_colors : trail_colors); i++) {
		vec4 b = low ? trail_low_rgb[i] : trail_rgb_keys[i];
		rgb = mix(a.rgb, b.rgb, clamp((age-a.w)/max(b.w-a.w,0.000001),0.0,1.0));
		if (age <= b.w) { break; }
		a = b;
	}
	vec2 p = low ? trail_low_alpha[0] : trail_alpha_keys[0];
	float alpha = p.y;
	for (int i = 1; i < (low ? trail_low_alphas : trail_alphas); i++) {
		vec2 q = low ? trail_low_alpha[i] : trail_alpha_keys[i];
		alpha = mix(p.y,q.y,clamp((age-p.x)/max(q.x-p.x,0.000001),0.0,1.0));
		if (age <= q.x) { break; }
		p = q;
	}
	return vec4(rgb,alpha);
}

void trail_vertex(int id, vec2 uv, mat4 view, mat4 inverse_view, mat4 projection,
		inout vec3 vertex, inout vec4 color) {
	int order = id / 4;
	if (order >= trail_count) {
		vertex = vec3(0.0);
		color = vec4(0.0);
		return;
	}
	int slot = (trail_first + order) % trail_capacity;
#ifdef TRAIL_FORCE
	ivec2 at = ivec2((slot % 128)*5,slot/128);
#else
	ivec2 at = ivec2((slot % 128)*4,slot/128);
#endif
	vec4 shape = trail_texel(at);
	vec4 speed = trail_texel(at+ivec2(1,0));
	vec4 params = trail_texel(at+ivec2(2,0));
	float age = trail_time - shape.w;
	if (age < 0.0 || age >= speed.w) {
		vertex = vec3(0.0);
		color = vec4(0.0);
		return;
	}
	float phase = clamp(age/speed.w,0.0,1.0);
	vec3 offset = speed.xyz*age;
	float spin = trail_spin;
#ifdef TRAIL_FORCE
	vec4 force = trail_texel(at+ivec2(4,0));
	// The CPU solver integrates velocity first in 1/120 s steps and then
	// integrates the fractional tail once from the previous checkpoint.
	float steps = floor(age*120.0);
	float whole = steps/120.0;
	float tail = age-whole;
	offset += force.xyz*(0.5*whole*(whole+1.0/120.0)+tail*age);
	spin = force.w;
#endif
	vec3 center = (trail_frame * vec4(shape.xyz,1.0)).xyz + trail_motion * offset;
	vec3 right = normalize(inverse_view[0].xyz);
	vec3 up = normalize(inverse_view[1].xyz);
#ifdef TRAIL_HORIZONTAL
	right = trail_plane_right;
	up = trail_plane_up;
#endif
	float radius = 0.5 * params.y * trail_size(phase);
	float rotation = params.x + spin*age;
	vec3 x = (right*cos(rotation)+up*sin(rotation))*radius*length(trail_motion[0]);
	vec3 y = (up*cos(rotation)-right*sin(rotation))*radius*length(trail_motion[1]);
	vec4 eye = view*vec4(center,1.0);
#ifdef TRAIL_HORIZONTAL
	y = (up*cos(rotation)-right*sin(rotation))*radius*length(trail_motion[2]);
	vec4 c = projection*eye;
	vec4 dx = projection*view*vec4(x,0.0);
	vec4 dy = projection*view*vec4(y,0.0);
	if (eye.z <= -trail_near && projected_mote_extent(c,dx,dy,1.0)>trail_max_size) {
		float lo=0.0;
		float hi=1.0;
		for (int i=0;i<18;i++) {
			float mid=(lo+hi)*0.5;
			if (projected_mote_extent(c,dx,dy,mid)>trail_max_size) {hi=mid;} else {lo=mid;}
		}
		x *= (lo+hi)*0.5;
		y *= (lo+hi)*0.5;
	}
#else
	float depth = (projection*eye).w;
	if (depth > 0.0 && eye.z < 0.0) {
		vec2 extent = abs((projection*view*vec4(x,0.0)).xy)+abs((projection*view*vec4(y,0.0)).xy);
		float fraction = max(extent.x,extent.y)/depth;
		float factor = min(1.0, trail_max_size/max(fraction,0.00000001));
		x *= factor;
		y *= factor;
	}
#endif
	vertex = center + (2.0*uv.x-1.0)*x + (1.0-2.0*uv.y)*y;
	vec4 tint = trail_color(phase,false);
	if (trail_paired) { tint = mix(trail_color(phase,true),tint,params.z); }
	color = floor(clamp(trail_texel(at+ivec2(3,0))*tint,vec4(0.0),vec4(1.0))*255.0)/255.0;
}
