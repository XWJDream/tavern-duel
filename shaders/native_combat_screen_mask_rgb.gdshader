shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D _MainTex : filter_linear, repeat_disable;
uniform bool _LegacyBoundedCapture = false;

void fragment() {
	vec3 color = texture(_MainTex, UV).rgb;
	if (_LegacyBoundedCapture) {
		color = mix(color / 12.92, pow((color + vec3(0.055)) / 1.055, vec3(2.4)), greaterThan(color, vec3(0.04045)));
	}
	COLOR = vec4(color, 1.0);
}
