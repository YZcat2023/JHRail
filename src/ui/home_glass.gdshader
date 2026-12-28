shader_type canvas_item;
render_mode unshaded;

// 透明液态玻璃（对照 ktiays/GlassExplorer 里 iOS 26 UIGlassEffect 的默认观感）：
// - 玻璃本体不加白色底：不染色、不去饱和、不提亮，中心就是清晰放大的背景；
// - 圆角边缘一圈是厚玻璃倒角：采样点沿法线向玻璃内侧偏移，把背景弯折/拉进边缘；
// - 倒角上只留一圈细亮边（左上受光）和很淡的右下暗边；
// - blur_px 默认为 0（清透）；仅子页面文字面板按需给一点模糊衬底，不是白色蒙层。
// 同时支持 yaw / pitch 透视变形（与 home_content.gdshader 的顶点投影参数一致）。
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform vec2 rect_size = vec2(300.0, 160.0);
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float surface_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float corner_radius = 22.0;
uniform float blur_px = 0.0;
uniform float border_alpha : hint_range(0.0, 1.5) = 0.85;
uniform float sheen_strength : hint_range(0.0, 1.0) = 0.25;
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
uniform float brightness : hint_range(0.0, 2.0) = 1.0;
uniform float emphasis : hint_range(0.0, 1.0) = 0.0;
uniform float yaw = 0.0;
uniform float pitch = 0.0;
uniform float perspective_dist = 520.0;
uniform float refraction_px = 30.0;
uniform float dispersion : hint_range(0.0, 0.5) = 0.0;
uniform float rim_clarity : hint_range(0.0, 1.0) = 1.0;
uniform float lens_zoom : hint_range(0.0, 0.6) = 0.12;
uniform float grain_strength = 0.0;
// 透视动画时的整体收缩系数：保证投影后的梯形始终落在控件矩形内，不被父级裁切。
uniform float fit : hint_range(0.3, 1.0) = 1.0;
// 首页四块作为一个整体参与的透视：顶点在 tile_grid 像素平面上统一旋转并投影到一个消失点。
uniform float group_warp = 0.0;
uniform vec2 group_center = vec2(0.0);
uniform vec2 tile_origin = vec2(0.0);
uniform float group_yaw = 0.0;
uniform float group_pitch = 0.0;
uniform float group_dist = 1000.0;
uniform float group_fit = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float sd_round_box(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - (half_size - vec2(r));
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

vec3 sample_glass(vec2 uv, vec2 px_size) {
	vec3 c = texture(screen_tex, uv).rgb;
	if (blur_px > 0.05) {
		// 只有显式要求衬底的面板才走多环高斯；首页方块 blur_px=0 → 单次清晰采样。
		vec2 px = px_size * blur_px;
		vec3 acc = c * 0.24;
		for (int i = 0; i < 8; i++) {
			float ang = (float(i) + 0.5) * 0.7853981634;
			vec2 dir = vec2(cos(ang), sin(ang));
			acc += texture(screen_tex, uv + dir * px * 0.60).rgb * 0.06;
			acc += texture(screen_tex, uv + dir * px * 1.35).rgb * 0.035;
		}
		c = acc;
	}
	return c;
}

void vertex() {
	vec2 half_size = rect_size * 0.5;
	vec2 q = VERTEX - half_size;
	// 与 home_content.gdshader 一致：先做本块绕圆心的局部倾斜（乘 fit 收缩），再交给整组投影。
	float lcy = cos(yaw);
	float lsy = sin(yaw);
	float lcp = cos(pitch);
	float lsp = sin(pitch);
	vec3 lv = vec3(q.x * lcy, q.y, -q.x * lsy);
	vec3 lv2 = vec3(lv.x, lv.y * lcp - lv.z * lsp, lv.y * lsp + lv.z * lcp);
	float lw = perspective_dist / max(perspective_dist - lv2.z, 1.0);
	vec2 q_local = lv2.xy * lw * fit;
	if (group_warp > 0.5) {
		vec2 g = tile_origin + half_size - group_center + q_local;
		float cy = cos(group_yaw);
		float sy = sin(group_yaw);
		float cp = cos(group_pitch);
		float sp = sin(group_pitch);
		vec3 v = vec3(g.x * cy, g.y, -g.x * sy);
		vec3 v2 = vec3(v.x, v.y * cp - v.z * sp, v.y * sp + v.z * cp);
		float w = group_dist / max(group_dist - v2.z, 1.0);
		vec2 projected = group_center + v2.xy * w * group_fit;
		VERTEX = projected - tile_origin;
	}
}

void fragment() {
	vec2 half_size = rect_size * 0.5;
	vec2 p_screen = (UV - 0.5) * rect_size;
	vec2 p_proj = p_screen / max(fit, 0.3);
	vec2 src = p_proj;

	// 将屏幕像素反投影回平面玻璃坐标（透视变形时使用）。
	if (abs(yaw) > 0.0001 || abs(pitch) > 0.0001) {
		vec3 cam_local = vec3(0.0, 0.0, perspective_dist);
		vec3 ray_local = vec3(p_proj.x, p_proj.y, -perspective_dist);
		float cp = cos(pitch);
		float sp = sin(pitch);
		cam_local = vec3(cam_local.x, cam_local.y * cp + cam_local.z * sp, -cam_local.y * sp + cam_local.z * cp);
		ray_local = vec3(ray_local.x, ray_local.y * cp + ray_local.z * sp, -ray_local.y * sp + ray_local.z * cp);
		float cy = cos(yaw);
		float sy = sin(yaw);
		cam_local = vec3(cam_local.x * cy - cam_local.z * sy, cam_local.y, cam_local.x * sy + cam_local.z * cy);
		ray_local = vec3(ray_local.x * cy - ray_local.z * sy, ray_local.y, ray_local.x * sy + ray_local.z * cy);
		if (abs(ray_local.z) > 0.0001) {
			float t = -cam_local.z / ray_local.z;
			src = cam_local.xy + ray_local.xy * t;
		} else {
			src = vec2(99999.0);
		}
	}

	float dist = sd_round_box(src, half_size, corner_radius);
	float shape = 1.0 - smoothstep(-1.1, 0.9, dist);
	if (shape < 0.002) {
		COLOR = vec4(0.0);
	} else {
		// SDF 法线（有限差分），指向玻璃外侧。
		float eps = 1.0;
		vec2 n = vec2(
			sd_round_box(src + vec2(eps, 0.0), half_size, corner_radius) - sd_round_box(src - vec2(eps, 0.0), half_size, corner_radius),
			sd_round_box(src + vec2(0.0, eps), half_size, corner_radius) - sd_round_box(src - vec2(0.0, eps), half_size, corner_radius));
		n = normalize(n + vec2(1e-5));

		float inset = max(-dist, 0.0);
		float band_h = max(refraction_px * (1.0 + emphasis * 0.25), 0.001);
		float band = 1.0 - clamp(inset / band_h, 0.0, 1.0);
		// 抛物线倒角：斜率在边界处最大（约 0.76），保证采样坐标不翻折（翻折会在边缘出现梳状条纹）。
		float curve = band * band;

		// 中心整体像一块平透镜：只做轻微放大，不改亮度/颜色。
		// 倒角带：采样点沿 -n 向玻璃内侧再偏移，边缘背景被弯折、拉伸进来。
		float zoom = clamp(lens_zoom * (1.0 + emphasis * 0.15), 0.0, 0.6);
		float bend = band_h * curve * 0.36;
		vec2 p_lens = src * (1.0 - zoom) - n * bend;
		vec2 uv;
		if (group_warp > 0.5) {
			// 整组透视已由顶点阶段完成；倒角/透镜偏移直接在当前片元屏幕位置基础上施加。
			uv = SCREEN_UV + (p_lens - src) * SCREEN_PIXEL_SIZE;
		} else {
			vec2 center_uv = SCREEN_UV - p_screen * SCREEN_PIXEL_SIZE;
			uv = center_uv + p_lens * SCREEN_PIXEL_SIZE;
		}
		vec3 bgc_pre = sample_glass(uv, SCREEN_PIXEL_SIZE);
		if (blur_px <= 0.05 && band > 0.01) {
			// 倒角带被强烈拉伸，补一点沿边低通，避免放大后的锯齿条纹。
			vec2 aa = SCREEN_PIXEL_SIZE * (2.5 + band_h * 0.22 * curve);
			vec3 a0 = sample_glass(uv, SCREEN_PIXEL_SIZE);
			vec3 a1 = sample_glass(uv + n * aa, SCREEN_PIXEL_SIZE);
			vec3 a2 = sample_glass(uv + vec2(-n.y, n.x) * aa, SCREEN_PIXEL_SIZE);
			vec3 a3 = sample_glass(uv - vec2(-n.y, n.x) * aa, SCREEN_PIXEL_SIZE);
			float w = band * 0.75;
			bgc_pre = mix(a0, (a0 + a1 + a2 + a3) * 0.25, w);
		}

		vec3 bgc = bgc_pre;
		if (blur_px > 0.05) {
			if (dispersion > 0.0001) {
				vec2 ca = n * bend * dispersion * rim_clarity * SCREEN_PIXEL_SIZE;
				bgc = vec3(
					sample_glass(uv + ca, SCREEN_PIXEL_SIZE).r,
					sample_glass(uv, SCREEN_PIXEL_SIZE).g,
					sample_glass(uv - ca, SCREEN_PIXEL_SIZE).b);
			} else {
				bgc = sample_glass(uv, SCREEN_PIXEL_SIZE);
			}
		}

		// 调色：默认为恒等（无白底、无灰化）；tint.a 只在内容面板上作为可读性烟色衬底。
		float luma = dot(bgc, vec3(0.2126, 0.7152, 0.0722));
		bgc = mix(vec3(luma), bgc, 1.0 - desaturate) * brightness;
		float mix_amt = clamp(tint.a + emphasis * tint.a * 0.15, 0.0, 1.0);
		vec3 col = mix(bgc, tint.rgb, mix_amt);

		// 倒角高光：左上受光的柔和内辉 + 极细亮边；右下只压一点点暗边。
		vec2 light_dir = normalize(vec2(-0.55, -0.85));
		float facing = clamp(dot(n, light_dir), 0.0, 1.0);
		float opp = clamp(dot(n, -light_dir), 0.0, 1.0);
		float glow = pow(band, 2.5) * pow(facing, 1.6);
		float gain = (1.0 + emphasis * 0.35);
		col += glow * (sheen_strength * 0.30 + emphasis * 0.10) * gain * vec3(1.0, 0.985, 0.96);
		col *= 1.0 - pow(band, 2.5) * opp * 0.22 * gain;

		float rim_w = max(1.6, min(rect_size.x, rect_size.y) * 0.0042);
		float hair = smoothstep(-rim_w, -0.35, dist);
		float rim_gain = border_alpha * gain;
		float hi = hair * (0.30 + 0.70 * pow(facing, 1.3));
		col = mix(col, vec3(1.0, 0.995, 0.985), clamp(hi * 0.90 * rim_gain, 0.0, 0.94));
		float dark_rim = hair * pow(opp, 1.5);
		col *= 1.0 - clamp(dark_rim * 0.18 * rim_gain, 0.0, 0.30);

		if (grain_strength > 0.0) {
			float grain = (hash21(floor(src + half_size) + vec2(3.0, 7.0)) - 0.5) * grain_strength;
			col += grain;
		}

		COLOR = vec4(col, shape * clamp(surface_alpha + emphasis * 0.0, 0.0, 1.0));
	}
}
