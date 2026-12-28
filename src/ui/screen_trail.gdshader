shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
// 手机端低开销动态模糊 / 视觉暂留。
// 每个像素先用场景深度重建真实世界坐标，再按上一帧相机（视图矩阵 + 垂直 FOV）手工投影回屏幕，
// 得到由“实际距离 + 相机位移”决定的运动矢量：近处大、远处小、消失点归零，没有任何固定屏幕区域。
// 为了让前景掠过后在身后的背景上留下尾迹，沿该像素运动方向再探测 3 个由近到远的深度，
// 取运动最大的那个（近似速度膨胀）。静止时整层隐藏；只有真正运动的像素才做 3 次颜色采样。
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform mat4 prev_view = mat4(1.0);
uniform float prev_focal = 1.4281;
uniform float prev_aspect = 1.7778;
uniform float motion_gain = 1.0;
uniform float max_shift_px = 20.0;
uniform float min_shift_px = 0.35;
uniform vec2 pixel_size = vec2(0.0015625, 0.0027778);

float interleaved_noise(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

vec2 pixel_flow(vec2 uv, mat4 inv_proj, mat4 inv_view) {
	float raw_depth = texture(depth_tex, uv).x;
	if (raw_depth <= 0.00001) {
		return vec2(0.0);
	}
	vec4 view_pos = inv_proj * vec4(uv * 2.0 - 1.0, raw_depth, 1.0);
	view_pos /= view_pos.w;
	vec3 world = (inv_view * vec4(view_pos.xyz, 1.0)).xyz;
	vec3 old_view = (prev_view * vec4(world, 1.0)).xyz;
	float old_w = -old_view.z;
	if (old_w <= 0.0001) {
		return vec2(0.0);
	}
	vec2 old_ndc = vec2(old_view.x * prev_focal / prev_aspect, old_view.y * prev_focal) / old_w;
	vec2 old_uv = old_ndc * 0.5 + 0.5;
	return (uv - old_uv) * motion_gain;
}

void vertex() {
	// 2×2 四边形直接覆盖裁剪空间。
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}

void fragment() {
	mat4 inv_proj = INV_PROJECTION_MATRIX;
	mat4 inv_view = INV_VIEW_MATRIX;
	vec2 best = pixel_flow(SCREEN_UV, inv_proj, inv_view);
	vec2 best_px = best / pixel_size;
	float best_len = length(best_px);
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	if (best_len >= min_shift_px) {
		vec2 dir = best_px / best_len;
		// 朝运动方向由近到远找更近的景物，接住前景扫过背景时留下的残影。
		for (int k = 0; k < 3; k++) {
			float probe_px = k == 0 ? 4.0 : (k == 1 ? 10.0 : 18.0);
			vec2 cand = pixel_flow(SCREEN_UV + dir * probe_px * pixel_size, inv_proj, inv_view);
			float cand_len = length(cand / pixel_size);
			if (cand_len > best_len) {
				best = cand;
				best_len = cand_len;
			}
		}
		best *= min(1.0, max_shift_px / max(best_len, 0.0001));
		// 曝光区间 [0, 1] 的 3 点抖动积分，按真实运动矢量在当前景物后方展开。
		float jitter = interleaved_noise(FRAGCOORD.xy);
		vec3 sum = vec3(0.0);
		float weights = 0.0;
		for (int i = 0; i < 3; i++) {
			float u = i == 0 ? 0.0 : (float(i) + jitter) / 3.0;
			float w = 1.0 - u;
			vec2 p = clamp(SCREEN_UV + best * u, vec2(0.0), vec2(1.0));
			sum += texture(screen_tex, p).rgb * w;
			weights += w;
		}
		col = sum / max(weights, 0.001);
	}
	ALBEDO = col;
	ALPHA = 1.0;
}