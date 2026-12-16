shader_type canvas_item;
render_mode unshaded;

// 首页背景压暗：左侧留给磨砂按钮，右侧保持列车与环线清晰可见。
uniform float strength = 1.0;

void fragment() {
	vec2 uv = UV;
	float left = 1.0 - smoothstep(0.0, 0.56, uv.x);
	float top = 1.0 - smoothstep(0.0, 0.16, uv.y);
	float bottom = smoothstep(0.78, 1.0, uv.y);
	float corner = smoothstep(0.36, 0.98, distance(uv, vec2(0.5, 0.5)));
	float a = left * 0.52 + top * 0.18 + bottom * 0.32 + corner * 0.14 + 0.07;
	vec3 dark = vec3(0.022, 0.028, 0.038);
	COLOR = vec4(dark, clamp(a * strength, 0.0, 0.88));
}
