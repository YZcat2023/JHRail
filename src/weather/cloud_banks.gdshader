shader_type canvas_item;
render_mode unshaded, blend_disabled;

// 24 km 无缝覆盖图，交给 Sunshine 的 coverage_noise；手机缓存也采这张图。
// 只在换云时重绘。所有周期均取整数，漂过图块边界时云带不断开。
uniform sampler3D shape_tex : filter_linear, repeat_enable;
uniform vec4 pattern;
uniform vec3 structure;

float noise_at(vec2 p, float z) {
	return (textureLod(shape_tex, vec3(p, z), 0.0).r - 0.827) * 12.0;
}

float wavelets(vec2 uv, float freq, vec2 warp, float grain, float bloom) {
	vec2 p = uv * vec2(freq, freq * 0.75) + warp;
	// 错行、错位的椭圆云块。用连续波代替整齐的网格边界。
	float row = cos(TAU * p.y);
	float col = cos(TAU * p.x + 1.5 * sin(PI * p.y));
	// 每个格子按大尺度湿度升降自己的长成阈值：有的涨成一大团、有的干脆不出，
	// 否则整片天是一排等大的椭球（用户 2026-12-29 圈图：上下两套云没有一致性）。
	float grow = -0.45 + 0.34 * bloom;
	return smoothstep(grow, 1.1, row * 0.86 + col * 0.66 + grain * 0.60);
}

void fragment() {
	vec2 p = UV;
	float a = noise_at(p, 0.52);
	float b = noise_at(p * 2.0, 0.21);
	float c = noise_at(p * 6.0, 0.16);
	float grain = noise_at(p * 13.0, 0.75);
	vec2 warp = vec2(a * 0.54 + c * 0.16, b * 0.48 + grain * 0.11);
	float streak = noise_at(vec2(p.x + p.y, p.y * 9.0 + a * 0.17 + c * 0.035), 0.43);
	float filaments = noise_at(vec2(p.x * 3.0, p.y * 27.0 + a * 0.51 + c * 0.12), 0.32);
	float band = noise_at(vec2(p.x + p.y, p.y * 4.0 + a * 0.12), 0.67);
	float fine = wavelets(p, 56.0, warp * 1.45, grain, a);
	float coarse = wavelets(p, 32.0, warp, c, b);
	float mass = 0.147 + a * 0.07 + b * 0.045 + c * 0.025;
	mass = mix(mass, 0.145 + 0.084 * streak + 0.058 * filaments + b * 0.052, pattern.x);
	mass = mix(mass, 0.035 + fine * 0.29 + 0.054 * a + 0.05 * band, pattern.y);
	mass = mix(mass, 0.055 + coarse * 0.30 + 0.059 * b + 0.04 * band, pattern.z);
	mass = mix(mass, 0.16 + band * 0.102 + b * 0.044 + grain * 0.013, pattern.w);
	mass += structure.x * (0.055 - 0.022 * c);
	mass += structure.y * (a * 0.068 + b * 0.053 + c * 0.041);
	// 在云块之上再分云群：几公里宽的干区渐次切开云带，湿区保留连片的云心。
	// 周期全为整数；层云和降雨的连续云幕只保留轻微起伏。
	float banks = 0.54 * sin(TAU * (2.0 * p.x - p.y) + b * 0.52)
		+ 0.42 * cos(TAU * (p.x + 3.0 * p.y) + a * 0.68) + 0.31 * a + 0.24 * b;
	float moisture = smoothstep(-0.65, 0.52, banks);
	float grouped = mass * mix(0.24, 1.06, moisture) + mix(-0.066, 0.036, moisture);
	mass = mix(mass, grouped, 1.0 - 0.84 * max(structure.x, structure.z));
	// 雷暴前沿一侧密实，一侧破碎，透出远处亮天。
	float front = sin(TAU * (p.x - p.y) + a * 0.65 + b * 0.24);
	mass += structure.z * (0.173 * front + c * 0.062 - 0.095);
	// 绿色通道保留翻卷纹理，手机不必为雷暴增加步进次数。
	COLOR = vec4(clamp(mass, 0.0, 1.0), clamp(0.5 + 0.28 * grain + 0.16 * c, 0.0, 1.0), 0.0, 1.0);
}
