shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
// 车辆外蒙皮 / 拖车漆面的雨水层：
//  - 仅挂在车漆材质上（由 PropMeshFactory 的接收材质过滤），不铺到胶条、风口、设备件或转向架；
//  - 用统一的列车局部米制坐标，不依赖各零件 UV 或局部轴，转弯/拼接处不拉伸、不跳格；
//  - 侧面/斜面只在局部接收斑块里出现淅淅沥沥的细流：水头、弯曲断续拖尾、顺流小水珠；
//  - 接收斑块以外保持干净，只留极少量附着水珠；朝上的车顶只出现局部水膜斑块与稀疏水珠，底面不接收。

uniform float wet_amount : hint_range(0.0, 1.0) = 0.0;
uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 3.17;
uniform vec3 vehicle_origin = vec3(0.0);
uniform vec3 vehicle_right = vec3(1.0, 0.0, 0.0);
uniform vec3 vehicle_up = vec3(0.0, 1.0, 0.0);
uniform vec3 vehicle_fwd = vec3(0.0, 0.0, 1.0);

varying vec3 v_pos;
varying vec3 v_norm;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.56);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	return vec2(hash21(p), hash21(p + vec2(37.2, 17.9)));
}

vec3 rand3(float id) {
	vec2 a = hash22(vec2(id, id * 0.37 + 11.3));
	return vec3(a, hash21(vec2(id * 1.91 + 5.7, 23.1)));
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

// 归一化到 0..1，均值约 0.5；用于形成有边界的局部接收斑块。
float fbm2(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.03 + vec2(11.3, 5.7);
		a *= 0.5;
	}
	return clamp(v / 0.9375, 0.0, 1.0);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 rel = wp - vehicle_origin;
	v_pos = vec3(dot(rel, vehicle_right), dot(rel, vehicle_up), dot(rel, vehicle_fwd));
	vec3 wn = normalize((MODEL_NORMAL_MATRIX * NORMAL).xyz);
	v_norm = normalize(vec3(dot(wn, vehicle_right), dot(wn, vehicle_up), dot(wn, vehicle_fwd)));
}

// 细流：按表面水平坐标划分弯曲水道，沿列车局部 y 向下流动。
// p.x 是沿车身表面的水平距离（米），p.y 是高度（米）。
// 返回 (遮罩, 高光, 水头)；水头是沿重力方向略拉长的椭圆珠，拖尾在其上方弯曲、变细、断续。
vec3 flow_layer(vec2 p, float lane_scale, float seed, float t, float patch, float rain) {
	float u = p.x * lane_scale;
	float y = p.y;
	float base_id = floor(u);
	float aa_m = clamp(fwidth(u) / lane_scale, 0.0011, 0.011);
	float mask = 0.0;
	float gloss = 0.0;
	float heads = 0.0;
	for (int k = -1; k <= 1; k++) {
		float lid = base_id + float(k);
		vec3 r = rand3(lid * 1.37 + seed * 17.0);
		float lane_on = step(r.z, 0.40 + 0.30 * rain);
		if (lane_on < 0.5) {
			continue;
		}
		// 每道水流有自己的弯曲轨迹，避免规则竖条。
		float phase = r.x * 6.2831;
		float center = lid + 0.5 + (r.x - 0.5) * 0.36
			+ 0.055 * sin(y * (2.05 + 0.70 * r.y) + phase)
			+ 0.018 * sin(y * 5.20 + phase * 2.3);
		float dx = (u - center) / lane_scale;
		// 接收斑块门控：斑块外的水道直接消失；斑块边缘只有零散水道。
		float lane_patch = smoothstep(0.06, 0.60,
			patch + (r.y - 0.5) * 0.24 + 0.07 * sin(y * 0.85 + r.z * 11.0));
		if (lane_patch < 0.01) {
			continue;
		}
		float cyc = mix(0.62, 1.35, r.y);
		float spd = mix(0.11, 0.31, r.x) * (0.72 + 0.40 * rain);
		float ph = fract(y / cyc + t * spd / cyc + r.x * 5.7 + r.z * 3.1);
		float head_c = mix(0.12, 0.20, r.x);
		float head_r = mix(0.0090, 0.0180, r.x) * (0.88 + 0.24 * rain);
		float head_len = head_r * 1.58;
		float dym = (ph - head_c) * cyc; // 相对水头中心的高度差（米，向上为正）

		// 水头：下圆上尖的椭圆珠。
		vec2 hq = vec2(dx / (head_r + aa_m), dym / (head_len + aa_m));
		float tear = 1.0 - 0.30 * smoothstep(0.0, 1.0, hq.y);
		float hshape = length(vec2(hq.x / max(tear, 0.55), hq.y));
		float head = (1.0 - smoothstep(0.84, 1.03, hshape)) * lane_patch * lane_on;
		// 水头左上角小高光 + 外缘水膜反光，不再整颗涂白。
		vec2 sp = vec2((dx + head_r * 0.30) / max(head_r * 0.38, 1e-4),
			(dym - head_len * 0.36) / max(head_r * 0.30, 1e-4));
		float spark = (1.0 - smoothstep(0.52, 1.0, length(sp))) * head;
		float rim = smoothstep(0.45, 0.90, hshape) * (1.0 - smoothstep(0.96, 1.06, hshape)) * head;
		float head_gl = max(head * 0.22, max(spark, rim * 0.46));

		// 拖尾：从水头顶端向上延伸，随时间流下；宽度渐细并带断珠。
		float tail_len = mix(0.38, 0.82, r.y) * (0.86 + 0.22 * rain);
		float start = head_len * 0.58;
		float tt = (dym - start) / max(tail_len + head_len * 0.42, 0.01);
		float trail = 0.0;
		float trail_gl = 0.0;
		if (tt > 0.0 && tt < 1.0) {
			float sway = 0.020 * sin(tt * 5.6 + r.y * 17.0) * tt;
			float tx = dx - sway;
			float tw = mix(head_r * 0.88, head_r * 0.27, pow(tt, 0.68))
				* (0.88 + 0.20 * sin(tt * 15.0 + r.x * 9.0));
			float twm = max(tw, 0.0012);
			float line = 1.0 - smoothstep(max(twm - aa_m, 0.0), twm + aa_m, abs(tx));
			float pulse = pow(0.5 + 0.5 * sin(tt * (17.0 + 9.0 * r.x) + r.z * 13.0), 3.0);
			float fade = smoothstep(0.0, 0.09, tt) * pow(1.0 - tt, 1.18);
			float body = line * fade * lane_patch * lane_on;
			trail = body * (0.52 + 0.48 * pulse);
			trail_gl = body * (0.40 + 0.60 * pulse);
		}
		mask = max(mask, max(head, trail));
		gloss = max(gloss, max(head_gl, trail_gl));
		heads = max(heads, head);
	}
	return vec3(mask, gloss, heads);
}

// 附着水珠：在斑块内稀疏随机分布大小不一的扁圆珠；返回 (遮罩, 左上高光 + 边缘反光)。
vec3 bead_layer(vec2 p, float scale, float seed, float patch, float density, float elong, float radius_scale) {
	vec2 g = p * scale + vec2(seed * 1.73, seed * 0.47);
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	vec2 h = hash22(id + seed);
	float presence = hash21(id * 2.17 + seed + 13.7);
	float keep = step(presence, patch * density);
	vec2 c = (h - 0.5) * 0.58;
	float size = hash21(id * 1.31 + seed + 5.3);
	float r = mix(0.060, 0.170, pow(size, 2.0)) * radius_scale;
	vec2 q = (f - c) * vec2(1.0, elong);
	float d = length(q);
	float aa = clamp(fwidth(g.x) * 0.62, 0.022, 0.15);
	float m = (1.0 - smoothstep(max(r - aa, 0.0), r + aa, d)) * keep;
	vec2 hp = (f - c + vec2(-r * 0.27, -r * 0.30)) * vec2(1.0, elong);
	float hl = (1.0 - smoothstep(0.0, r * 0.40, length(hp))) * m;
	float rim = smoothstep(0.46, 0.92, d / max(r, 1e-4))
		* (1.0 - smoothstep(0.96, 1.08, d / max(r, 1e-4))) * m;
	return vec3(m, max(hl, rim * 0.42), 0.0);
}

void fragment() {
	float snow_gate = 1.0 - smoothstep(0.03, 0.16, snow_cover);
	float wet = clamp(wet_amount, 0.0, 1.0) * snow_gate;
	if (wet <= 0.01) {
		discard;
	}
	vec3 n = normalize(v_norm);
	// 朝下底面/背雨面不接雨；垂直车漆侧面与朝上车顶接收。
	float exposure = smoothstep(-0.30, 0.02, n.y);
	float gain = smoothstep(0.03, 0.50, wet) * exposure;
	if (gain <= 0.01) {
		discard;
	}
	float rain = clamp(rain_amount, 0.0, 1.0);
	float horiz = smoothstep(0.72, 0.95, abs(n.y));
	vec2 seed_off = vec2(noise_seed * 1.9, noise_seed * 0.7);

	// 侧面/斜面：沿表面的水平切线 + 列车局部高度，长度单位均为米，不读模型 UV。
	vec3 tangent = cross(n, vec3(0.0, 1.0, 0.0));
	float tl = length(tangent);
	tangent = tl > 1e-3 ? tangent / tl : vec3(1.0, 0.0, 0.0);
	vec2 side_p = vec2(dot(v_pos, tangent), v_pos.y);
	float patch_n = fbm2(side_p * vec2(1.55, 1.05) + seed_off);
	float side_lo = 0.52 - rain * 0.11;
	float side_patch = smoothstep(side_lo, side_lo + 0.13, patch_n);
	vec3 f1 = flow_layer(side_p, 3.25, 1.7, time_s, side_patch, rain);
	vec3 f2 = flow_layer(side_p + vec2(0.77, 0.21), 5.15, 8.3, time_s * 1.08, side_patch * 0.92, rain * 0.86);
	float side_flow = max(f1.x, f2.x * 0.88);
	float side_flow_gloss = max(f1.y, f2.y * 0.84);
	float side_flow_head = max(f1.z, f2.z * 0.82);
	float bead_mute = 1.0 - 0.58 * smoothstep(0.04, 0.38, side_flow);
	vec3 sb1 = bead_layer(side_p, 14.0, 2.9, side_patch, 0.08 + 0.13 * rain, 0.88, 1.0);
	vec3 sb2 = bead_layer(side_p + vec2(0.37, 0.21), 7.0, 7.1, side_patch, 0.035 + 0.06 * rain, 0.92, 0.66);
	float side_bead = max(sb1.x, sb2.x) * bead_mute;
	float side_bead_gloss = max(sb1.y, sb2.y) * bead_mute;

	// 车顶/水平面：局部水膜斑块内留稀疏扁圆水珠，不出现规则点阵。
	vec2 top_p = v_pos.xz;
	float top_n = fbm2(top_p * vec2(1.35, 1.55) + seed_off + vec2(4.1, 1.7));
	float top_lo = 0.52 - rain * 0.09 - standing_water * 0.03;
	float top_patch = smoothstep(top_lo, top_lo + 0.13, top_n);
	vec3 tb1 = bead_layer(top_p, 13.0, 4.3, top_patch, 0.09 + 0.14 * rain, 0.94, 1.0);
	vec3 tb2 = bead_layer(top_p * vec2(0.93, 1.05) + vec2(0.41, 0.23), 6.3, 9.7, top_patch * 0.96, 0.04 + 0.07 * rain, 0.97, 0.66);
	float top_bead = max(tb1.x, tb2.x);
	float top_bead_gloss = max(tb1.y, tb2.y);

	// 细流主导侧面，附着水珠做点缀；车顶以水珠/小水膜为主。
	float side_mask = max(side_flow, side_bead * 0.92);
	float side_gloss = max(max(side_flow_gloss, side_flow_head * 0.92), side_bead_gloss * 0.86);
	float top_mask = top_bead * 0.92;
	float top_gloss = top_bead_gloss * 0.86;
	float mask = mix(side_mask, top_mask, horiz) * gain;
	float gloss = clamp(mix(side_gloss, top_gloss, horiz) * gain, 0.0, 1.0);
	if (mask < 0.012) {
		discard;
	}
	// 水本身低反照率：暗色水膜/水头 + 小面积高光，靠低粗糙度与高光表现湿亮，不再像白点贴纸。
	float glint = smoothstep(0.52, 0.94, gloss);
	vec3 col = mix(vec3(0.018, 0.030, 0.045), vec3(0.11, 0.18, 0.25), 0.20 + 0.52 * gloss);
	col = mix(col, vec3(0.55, 0.68, 0.80), glint * 0.68);
	ALBEDO = col;
	ROUGHNESS = mix(0.16, 0.032, gloss);
	SPECULAR = 1.0;
	ALPHA = clamp(mask * (0.70 + 0.18 * rain + 0.14 * gloss), 0.0, 0.92) * (0.60 + 0.40 * wet);
}
