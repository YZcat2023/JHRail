shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;
// 建筑/景物近景细流：
//  - 曲线由局部米制坐标固定，不随时间横移；
//  - 每条流线从当前网格上边界向下边界推进，到网格边缘才收尾，不再用 1 米短周期在中段截断；
//  - 水膜主要由法线扰动显形：同一组扰动法线折射屏幕中已绘制表面，并交给 PBR 的 NORMAL
//    计算很淡的环境反射/高光；不涂底色，不画白点或深色水底。

uniform float flow = 0.0;
uniform float clock_s = 0.0;
uniform vec2 near_range = vec2(12.0, 20.0);
// 当前网格局部 Y 的最小/最大值（由 PropMeshFactory / SceneryGenerator 写入）。
uniform vec2 runoff_y_bounds = vec2(-2.0, 2.0);
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;

varying vec3 relative_pos;
varying vec3 local_m;
varying vec3 world_n;
varying float v_top_m;
varying float v_span_m;

void vertex() {
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	local_m = VERTEX * sc;
	float y0 = runoff_y_bounds.x;
	float y1 = runoff_y_bounds.y;
	float span_l = y1 - y0;
	if (span_l < 1e-4 || span_l > 120.0) {
		y0 = -2.0;
		y1 = 2.0;
		span_l = 4.0;
	}
	v_top_m = y1 * sc.y;
	v_span_m = span_l * sc.y;
	relative_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	world_n = MODEL_NORMAL_MATRIX * NORMAL;
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (flow <= 0.001 || length(relative_pos) > near_range.y + 22.0) {
		POSITION.z = -abs(POSITION.w);
	}
}

vec3 random_lane(float id) {
	vec3 p = fract(vec3(id) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}

void fragment() {
	// 先在控制流分叉/discard 之前求屏幕空间导数。
	float u = dot(local_m.xz, vec2(0.873, 0.719)) * 8.0;
	float aa_m = clamp(fwidth(u) * 0.125, 0.0008, 0.022);
	float dist = length(relative_pos);
	vec3 n = normalize(world_n);
	float span = v_span_m;
	float d = v_top_m - local_m.y;
	// 车体有 4.78° 超高，世界法线 y 会到 -0.08；阈值留出侧倾余量，不把车身侧面整片剔除。
	float side_ok = smoothstep(-0.28, -0.04, n.y) * (1.0 - smoothstep(0.94, 0.994, n.y));
	float gain = sqrt(max(flow, 0.0)) * (1.0 - smoothstep(near_range.x, near_range.y, dist)) * side_ok;
	if (dist >= near_range.y || n.y < -0.28 || n.y > 0.994 || flow <= 0.001
		|| span < 0.12 || d < -0.03 || d > span + 0.03) {
		discard;
	}

	float y = local_m.y;
	float base_id = floor(u);
	vec4 best = vec4(0.0);
	for (int k = -1; k <= 1; k++) {
		float lid = base_id + float(k);
		vec3 r = random_lane(lid + 47.0);
		float lane_on = step(r.z, 0.24 + 0.34 * flow);
		if (lane_on < 0.5) {
			continue;
		}
		// 静态曲线：弯曲只取决于高度 y 与本水道随机相位，不随时间横移。
		float phase0 = r.x * 6.2831853;
		float center_u = lid + 0.5 + (r.x - 0.5) * 0.40
			+ (0.10 + 0.10 * r.y) * sin(y * (2.10 + 0.90 * r.x) + phase0)
			+ 0.04 * sin(y * 6.5 + phase0 * 2.1);
		float dx_m = (u - center_u) * 0.125;

		float speed = mix(0.50, 0.95, r.x) * (0.74 + 0.36 * flow);
		float move_t = span / max(speed, 0.05);
		float drain_t = mix(0.80, 1.85, r.y);
		float period = move_t + drain_t;
		float stagger = fract(lid * 0.6180339) * period;
		float wave = mod(clock_s + stagger + r.x * period, period);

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
		float head_r = mix(0.0028, 0.0054, r.x) * (0.88 + 0.20 * flow) * 1.8;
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
		float m = line * tail_fade * lane_on * (0.60 + 0.40 * rel);
		if (m > best.x) {
			float side = clamp(dx_m / max(w_m, 0.0009), -1.0, 1.0);
			best = vec4(m, side, rel, grow);
		}
	}
	float mask = best.x * gain;
	if (mask < 0.010) {
		discard;
	}

	vec3 down_dir = vec3(0.0, -1.0, 0.0);
	vec3 flow_dir = down_dir - n * dot(down_dir, n);
	float fd_len = length(flow_dir);
	flow_dir = fd_len > 1e-3 ? flow_dir / fd_len : vec3(0.0, -1.0, 0.0);
	vec3 tangent = cross(n, vec3(0.0, 1.0, 0.0));
	float tl = length(tangent);
	tangent = tl > 1e-3 ? tangent / tl : vec3(1.0, 0.0, 0.0);
	// 法线扰动是主形：横向椭圆截面 + 流向坡度。
	vec3 nw = normalize(n + tangent * (best.y * 1.30) + flow_dir * ((best.z - 0.5) * 0.22));

	// 法线主导：同一组扰动法线同时驱动
	//  1) 折射屏幕里已画好的墙面/表面（主形）；
	//  2) 交给 PBR 的 NORMAL 计算很淡的环境反射/高光（辅助）。
	// 不涂底色，不画白点或深色水底。
	NORMAL = mat3(VIEW_MATRIX) * nw;
	vec3 base_v = normalize(mat3(VIEW_MATRIX) * n);
	vec3 pert_v = normalize(NORMAL);
	vec2 refr = (pert_v.xy - base_v.xy) * 0.010;
	vec3 bg = texture(screen_tex, SCREEN_UV + refr).rgb;

	ALBEDO = vec3(0.0);
	EMISSION = bg;
	METALLIC = 0.0;
	ROUGHNESS = 0.05;
	SPECULAR = 0.85;
	ALPHA = clamp(mask * 0.30, 0.0, 0.30);
}
