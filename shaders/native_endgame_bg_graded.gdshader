shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D _BlitTexture : filter_linear, repeat_disable;
uniform sampler2D _MaskTex : filter_linear, repeat_enable;
uniform float _Desaturation = 1.0;
uniform float _Amount = 0.0;

// The three original passes sample matching pixel centers. Preserve rounding
// at both RGBA8 intermediate targets before applying the source mask.
void fragment() {
	vec4 source = texture(_BlitTexture, UV);
	float luminance = dot(source.rgb, vec3(0.212599993, 0.715200007, 0.0722000003));
	luminance = round(luminance * 255.0) / 255.0;
	vec3 grade = mix(vec3(luminance), source.rgb, _Desaturation);
	grade = round(grade * 255.0) / 255.0;
	float mask = texture(_MaskTex, UV).r;
	COLOR = vec4(grade * (mask * _Amount + 1.0 - _Amount), source.a);
}
