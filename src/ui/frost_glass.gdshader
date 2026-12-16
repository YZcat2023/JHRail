shader_type canvas_item;
render_mode unshaded;

// 真实屏幕取样 + 多点高斯模糊的圆角灰色毛玻璃。
// PanelContainer / Button 只负责把本地矩形画成白色，本着色器同时处理圆角、模糊、染色、高光与描边。
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform vec2 glass_size = vec2(320.0, 120.0);
uniform vec4 tint : source_color = vec4(0.26, 0.28, 0.32, 0.55);
uniform float surface_alpha : hint_range(0.0, 1.0) = 0.72;
uniform float corner_radius = 24.0;
uniform float blur_px = 18.0;
uniform float border_alpha : hint_range(0.0, 1.0) = 0.30;
uniform float sheen_strength : hint_range(0.0, 1.0) = 0.09;
uniform float desaturate : hint_range(0.0, 1.0) = 0.36;
uniform float brightness : hint_range(0.0, 2.0) = 0.93;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 p = UV * glass_size;
	vec2 half_size = glass_size * 0.5;
	vec2 q = abs(p - half_size) - (half_size - vec2(corner_radius));
	float dist = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - corner_radius;
	float shape = 1.0 - smoothstep(-1.15, 1.0, dist);
	if (shape < 0.002) {
		COLOR = vec4(0.0);
	} else {
		vec2 uv = SCREEN_UV;
		vec2 px = SCREEN_PIXEL_SIZE * blur_px;
		vec3 bg = texture(screen_tex, uv).rgb * 0.16;
		bg += texture(screen_tex, uv + vec2(px.x, 0.0)).rgb * 0.09;
		bg += texture(screen_tex, uv + vec2(-px.x, 0.0)).rgb * 0.09;
		bg += texture(screen_tex, uv + vec2(0.0, px.y)).rgb * 0.09;
		bg += texture(screen_tex, uv + vec2(0.0, -px.y)).rgb * 0.09;
		bg += texture(screen_tex, uv + px * vec2(1.0, 1.0)).rgb * 0.06;
		bg += texture(screen_tex, uv + px * vec2(-1.0, 1.0)).rgb * 0.06;
		bg += texture(screen_tex, uv + px * vec2(1.0, -1.0)).rgb * 0.06;
		bg += texture(screen_tex, uv + px * vec2(-1.0, -1.0)).rgb * 0.06;
		bg += texture(screen_tex, uv + vec2(px.x * 2.1, 0.0)).rgb * 0.06;
		bg += texture(screen_tex, uv + vec2(-px.x * 2.1, 0.0)).rgb * 0.06;
		bg += texture(screen_tex, uv + vec2(0.0, px.y * 2.1)).rgb * 0.06;
		bg += texture(screen_tex, uv + vec2(0.0, -px.y * 2.1)).rgb * 0.06;

		float luma = dot(bg, vec3(0.2126, 0.7152, 0.0722));
		bg = mix(vec3(luma), bg, 1.0 - desaturate) * brightness;
		vec3 col = mix(bg, tint.rgb, clamp(tint.a, 0.0, 1.0));

		// 顶部柔和高光与底部轻微压暗，让灰玻璃有厚度但不过分发光。
		float top_light = smoothstep(0.58, 0.0, UV.y);
		col *= mix(0.94, 1.015, top_light);
		col += top_light * sheen_strength * vec3(0.78, 0.84, 0.92);

		// 细颗粒磨砂质感。
		float grain = (hash21(floor(p * 0.75) + floor(TIME * 2.0)) - 0.5) * 0.015;
		col += grain;

		// 外沿高光描边：顶边更亮，底边压暗。
		float rim = smoothstep(-1.9, -0.25, dist);
		float top_rim = rim * smoothstep(0.42, 0.0, UV.y);
		col = mix(col, vec3(0.88, 0.91, 0.95), clamp(top_rim * 0.72, 0.0, 1.0) * border_alpha);
		col = mix(col, vec3(0.97, 0.98, 1.0), rim * 0.18 * border_alpha);
		col = mix(col, tint.rgb * 0.42, smoothstep(-6.0, -0.4, dist) * 0.10);

		COLOR = vec4(col, shape * surface_alpha);
	}
}
