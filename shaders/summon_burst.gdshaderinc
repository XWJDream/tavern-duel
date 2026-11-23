uniform sampler2D burst_data : filter_nearest, repeat_disable;
uniform float burst_sample;
uniform float burst_age;
uniform mat4 burst_emitter;
uniform mat3 burst_motion;
uniform mat3 burst_axes;
uniform bool burst_horizontal;
uniform bool burst_stretched;
uniform bool burst_velocity_rotation;
uniform vec2 burst_stretch_scale;

void summon_vertex(int id,mat4 inverse_view,inout vec3 vertex,inout vec2 uv,inout vec4 color){
	ivec2 p=ivec2((id/4)*(burst_stretched ? 5 : 4),int(burst_sample));
	int next=min(p.y+1,textureSize(burst_data,0).y-1);
	float fraction=fract(burst_sample);
	vec4 state=mix(texelFetch(burst_data,p,0),texelFetch(burst_data,ivec2(p.x,next),0),fraction);
	vec4 angles=texelFetch(burst_data,p+ivec2(3,0),0);
	if (burst_age >= angles.z) { vertex=vec3(0.0); color=vec4(0.0); return; }
	vec2 rotation=mix(angles.xy,texelFetch(burst_data,ivec2(p.x+3,next),0).xy,fraction);
	vec3 center=(burst_emitter*vec4(vertex,1.0)).xyz+burst_motion*state.xyz;
	vec3 right=burst_horizontal ? burst_axes[0] : inverse_view[0].xyz;
	vec3 up=burst_horizontal ? burst_axes[2] : inverse_view[1].xyz;
	float scale_y=length(burst_horizontal ? burst_motion[2] : burst_motion[1]);
	if (burst_stretched) {
		vec3 velocity=burst_motion*mix(texelFetch(burst_data,p+ivec2(4,0),0).xyz,texelFetch(burst_data,ivec2(p.x+4,next),0).xyz,fraction);
		vec3 normal=normalize(cross(right,up));
		vec3 projected=velocity-normal*dot(velocity,normal);
		if (dot(projected,projected)>1e-8) { up=normalize(projected); right=normalize(cross(up,normal)); }
		scale_y=scale_y*burst_stretch_scale.x+length(velocity)*burst_stretch_scale.y/max(abs(state.w),1e-8);
		if (burst_velocity_rotation) { rotation=vec2(1.,0.); }
	}
	vec3 x=(right*rotation.x + up*rotation.y)*length(burst_motion[0]);
	vec3 y=(up*rotation.x - right*rotation.y)*scale_y;
	vertex=center + state.w*((uv.x-.5)*x+(.5-uv.y)*y);
	color=mix(texelFetch(burst_data,p+ivec2(1,0),0),texelFetch(burst_data,ivec2(p.x+1,next),0),fraction);
	color=floor(clamp(color,vec4(0.0),vec4(1.0))*255.0)/255.0;
	vec4 atlas=texelFetch(burst_data,p+ivec2(2,0),0);
	uv=atlas.xy+atlas.zw*uv;
}
