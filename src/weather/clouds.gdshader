shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;
// 写实程序化云层：梯度噪声 FBM（逐八度旋转去掉轴向格纹）+ 域扭曲；覆盖率只决定云量。
// 受光用“沿太阳方向的密度差”连续计算，厚度与羽化都是平滑函数，不设硬阈值，
// 避免云边像剪纸色块、云体像两色平涂的卡通感；阴雨时整片天空铺成柔和灰幕。

uniform float coverage : hint_range(0.0, 1.0) = 0.4;
uniform vec3 cloud_light : source_color = vec3(0.80, 0.80, 0.80);
uniform vec3 cloud_dark : source_color = vec3(0.42, 0.45, 0.50);
uniform vec3 horizon_color : source_color = vec3(0.50, 0.56, 0.64);
uniform float time_offset = 0.0;
uniform vec3 wind_dir = vec3(1.0, 0.0, 0.35);
uniform vec3 sun_dir = vec3(0.3, 0.6, 0.4);

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 345.45));
	p += dot(p, p + 34.345);
	return fract(p.x * p.y);
}

vec2 grad2(vec2 p) {
	float h = hash21(p) * 6.2831853;
	return vec2(cos(h), sin(h));
}

float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = dot(grad2(i), f);
	float b = dot(grad2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
	float c = dot(grad2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
	float d = dot(grad2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 6; i++) {
		v += a * gnoise(p);
		p = rot * p * 2.02 + vec2(13.7, 4.1);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float cov = clamp(coverage, 0.0, 1.0);
	vec2 uv = world_pos.xz * 0.00062;
	vec2 wdir = normalize(wind_dir.xz + vec2(0.0001));
	vec2 flow = wdir * time_offset * 0.0014;

	// 伪视差：视线在云层平面上的剪切，让云团有前后层次而不是一张平贴纸
	vec3 to_cam = CAMERA_POSITION_WORLD - world_pos;
	vec2 par = (to_cam.xz / max(abs(to_cam.y), 1.0)) * 0.010;

	vec2 p_low = uv + flow;
	vec2 p_high = uv * 2.4 + flow * 1.5 + par * 1.4 + vec2(4.7, 2.1);

	// 大尺度域扭曲：云边卷成絮状
	vec2 warp = vec2(
		fbm(p_low * 1.05 + flow * 0.3 + vec2(0.0, 1.7)),
		fbm(p_low * 1.05 + flow * 0.3 + vec2(5.2, 1.3))
	);
	float base = fbm(p_low * 1.05 + warp * 0.85);
	float detail = fbm(p_high * 2.2 + warp * 0.45);
	float d = base + detail * 0.10;

	// 覆盖率 → 密度阈值与羽化宽度（少量云只在少数高值区成团，阴天整片铺开）
	float cov_low = smoothstep(0.02, 0.50, cov);
	float cov_high = smoothstep(0.42, 1.0, cov);
	float th = mix(0.10, -0.06, cov_low);
	th = mix(th, -0.52, cov_high);
	float soft = mix(0.26, 0.42, cov);
	float a = smoothstep(th, th + soft, d);
	a = max(a, smoothstep(0.45, 0.95, cov) * 0.86);

	// 光学厚度（0 薄边 → 1 云芯），连续无阶跃
	float thick = clamp((d - th) / 0.55, 0.0, 1.0);

	// 朝太阳方向取偏移密度并与当前密度比较：迎光侧自然发亮、背光厚处柔和压暗
	vec2 sdir = normalize(sun_dir.xz + vec2(0.0001)) * 0.16 * (0.6 + 0.6 * cov);
	float d_sun = fbm((p_low + sdir) * 1.05 + warp * 0.85);
	float lit = clamp(0.5 + (d_sun - base) * 2.6, 0.0, 1.0);

	// 逆光看太阳时的前向散射：云边透光
	vec3 view_dir = normalize(world_pos - CAMERA_POSITION_WORLD);
	float forward = pow(clamp(dot(view_dir, normalize(sun_dir + vec3(0.0, 0.0001, 0.0))), 0.0, 1.0), 5.0);

	float shade = clamp(0.30 + (1.0 - thick) * 0.36 + lit * 0.34, 0.0, 1.0);
	vec3 col = mix(cloud_dark, cloud_light, shade);
	col += cloud_light * forward * (1.0 - thick * 0.6) * 0.16;

	// 远处云底被大气透视冲淡，向地平线融入雾色
	float r = length(world_pos.xz - CAMERA_POSITION_WORLD.xz);
	col = mix(col, horizon_color, smoothstep(1500.0, 11000.0, r) * 0.85);
	float fade = 1.0 - smoothstep(15000.0, 29000.0, r);

	ALBEDO = col;
	// 低覆盖率（晴天 0.04）几乎不留白纱，避免整片蓝天被压低饱和度；随云量增加再出现絮状云
	ALPHA = clamp(a * fade, 0.0, 1.0) * smoothstep(0.035, 0.22, cov);
}
