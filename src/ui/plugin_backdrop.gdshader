shader_type canvas_item;
render_mode unshaded;

// Background = the live route view, already Gaussian-blurred on the CPU when the
// window opens; here it is only slightly softened and washed toward white.
uniform sampler2D route_frame : filter_linear, repeat_disable;
uniform bool has_route_frame = false;
uniform float blur_radius_px : hint_range(0.0, 6.0) = 1.2;
uniform float white_mix : hint_range(0.0, 1.0) = 0.58;
uniform float brightness : hint_range(0.0, 2.0) = 1.06;
uniform float desaturate : hint_range(0.0, 1.0) = 0.32;

void fragment() {
	if (has_route_frame) {
		vec2 texel = 1.0 / vec2(textureSize(route_frame, 0));
		vec2 px = texel * blur_radius_px;
		vec3 blurred = texture(route_frame, UV).rgb * 0.46;
		blurred += texture(route_frame, UV + vec2(px.x, 0.0)).rgb * 0.135;
		blurred += texture(route_frame, UV - vec2(px.x, 0.0)).rgb * 0.135;
		blurred += texture(route_frame, UV + vec2(0.0, px.y)).rgb * 0.135;
		blurred += texture(route_frame, UV - vec2(0.0, px.y)).rgb * 0.135;

		vec3 col = blurred * brightness;
		float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
		col = mix(vec3(luma), col, 1.0 - desaturate);
		col = mix(col, vec3(0.972, 0.976, 0.99), white_mix);
		COLOR = vec4(col, 1.0);
	} else {
		COLOR = vec4(0.94, 0.945, 0.96, 1.0);
	}
}
