shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
// 车辆外蒙皮 / 拖车漆面的雨水层：
//  - 仅挂在车漆材质上，不铺到胶条、风口、设备件或转向架；
//  - 用统一的列车局部米制坐标，不依赖各零件 UV 或局部轴；
//  - 流水线固定：每条流线是一条不随时间横移的静态曲线，水头只沿曲线向下缘推进，
//    抵达当前网格的下边界后才从上游逐渐收细；每条网格的上下边界由普通 uniform（flow_bounds，
//    按网格专属材质写入）给出，因此水痕不会在模型中部截断，只会停在真实的网格边缘；
//  - 水膜显形以法线扰动为主：同一组扰动法线折射屏幕里已绘制的车漆/接缝，并交给 PBR 的 NORMAL
//    按曲率反射环境（很淡的辅助高光）；不涂底色，不画白色高光点或深色水底。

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
uniform float vehicle_speed_signed = 0.0;
// x = 当前网格在车体局部坐标系中的最低 y，y = 最高 y。
uniform vec4 flow_bounds = vec4(0.0, 4.4, 0.0, 0.0);
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;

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

// 固定流线。返回 (遮罩, 横向法线斜率, 沿流向进度 0..1, 是否仍在生长)。
// p.x 为沿表面的水平米制坐标，p.y 为车体局部高度（米）。
// 曲线中心只取决于 y 与水道编号，不随 time 平移；水头从 mesh_top 向下推进，
// d_head 达到 mesh_bottom 之前不封口，到达边缘后才让 d_tail 从上往下追着收细。
vec4 flow_layer(vec2 p, float lane_scale, float seed, float t, float rain, vec2 bounds, float aa_m) {
	float span = bounds.y - bounds.x;
	if (span < 0.10) {
		return vec4(0.0);
	}
	float y = p.y;
	float d = bounds.y - y;
	if (d < -0.03 || d > span + 0.03) {
		return vec4(0.0);
	}
	float u = p.x * lane_scale;
	float base_id = floor(u);
	vec4 best = vec4(0.0);
	for (int k = -1; k <= 1; k++) {
		float lid = base_id + float(k);
		vec3 r = rand3(lid * 1.37 + seed * 17.0);
		float lane_on = step(r.z, 0.30 + 0.36 * rain);
		if (lane_on < 0.5) {
			continue;
		}
		// 静态弯折：只跟高度和该条水道有关，与时间无关。
		float phase0 = r.x * 6.2831853;
		float center_m = (lid + 0.5 + (r.x - 0.5) * 0.42) / lane_scale
			+ (0.023 + 0.021 * r.y) * sin(y * (2.15 + 0.95 * r.x) + phase0)
			+ 0.008 * sin(y * 6.7 + phase0 * 2.3);
		float dx_m = p.x - center_m;

		float speed = mix(0.55, 1.05, r.x) * (0.72 + 0.40 * rain);
		float move_t = span / max(speed, 0.05);
		float drain_t = mix(0.75, 1.9, r.y);
		float period = move_t + drain_t;
		float stagger = fract(lid * 0.6180339) * period;
		float wave = mod(t + stagger + r.x * period, period);

		float d_tail = 0.0;
		float d_head = 0.0;
		float grow = 1.0;
		if (wave < move_t) {
			d_head = wave * speed;
		} else {
			grow = 0.0;
			d_head = span;
			float dr = clamp((wave - move_t) / max(drain_t, 0.01), 0.0, 1.0);
			d_tail = dr * span;
		}
		if (d < d_tail - 0.05 || d > d_head + 0.03) {
			continue;
		}
		float rel = clamp((d - d_tail) / max(d_head - d_tail, 1e-3), 0.0, 1.0);
		float head_r = mix(0.0032, 0.0060, r.x) * (0.88 + 0.20 * rain) * 1.8;
		float w_m = head_r * (0.17 + 0.83 * pow(rel, 0.68));
		float cap = 1.0;
		if (grow > 0.5 && d_head < span - 0.05) {
			float cap_len = head_r * 1.4;
			float e = d_head - d;
			if (e < cap_len) {
				float cs = 1.0 - clamp(e / cap_len, 0.0, 1.0);
				cap = sqrt(max(0.0, 1.0 - cs * cs));
			}
		}
		w_m *= cap;
		float line = 1.0 - smoothstep(max(w_m - aa_m, 0.0), w_m + aa_m, abs(dx_m));
		float tail_fade = smoothstep(0.0, 0.025, d - d_tail);
		// 后段收细并变淡，前段保留完整截面；不叠加白色亮斑。
		float m = line * tail_fade * lane_on * (0.60 + 0.40 * rel);
		if (m > best.x) {
			float side = clamp(dx_m / max(w_m, 0.0009), -1.0, 1.0);
			best = vec4(m, side, rel, grow);
		}
	}
	return best;
}

// 静态附着水珠：只返回圆形遮罩和球面法线斜率，不再画白点或深色圆底。
// 返回 (遮罩, 横向法线斜率, 纵向法线斜率, 0)。
vec4 bead_layer(vec2 p, float scale, float seed, float patch, float density, float elong, float radius_scale, float aa_px) {
	vec2 g = p * scale + vec2(seed * 1.73, seed * 0.47);
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	vec2 h = hash22(id + seed);
	float presence = hash21(id * 2.17 + seed + 13.7);
	float keep = step(presence, patch * density);
	vec2 c = (h - 0.5) * 0.58;
	float size = hash21(id * 1.31 + seed + 5.3);
	float r = mix(0.026, 0.074, pow(size, 2.0)) * radius_scale;
	vec2 q = (f - c) * vec2(1.0, elong);
	float d = length(q);
	float aa = clamp(aa_px * scale * 0.62, 0.018, 0.12);
	float m = (1.0 - smoothstep(max(r - aa, 0.0), r + aa, d)) * keep;
	vec2 n2 = (q / max(r, 1e-4)) * clamp(1.0 - d / max(r, 1e-4), 0.0, 1.0);
	return vec4(m, clamp(n2.x, -0.95, 0.95), clamp(n2.y, -0.95, 0.95), 0.0);
}

vec4 pick_layer(vec4 a, vec4 b) {
	return (b.x > a.x) ? b : a;
}

void fragment() {
	float snow_gate = 1.0 - smoothstep(0.03, 0.16, snow_cover);
	float wet = clamp(wet_amount, 0.0, 1.0) * snow_gate;
	vec3 nc = normalize(v_norm);
	float exposure = smoothstep(-0.30, 0.02, nc.y);
	float gain = smoothstep(0.03, 0.50, wet) * exposure;
	float rain = clamp(rain_amount, 0.0, 1.0);
	float horiz = smoothstep(0.70, 0.94, abs(nc.y));
	vec2 seed_off = vec2(noise_seed * 1.9, noise_seed * 0.7);

	// 侧面/斜面：切线取水平，外法线保持模型真实法线，再做水膜法线扰动。
	vec3 tangent_l = cross(nc, vehicle_up);
	float tl = length(tangent_l);
	tangent_l = tl > 1e-3 ? tangent_l / tl : vehicle_right;
	vec3 up_l_raw = vehicle_up - nc * dot(vehicle_up, nc);
	float ul = length(up_l_raw);
	vec3 up_l = ul > 1e-3 ? up_l_raw / ul : vehicle_fwd;
	// 曲线只跟车体局部坐标绑定，不随车速或时间横移；速度只影响沿重力方向的推进快慢。
	vec2 side_p = vec2(dot(v_pos, tangent_l), v_pos.y);

	// 所有屏幕空间导数必须在任何 discard 之前求值。
	float fw_side = fwidth(side_p.x);
	float fw_top_x = fwidth(v_pos.x);
	float fw_top_y = fwidth(v_pos.z);
	float side_aa = clamp(fw_side, 0.0004, 0.12);
	// 流线不取噪声斑块门控，避免中途被截断；只靠每条水道的静态开关控制疏密。
	vec4 f1 = flow_layer(side_p, 3.25, 1.7, time_s, rain, flow_bounds.xy, clamp(side_aa / 3.25, 0.0008, 0.022));
	vec4 f2 = flow_layer(side_p + vec2(0.77, 0.0), 5.15, 8.3, time_s * 1.08, rain * 0.86, flow_bounds.xy, clamp(side_aa / 5.15, 0.0008, 0.022));
	vec4 side_flow = pick_layer(f1, vec4(f2.x * 0.86, f2.y, f2.z, f2.w));

	// 附着水珠：静态分布，仅作细流之间的点缀。
	float patch_n = fbm2(side_p * vec2(1.55, 1.05) + seed_off);
	float side_lo = 0.52 - rain * 0.11;
	float side_patch = smoothstep(side_lo, side_lo + 0.13, patch_n);
	vec4 sb1 = bead_layer(side_p, 14.0, 2.9, side_patch, 0.045 + 0.085 * rain, 0.92, 1.0, side_aa);
	vec4 sb2 = bead_layer(side_p + vec2(0.37, 0.21), 7.3, 7.1, side_patch, 0.020 + 0.040 * rain, 0.95, 0.64, side_aa);
	vec4 side_bead = pick_layer(sb1, sb2);

	// 车顶/水平面：只留稀疏静态水珠，同样由球面法线显形。
	vec2 top_p = v_pos.xz;
	float top_n = fbm2(top_p * vec2(1.35, 1.55) + seed_off + vec2(4.1, 1.7));
	float top_lo = 0.52 - rain * 0.09 - standing_water * 0.03;
	float top_patch = smoothstep(top_lo, top_lo + 0.13, top_n);
	vec4 tb1 = bead_layer(top_p, 13.5, 4.3, top_patch, 0.055 + 0.105 * rain, 0.95, 1.0, max(fw_top_x, fw_top_y));
	vec4 tb2 = bead_layer(top_p * vec2(0.93, 1.05) + vec2(0.41, 0.23), 6.6, 9.7, top_patch * 0.96, 0.025 + 0.050 * rain, 0.97, 0.64, max(fw_top_x, fw_top_y));
	vec4 top_bead = pick_layer(tb1, tb2);

	// 法线扰动是主要显形：细流横向椭球截面 + 轻微流向坡度；水珠是球冠法线。
	vec3 n_side = normalize(nc
		+ tangent_l * (side_flow.y * 0.80 * side_flow.x + side_bead.y * 0.50 * side_bead.x)
		+ up_l * (side_bead.z * 0.50 * side_bead.x + (side_flow.z - 0.5) * 0.14 * side_flow.x));
	vec3 n_top = normalize(nc
		+ vehicle_right * (top_bead.y * 0.48 * top_bead.x)
		+ vehicle_fwd * (top_bead.z * 0.48 * top_bead.x));
	vec3 n_local = normalize(mix(n_side, n_top, horiz));
	vec3 n_world = normalize(vehicle_right * n_local.x + vehicle_up * n_local.y + vehicle_fwd * n_local.z);

	float side_mask = max(side_flow.x, side_bead.x * 0.90);
	float top_mask = top_bead.x * 0.90;
	float mask = mix(side_mask, top_mask, horiz) * gain;

	if (wet <= 0.01 || gain <= 0.01 || mask < 0.010) {
		discard;
	}

	// 法线主导：同一组扰动法线同时驱动两件事——
	//  1) 折射屏幕里已画好的车漆/接缝/反光（主形）；
	//  2) 交给 PBR 的 NORMAL，让水膜按曲率反射环境（很淡的辅助高光）。
	// 不涂底色、不画白点或深色水底。
	NORMAL = mat3(VIEW_MATRIX) * n_world;
	vec3 base_view = normalize(mat3(VIEW_MATRIX) * (vehicle_right * nc.x + vehicle_up * nc.y + vehicle_fwd * nc.z));
	vec3 pert_view = normalize(NORMAL);
	vec2 refr = (pert_view.xy - base_view.xy) * 0.010;
	vec3 bg = texture(screen_tex, SCREEN_UV + refr).rgb;
	ALBEDO = vec3(0.0);
	EMISSION = bg;
	METALLIC = 0.0;
	ROUGHNESS = 0.04;
	SPECULAR = 0.85;
	ALPHA = clamp(mask * 0.30, 0.0, 0.30) * (0.55 + 0.42 * wet);
}
