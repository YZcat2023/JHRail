shader_type canvas_item;

// 滚动区底部渐隐：直接复现窗口背景（当前线路画面的模糊化白洗版本），
// 所以淡出后落到的就是背景色，而不是一块对不上的浅色块。
uniform sampler2D route_frame : filter_linear, repeat_disable;
uniform bool has_route_frame = false;
uniform vec2 rect_origin = vec2(0.0, 0.0);
uniform vec2 rect_size = vec2(1.0, 1.0);
uniform float white_mix : hint_range(0.0, 1.0) = 0.58;
uniform float brightness : hint_range(0.0, 2.0) = 1.06;
uniform float desaturate : hint_range(0.0, 1.0) = 0.32;
uniform float fade_top : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = rect_origin + UV * rect_size;
	vec3 bg = vec3(0.94, 0.945, 0.96);
	if (has_route_frame) {
		vec3 col = texture(route_frame, uv).rgb * brightness;
		float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
		col = mix(vec3(luma), col, 1.0 - desaturate);
		bg = mix(col, vec3(0.972, 0.976, 0.99), white_mix);
	}
	float a = smoothstep(fade_top, 1.0, UV.y);
	COLOR = vec4(bg, a);
}
