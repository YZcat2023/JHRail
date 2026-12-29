shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
// 手机端低开销动态模糊 / 视觉暂留。
// 用深度重建每个像素的真实世界位置，再投回上一帧相机，得到按实际距离缩放的运动矢量。
// 范围不是整屏或固定外圈：传入列车模型的真实世界包围盒（列车局部空间），只对包围盒及其
// range_inner..range_outer 米范围内的世界景物生效；远处的山、田、其它区域保持清晰。
// 包围盒内的像素属于车体，按车体上一帧位姿重投影：追车视角车体相对相机静止 → 清晰；
// 自由视角相机不动而车在跑 → 只有车体产生拖影。静止时整层隐藏，运动像素最多 3 次颜色采样。
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform mat4 prev_view = mat4(1.0);
uniform float prev_focal = 1.4281;
uniform float prev_aspect = 1.7778;
uniform float motion_gain = 1.0;
uniform float max_shift_px = 20.0;
uniform float min_shift_px = 0.35;
uniform vec2 pixel_size = vec2(0.0015625, 0.0027778);
uniform float use_train = 0.0;
// 1 = 跟车/环绕/车内：车体一律不参与暂留，旋转模型时车体保持锐利；0 = 自由视角/路边：车体按自身+相机相对运动模糊。
// Follow mode: discard the entire post-process fragment over each car.
uniform int protected_count = 0;
uniform vec4 protected_rects[64];
uniform float lock_train = 0.0;
uniform mat4 train_inv = mat4(1.0);
uniform mat4 prev_train = mat4(1.0);
uniform vec3 box_min = vec3(0.0);
uniform vec3 box_max = vec3(0.0);
uniform float range_inner = 12.0;
uniform float range_outer = 42.0;

float interleaved_noise(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

vec3 pixel_flow(vec2 uv, mat4 inv_proj, mat4 inv_view) {
	float raw_depth = texture(depth_tex, uv).x;
	if (raw_depth <= 0.00001) {
		return vec3(0.0);
	}
	vec4 view_pos = inv_proj * vec4(uv * 2.0 - 1.0, raw_depth, 1.0);
	view_pos /= view_pos.w;
	vec3 world = (inv_view * vec4(view_pos.xyz, 1.0)).xyz;
	vec3 old_world = world;
	float mask = 1.0;
	float body = 0.0;
	if (use_train > 0.5) {
		vec3 local = (train_inv * vec4(world, 1.0)).xyz;
		vec3 nearest = clamp(local, box_min, box_max);
		float body_dist = length(local - nearest);
		mask = 1.0 - smoothstep(range_inner, range_outer, body_dist);
		if (body_dist < 0.001) {
			body = 1.0;
			if (lock_train > 0.5) {
				return vec3(0.0, 0.0, body);
			}
			// 自由视角：车体像素按车体上一帧位姿 + 上一帧相机重投影；相机不动车在跑时由车体自身运动产生拖影。
			old_world = (prev_train * vec4(local, 1.0)).xyz;
		}
		if (mask <= 0.0001) {
			return vec3(0.0);
		}
	}
	vec3 old_view = (prev_view * vec4(old_world, 1.0)).xyz;
	float old_w = -old_view.z;
	if (old_w <= 0.0001) {
		return vec3(0.0);
	}
	vec2 old_ndc = vec2(old_view.x * prev_focal / prev_aspect, old_view.y * prev_focal) / old_w;
	// SCREEN_UV 的 Y 向下，NDC 的 Y 向上：Y 必须翻转，否则竖向运动/消失点方向会上下颠倒。
	vec2 old_uv = vec2(old_ndc.x * 0.5 + 0.5, 0.5 - old_ndc.y * 0.5);
	return vec3((uv - old_uv) * motion_gain * mask, body);
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}

bool protected_uv(vec2 uv) {
	for (int i = 0; i < protected_count; i++) {
		vec4 rect = protected_rects[i];
		if (all(greaterThanEqual(uv, rect.xy)) && all(lessThanEqual(uv, rect.zw))) {
			return true;
		}
	}
	return false;
}

void fragment() {
	if (protected_uv(SCREEN_UV)) discard;
	mat4 inv_proj = INV_PROJECTION_MATRIX;
	mat4 inv_view = INV_VIEW_MATRIX;
	vec3 center_flow = pixel_flow(SCREEN_UV, inv_proj, inv_view);
	vec2 best = center_flow.xy;
	vec2 best_px = best / pixel_size;
	float best_len = length(best_px);
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	if (best_len >= min_shift_px) {
		vec2 dir = best_px / best_len;
		// 朝运动方向由近到远探测，接住前景扫过附近背景时留下的残影。
		for (int k = 0; k < 3; k++) {
			float probe_px = k == 0 ? 6.0 : (k == 1 ? 22.0 : 60.0);
			vec3 probe = pixel_flow(SCREEN_UV + dir * probe_px * pixel_size, inv_proj, inv_view);
			if (probe.z != center_flow.z) continue;
			vec2 cand = probe.xy;
			float cand_len = length(cand / pixel_size);
			if (cand_len > best_len && dot(cand, best) > 0.0) {
				best = cand;
				best_len = cand_len;
			}
		}
		best *= min(1.0, max_shift_px / max(best_len, 0.0001));
		float jitter = interleaved_noise(FRAGCOORD.xy);
		vec3 sum = vec3(0.0);
		float weights = 0.0;
		// 5 点抖动曝光积分：长拖影也平滑，不出现 3 个离散重影。
		for (int i = 0; i < 5; i++) {
			float u = i == 0 ? 0.0 : (float(i) + jitter) / 5.0;
			float w = 1.0 - u * 0.8;
			vec2 p = clamp(SCREEN_UV + best * u, vec2(0.0), vec2(1.0));
			// Never drag a train pixel along the scenery vector.
			if (i > 0 && protected_uv(p)) break;
			if (use_train > 0.5 && center_flow.z < 0.5 && i > 0 && pixel_flow(p, inv_proj, inv_view).z > 0.5) continue;
			sum += texture(screen_tex, p).rgb * w;
			weights += w;
		}
		col = sum / max(weights, 0.001);
	}
	ALBEDO = col;
	ALPHA = 1.0;
}
