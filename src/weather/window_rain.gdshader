shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
// 车辆 GLB 窗面雨滴：透明面片上叠加程序化水珠/下滑拖尾；前挡风支持与 3D 雨刷同步的扇形清洁。
// 不绘制不透明玻璃，沿用模型原有的窗框/洞口；由 TrainNode 在运行时给 window/窗框节点贴片。

uniform float rain = 0.0;
uniform float train_speed = 0.0;
uniform float time_s = 0.0;
uniform float wiper_enabled = 0.0;
uniform float wipe_active = 0.0;
uniform float wipe_lo = -0.96;
uniform float wipe_hi = 0.96;
uniform float wipe_edge = 0.0;
uniform float wipe_strength = 0.97;
uniform float since_wipe = 2.0;
uniform vec2 pivot_uv = vec2(0.5, 1.1);
uniform vec2 pane_size = vec2(1.2, 0.8);

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec2 hash22(vec2 p) {
	return vec2(hash21(p), hash21(p + vec2(19.7, 41.3)));
}

vec4 layer_drop(vec2 p, float scale, float seed, float t, float show_p, float size_p, float shear_x) {
	vec2 g = p * scale + vec2(seed * 1.37, seed * 0.71);
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	float h = hash21(id + seed);
	float h2 = hash21(id * 1.31 + seed + 7.1);
	float h3 = hash21(id * 2.07 + seed + 3.3);
	float show = step(1.0 - show_p, h);
	float cyc = 2.8 + h2 * 4.6;
	float ph = fract(t / cyc + h * 7.3);
	float st = smoothstep(0.30, 0.95, ph);
	float slide = st * st * (0.20 + 0.62 * h3) * (0.35 + 0.65 * size_p);
	vec2 c = vec2((h - 0.5) * 0.60 + sin(st * 7.0 + h * 19.0) * 0.030, (h2 - 0.5) * 0.28 - slide);
	// 随车速稍向一侧拖曳，像被相对气流抹过。
	c.x += slide * shear_x * 0.55;
	float big = pow(h3, 2.1);
	float r0 = mix(0.046, 0.165, big) * size_p * (0.78 + 0.22 * st);
	float d = length((f - c) * vec2(1.0, 0.84));
	float drop = 1.0 - smoothstep(r0 * 0.68, r0, d);
	float trail = 0.0;
	if (f.y > c.y && f.y < c.y + slide * 1.15) {
		float tt = clamp((f.y - c.y) / max(slide * 1.15, 0.0001), 0.0, 1.0);
		float wob = sin(f.y * 46.0 + h * 31.0) * 0.026;
		float cx = c.x - (f.y - c.y) * shear_x * 0.55;
		trail = smoothstep(r0 * 0.30 * (1.0 - tt * 0.55), r0 * 0.042, abs(f.x - cx - wob)) * (1.0 - tt) * 0.34;
	}
	float mask = max(drop, trail) * show;
	float hl = (1.0 - smoothstep(0.0, r0 * 0.48, length(f - c + vec2(r0 * 0.24, -r0 * 0.26)))) * show;
	return vec4(mask, hl, 0.0, 0.0);
}

void fragment() {
	float inten = clamp(rain, 0.0, 1.0);
	if (inten < 0.01) {
		discard;
	}
	float speed_k = clamp(train_speed / 25.0, 0.0, 1.0);
	float shear_x = speed_k * 0.55;
	vec2 p = UV * pane_size;
	float show_p = clamp(0.28 + inten * 0.56, 0.0, 0.92);
	float size_p = 0.86 + 0.20 * inten;
	vec4 l1 = layer_drop(p, 13.0, 1.7, time_s, show_p, size_p, shear_x);
	vec4 l2 = layer_drop(p + vec2(0.37, 0.21), 23.0, 8.9, time_s * 1.07, show_p * 0.85, size_p * 0.76, shear_x);

	float clear_k = 1.0;
	float blade = 0.0;
	float ang = 0.0;
	vec2 rel = (UV - pivot_uv) * pane_size;
	float rad = length(rel);
	if (rad > 0.0001) {
		ang = atan(rel.x, -rel.y); // 0 = 雨刷轴心向下；正角偏向窗面右侧
	}
	if (wiper_enabled > 0.5) {
		float soft = 0.045;
		float inside = smoothstep(wipe_lo - soft, wipe_lo + soft, ang) * (1.0 - smoothstep(wipe_hi - soft, wipe_hi + soft, ang));
		float regrow = smoothstep(1.0, 4.5, since_wipe);
		clear_k = 1.0 - inside * wipe_strength * (1.0 - regrow);
		if (wipe_active > 0.5) {
			float reach = max(pane_size.x, pane_size.y) * 1.25;
			blade = smoothstep(0.042, 0.0, abs(ang - wipe_edge)) * smoothstep(0.025, 0.075, rad) * (1.0 - smoothstep(reach * 0.78, reach, rad));
		}
	}

	float mask = max(l1.x, l2.x) * clear_k * clamp(inten * 1.25, 0.0, 1.0);
	float hl = max(l1.y, l2.y) * clear_k;
	if (mask < 0.006 && blade < 0.02) {
		discard;
	}
	float hl_core = smoothstep(0.64, 0.98, hl);
	vec3 drop_col = mix(vec3(0.035, 0.050, 0.068), vec3(0.20, 0.28, 0.36), 0.34 + 0.28 * hl_core);
	drop_col = mix(drop_col, vec3(0.84, 0.92, 0.98), hl_core);
	ALBEDO = mix(drop_col, vec3(0.018, 0.022, 0.028), clamp(blade, 0.0, 1.0) * 0.92);
	float water_alpha = mask * (0.28 + 0.14 * inten) * (1.0 - 0.30 * hl_core);
	ALPHA = clamp(water_alpha + mask * hl_core * 0.62 + blade * 0.58 * clamp(inten * 1.6, 0.0, 1.0), 0.0, 0.90);
}
