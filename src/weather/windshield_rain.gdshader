shader_type canvas_item;
// 司机室挡风玻璃雨滴：屏幕空间程序化水滴 + 滑落拖尾 + 折射扰动 + 雨刷刮扫。
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float rain = 0.0;        // 玻璃湿润 0..1
uniform float since_wipe = 2.0;  // 距上次雨刷刮完的秒数
uniform float wipe_active = 0.0; // 雨刷是否在扫
uniform float wipe_lo = -0.96;   // 已扫过的扇形角度下界（弧度，相对雨刷轴心向下方向）
uniform float wipe_hi = 0.96;    // 已扫过的扇形角度上界
uniform float wipe_edge = 0.0;   // 当前雨刷边缘角度
uniform float wipe_strength = 0.96;
uniform float aspect = 1.7777;
uniform float drop_scale = 9.5;

// 司机室前挡风两片雨刷：轴心固定在画面下部左右两侧，向上张开成扇形。
float fan_clear(vec2 auv, vec2 pivot) {
	vec2 rel = vec2(auv.x - pivot.x * aspect, pivot.y - auv.y);
	float dist = length(rel);
	float ang = atan(rel.x, rel.y);
	float soft = 0.045;
	float inside = smoothstep(wipe_lo - soft, wipe_lo + soft, ang) * (1.0 - smoothstep(wipe_hi - soft, wipe_hi + soft, ang));
	// 限制在雨刷长度内：扇形中心被赶走，画面外围/上方仍保留雨滴，清洁范围清晰可见。
	return inside * smoothstep(0.035, 0.12, dist) * (1.0 - smoothstep(0.62, 0.82, dist));
}

float fan_blade(vec2 auv, vec2 pivot) {
	vec2 rel = vec2(auv.x - pivot.x * aspect, pivot.y - auv.y);
	float dist = length(rel);
	float ang = atan(rel.x, rel.y);
	float line = smoothstep(0.020, 0.0, abs(ang - wipe_edge));
	return line * smoothstep(0.04, 0.10, dist) * (1.0 - smoothstep(0.62, 0.82, dist));
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec4 layer_drop(vec2 auv, float scale, float seed, float t, float show_p, float size_p) {
	// 返回 (遮罩, 高光) ，并对折射偏移累加到外部 by 指针不现实 → 用返回 vec4: xy=偏移, z=遮罩, w=高光
	vec2 g = auv * scale;
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	float h = hash21(id + seed);
	float h2 = hash21(id * 1.37 + seed + 7.1);
	float h3 = hash21(id * 2.11 + seed + 3.3);
	float show = step(1.0 - show_p, h);
	// 每个水珠独立周期：吸附增长 → 滑落 → 被雨刷/重力带走
	float cyc = 2.2 + h2 * 3.0;
	float ph = fract(t / cyc + h * 7.3);
	float st = smoothstep(0.15, 0.95, ph);
	float slide = st * st * (0.22 + 0.34 * h3) * (0.4 + 0.6 * size_p);
	vec2 center = vec2((h - 0.5) * 0.62 + sin(st * 8.0 + h * 20.0) * 0.026, -0.27 + (h2 - 0.5) * 0.20 + slide);
	// 大小呈长尾分布：多数是细雾珠，少数是饱满的大水珠
	float big = pow(h3, 2.4);
	float r0 = mix(0.014, 0.100, big) * size_p * (0.75 + 0.25 * st);
	float d = length((f - center) * vec2(1.0, 0.88));
	float drop = 1.0 - smoothstep(r0 * 0.73, r0, d);
	// 拖尾：位于水珠上方
	float trail = 0.0;
	if (f.y < center.y && f.y > center.y - slide) {
		float tt = clamp((center.y - f.y) / max(slide, 0.0001), 0.0, 1.0);
		float wob = sin(f.y * 55.0 + h * 30.0) * 0.007;
		trail = smoothstep(r0 * 0.40 * (1.0 - tt * 0.55), r0 * 0.08, abs(f.x - center.x - wob)) * (1.0 - tt) * 0.55;
	}
	float mask = max(drop, trail) * show;
	vec2 off = (f - center) * drop * show * (0.95 + 0.55 * big) / (scale * vec2(aspect, 1.0));
	float hl = smoothstep(r0 * 0.42, 0.0, length(f - center + vec2(r0 * 0.28, -r0 * 0.30))) * show;
	vec4 res;
	res.xy = off;
	res.z = mask;
	res.w = hl;
	return res;
}

void fragment() {
	vec2 uv = UV;
	float t = TIME;
	float inten = clamp(rain, 0.0, 1.0);
	vec2 auv = vec2(uv.x * aspect, uv.y);
	// 雨滴密度由雨强决定；since_wipe 只控制被雨刷扇形区域重新回潮的速度。
	float show_p = clamp(0.23 + inten * 0.73, 0.0, 0.96);
	float size_p = 0.78 + 0.42 * inten;

	vec4 l1 = layer_drop(auv, drop_scale, 1.0, t, show_p, size_p);
	vec4 l2 = layer_drop(auv * 1.0 + vec2(3.7, 1.9), drop_scale * 1.75, 9.0, t * 1.13, show_p * 0.85, size_p * 0.78);

	// 雨刷：两片雨刷各自的扇形范围内赶走雨滴，停刷后按 since_wipe 缓慢回潮。
	float inside = max(fan_clear(auv, vec2(0.32, 0.96)), fan_clear(auv, vec2(0.68, 0.96)));
	float regrow = smoothstep(1.0, 4.5, since_wipe);
	float wiped = inside * wipe_strength * (1.0 - regrow);
	float cleared = 1.0 - wiped;
	float blade = 0.0;
	if (wipe_active > 0.5) {
		blade = max(fan_blade(auv, vec2(0.32, 0.96)), fan_blade(auv, vec2(0.68, 0.96)));
	}
	float mask = max(l1.z, l2.z) * cleared;
	vec2 off = (l1.xy + l2.xy * 0.8) * cleared * inten;
	float hl = max(l1.w, l2.w) * cleared;

	vec3 col = texture(screen_tex, SCREEN_UV + off).rgb;
	// 水珠边缘轻微压暗 + 高光
	col *= 1.0 - clamp(mask * 0.16, 0.0, 0.32);
	col += vec3(0.66, 0.76, 0.86) * hl * 0.19 * inten;
	col += vec3(0.46, 0.58, 0.70) * mask * 0.045 * inten;
	// 刮净后的玻璃略发亮，让扇形清洁边界在稀疏雨滴时也能辨认。
	col = mix(col, col * 1.015 + vec3(0.005, 0.007, 0.009), wiped * 0.65);

	if (wipe_active > 0.5) {
		col = mix(col, vec3(0.025, 0.03, 0.038), blade * 0.86);
	}
	COLOR = vec4(col, 1.0);
}