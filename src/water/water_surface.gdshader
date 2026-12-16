shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

// JHRail 水系水面（湖泊 + 河流共用，写实风）。
// - terrain_height_tex：R32F 归一化高度（0=terrain_h_min，1=terrain_h_max），解码出真实水深；
// - lake_mask_tex：R8 湖泊连通域掩码，限制湖面只在湖盆内显示；
// - 风浪/拍岸波由 WaterBody.metrics 的风浪指标驱动，河流 UV2 存流向并叠加顺流波列；
// - 水体用 Beer-Lambert 透射 + 散射（浑浊度控制吸收与散射色），Fresnel 混合程序化天空反射，
//   Blinn 高光 + 微法线碎闪产生波光粼粼，浅水处半透明露出真实湖底，岸线渐隐，薄泡沫仅贴岸。

uniform sampler2D terrain_height_tex : filter_linear, repeat_disable;
uniform sampler2D lake_mask_tex : filter_linear, repeat_disable;
uniform float world_half = 90.0;
uniform float terrain_h_min = -12.0;
uniform float terrain_h_max = 12.0;
uniform float water_level = -1.5;
uniform float water_y = -1.5;
uniform float use_lake_mask = 0.0;
uniform float body_seed = 1.0;

uniform float wave_height = 0.05;
uniform float wavelength = 6.0;
uniform float wind01 = 0.3;
uniform float wind_speed = 5.0;
uniform vec2 wind_dir = vec2(0.47, 0.88);
uniform float flow_speed = 0.0;
uniform float bank_speed = 1.5;
uniform float bank_amplitude = 0.06;
uniform float bank_frequency = 0.4;
uniform float sparkle = 0.3;
uniform float turbidity = 0.18;

uniform vec3 sun_dir = vec3(-0.28, 0.56, 0.78);
uniform vec3 sun_color = vec3(1.0, 0.88, 0.72);
uniform float daylight = 1.0;
uniform vec3 camera_world_pos = vec3(0.0, 60.0, 90.0);
uniform vec3 fog_color = vec3(0.72, 0.79, 0.88);
uniform float fog_density = 0.0018;

varying vec2 v_world_xz;
varying vec2 v_flow_dir;
varying vec3 v_world_pos;

const float PI_F = 3.14159265359;
const float TAU_F = 6.28318530718;
const float GRAV = 9.81;

vec2 rot2(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float sample_terrain_h(vec2 p) {
	vec2 uv = clamp((p + world_half) / (2.0 * world_half), vec2(0.0), vec2(1.0));
	return mix(terrain_h_min, terrain_h_max, texture(terrain_height_tex, uv).r);
}

float sample_lake_mask(vec2 p) {
	if (use_lake_mask < 0.5) {
		return 1.0;
	}
	vec2 uv = clamp((p + world_half) / (2.0 * world_half), vec2(0.0), vec2(1.0));
	return texture(lake_mask_tex, uv).r;
}

float vertex_wave(vec2 p, vec2 fd_raw) {
	vec2 wd = normalize(wind_dir + vec2(0.0001, 0.0001));
	float k = TAU_F / max(wavelength, 0.5);
	float omega = sqrt(GRAV * k);
	float ph = body_seed * 0.37;
	float h = 0.40 * sin(dot(rot2(wd, -0.46), p) * k - omega * TIME + ph);
	h += 0.25 * sin(dot(rot2(wd, 0.31), p) * k * 1.63 - omega * sqrt(1.63) * TIME + ph + 1.3);
	h += 0.17 * sin(dot(rot2(wd, -0.14), p) * k * 2.31 - omega * sqrt(2.31) * TIME + ph + 2.4);
	h += 0.10 * sin(dot(rot2(wd, 0.72), p) * k * 3.40 - omega * sqrt(3.40) * TIME + ph + 3.7);
	float flow_w = smoothstep(0.05, 2.0, flow_speed);
	if (flow_w > 0.001 && length(fd_raw) > 0.01) {
		vec2 fd = normalize(fd_raw);
		float fk = TAU_F / (1.9 + 0.35 * flow_speed);
		float fo = fk * flow_speed * 1.15;
		float fh = 0.58 * sin(dot(fd, p) * fk - fo * TIME + ph + 1.7);
		fh += 0.30 * sin(dot(rot2(fd, 0.35), p) * fk * 1.82 - fo * 1.15 * TIME + ph + 0.9);
		fh += 0.12 * sin(dot(rot2(fd, -0.22), p) * fk * 3.05 - fo * 1.45 * TIME + ph + 2.6);
		float mixw = 0.35 + 0.45 * flow_w;
		h = h * (1.0 - 0.45 * mixw) + fh * mixw;
	}
	return h * wave_height * 0.55;
}

void swell_and_flow(vec2 p, out float h, out vec2 grad) {
	h = 0.0;
	grad = vec2(0.0);
	vec2 wd = normalize(wind_dir + vec2(0.0001, 0.0001));
	float k = TAU_F / max(wavelength, 0.5);
	float omega = sqrt(GRAV * k);
	float ph = body_seed * 0.37;

	vec2 d1 = rot2(wd, -0.46);
	float t1 = dot(d1, p) * k - omega * TIME + ph;
	h += 0.40 * sin(t1);
	grad += 0.40 * cos(t1) * d1 * k;

	vec2 d2 = rot2(wd, 0.31);
	float k2 = k * 1.63;
	float t2 = dot(d2, p) * k2 - omega * sqrt(1.63) * TIME + ph + 1.3;
	h += 0.25 * sin(t2);
	grad += 0.25 * cos(t2) * d2 * k2;

	vec2 d3 = rot2(wd, -0.14);
	float k3 = k * 2.31;
	float t3 = dot(d3, p) * k3 - omega * sqrt(2.31) * TIME + ph + 2.4;
	h += 0.17 * sin(t3);
	grad += 0.17 * cos(t3) * d3 * k3;

	vec2 d4 = rot2(wd, 0.72);
	float k4 = k * 3.40;
	float t4 = dot(d4, p) * k4 - omega * sqrt(3.40) * TIME + ph + 3.7;
	h += 0.10 * sin(t4);
	grad += 0.10 * cos(t4) * d4 * k4;

	float flow_w = smoothstep(0.05, 2.0, flow_speed);
	if (flow_w > 0.001 && length(v_flow_dir) > 0.01) {
		vec2 fd = normalize(v_flow_dir);
		float fk = TAU_F / (1.9 + 0.35 * flow_speed);
		float fo = fk * flow_speed * 1.15;
		float fh = 0.0;
		vec2 fg = vec2(0.0);

		float tf1 = dot(fd, p) * fk - fo * TIME + ph + 1.7;
		fh += 0.58 * sin(tf1);
		fg += 0.58 * cos(tf1) * fd * fk;

		vec2 fd2 = rot2(fd, 0.35);
		float fk2 = fk * 1.82;
		float tf2 = dot(fd2, p) * fk2 - fo * 1.15 * TIME + ph + 0.9;
		fh += 0.30 * sin(tf2);
		fg += 0.30 * cos(tf2) * fd2 * fk2;

		vec2 fd3 = rot2(fd, -0.22);
		float fk3 = fk * 3.05;
		float tf3 = dot(fd3, p) * fk3 - fo * 1.45 * TIME + ph + 2.6;
		fh += 0.12 * sin(tf3);
		fg += 0.12 * cos(tf3) * fd3 * fk3;

		float mixw = 0.35 + 0.45 * flow_w;
		h = h * (1.0 - 0.45 * mixw) + fh * mixw;
		grad = grad * (1.0 - 0.45 * mixw) + fg * mixw;
	}
}

float detail_height(vec2 p) {
	float ph = body_seed * 0.173;
	float t = TIME;
	float n = vnoise(p * 0.62 + vec2(ph, ph * 0.7) + vec2(-wind_dir.y, wind_dir.x) * 0.16 * t * (0.22 + wind_speed * 0.055));
	n += 0.50 * vnoise(p * 1.47 - wind_dir * t * (0.36 + wind_speed * 0.13) + vec2(ph * 0.7, -ph));
	if (flow_speed > 0.05 && length(v_flow_dir) > 0.01) {
		vec2 fd = normalize(v_flow_dir);
		float along = dot(p, fd);
		float across = dot(p, vec2(-fd.y, fd.x));
		vec2 fp = vec2(along * 0.34 - flow_speed * 0.55 * t, across * 1.9) + vec2(ph * 1.3, 0.0);
		n += 0.62 * vnoise(fp);
	}
	return n;
}

float flow_streaks(vec2 p) {
	if (flow_speed < 0.08 || length(v_flow_dir) < 0.01) {
		return 0.0;
	}
	vec2 fd = normalize(v_flow_dir);
	float along = dot(p, fd);
	float across = dot(p, vec2(-fd.y, fd.x));
	vec2 q = vec2(along * 0.38 - TIME * flow_speed * 0.48, across * 1.9);
	float f = vnoise(q + vec2(body_seed * 0.31, 0.0)) - 0.5;
	f += 0.55 * (vnoise(vec2(q.x * 2.4, q.y * 2.1) + 7.1) - 0.5);
	return smoothstep(0.16, 0.55, f) * smoothstep(0.15, 4.5, flow_speed);
}

// 程序化天空：天顶蓝 → 地平线暖灰蓝，加太阳晕。写实水面靠反射它产生通透感。
vec3 sky_radiance(vec3 dir, vec3 L) {
	float up = clamp(dir.y, 0.0, 1.0);
	vec3 zenith = vec3(0.065, 0.215, 0.52);
	vec3 horizon = vec3(0.56, 0.71, 0.88);
	float hz = pow(1.0 - up, 4.5);
	vec3 sky = mix(zenith, horizon, hz);
	float sd = max(dot(dir, L), 0.0);
	sky += sun_color * pow(sd, 6.0) * 0.22;
	return sky;
}

void vertex() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec2 fd = UV2.xy;
	VERTEX.y = water_y + 0.04 + vertex_wave(p, fd);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_pos = wp;
	v_world_xz = wp.xz;
	v_flow_dir = fd;
}

void fragment() {
	vec2 p = v_world_xz;

	// 1) 湖面掩码与实际水深：干处/水线外丢弃，岸线由双线性高度等值线决定（平滑不规则）。
	float mask = sample_lake_mask(p);
	vec2 huv = clamp((p + world_half) / (2.0 * world_half), vec2(0.0), vec2(1.0));
	float terrain_h = mix(terrain_h_min, terrain_h_max, texture(terrain_height_tex, huv).r);
	float depth = water_level - terrain_h;
	if (depth <= 0.002 || mask < 0.01) {
		discard;
	}
	// 掩码只做硬门限（连通域边界在干环上，由 depth 裁掉）；真正的岸线过渡只靠 1.5 cm 深度门窄带抗锯齿。
	float shore_gate = smoothstep(0.0, 0.015, depth) * smoothstep(0.01, 0.06, mask);

	// 2) 地形梯度 → 岸坡方向（岸波向岸推进）。
	float eps = 1.25;
	float hx = sample_terrain_h(p + vec2(eps, 0.0)) - sample_terrain_h(p - vec2(eps, 0.0));
	float hz = sample_terrain_h(p + vec2(0.0, eps)) - sample_terrain_h(p - vec2(0.0, eps));
	vec2 terrain_grad = vec2(hx, hz) / (2.0 * eps);
	vec2 grad_depth = -terrain_grad;

	// 3) 风浪/顺流涌浪 + 岸边拍岸波包（相位与幅度由 bank_* 指标驱动）。
	float swell_h;
	vec2 swell_grad;
	swell_and_flow(p, swell_h, swell_grad);

	float shore_width = max(0.9, wave_height * 5.0 + 0.55);
	float s = clamp(depth / shore_width, 0.0, 1.0);
	float bank_ratio = clamp(bank_amplitude / max(wave_height, 0.02), 0.35, 2.8);
	float bank_phase = s * 5.2 + TIME * bank_frequency * TAU_F + body_seed * 0.71;
	float bank_env = pow(max(1.0 - s, 0.0), 1.6) * (1.0 - smoothstep(0.82, 1.0, s));
	float bank_osc = sin(bank_phase) + 0.32 * sin(bank_phase * 1.9 + 1.3 + body_seed * 0.3);
	float bank_wave = bank_osc * bank_env * bank_ratio * wave_height * 0.45;
	float d_env_ds = -1.6 * pow(max(1.0 - s, 0.0), 0.6);
	float d_osc_ds = cos(bank_phase) + 0.32 * 1.9 * cos(bank_phase * 1.9 + 1.3 + body_seed * 0.3);
	vec2 bank_grad = bank_ratio * wave_height * 0.45 * (d_env_ds * bank_osc + bank_env * d_osc_ds * 5.0) * (grad_depth / shore_width);
	if (s >= 0.999) {
		bank_grad *= 0.0;
	}

	// 4) 细粒法线：风驱碎波 + 河流顺流拉伸纹理。
	float deps = 0.15;
	float d0 = detail_height(p);
	float dxv = detail_height(p + vec2(deps, 0.0));
	float dzv = detail_height(p + vec2(0.0, deps));
	vec2 detail_grad = vec2(dxv - d0, dzv - d0) / deps;
	float detail_strength = mix(0.13, 0.40, sparkle) * (0.70 + 0.40 * clamp(wave_height / 0.15, 0.0, 1.5));
	detail_strength *= mix(1.0, 0.62, smoothstep(0.5, 1.0, flow_speed * 0.12));

	vec2 total_grad = swell_grad * wave_height * 0.55 + bank_grad + detail_grad * detail_strength;
	float glen = length(total_grad);
	if (glen > 1.35) {
		total_grad *= 1.35 / glen;
	}
	vec3 N = normalize(vec3(-total_grad.x, 1.0, -total_grad.y));
	vec3 L = normalize(sun_dir);
	vec3 V = normalize(camera_world_pos - v_world_pos);
	vec3 H = normalize(L + V);

	// 5) 水体本色：Beer-Lambert 逐通道透射 + 散射。清水红先被吸收（青绿→深蓝），浑水黄褐散射。
	float day_l = mix(0.10, 1.0, clamp(daylight, 0.0, 1.0));
	vec3 sigma = mix(vec3(0.48, 0.095, 0.065), vec3(2.7, 2.05, 1.45), turbidity);
	vec3 trans = exp(-sigma * depth);
	float mt = clamp(mix(0.80, 2.4, turbidity) * depth, 0.0, 2.5);
	float scat_k = 1.0 - exp(-pow(mt * 2.2, 0.8));
	vec3 scatter_clear = vec3(0.018, 0.125, 0.160);
	vec3 scatter_turbid = vec3(0.230, 0.178, 0.096);
	vec3 scatter = mix(scatter_clear, scatter_turbid, turbidity);
	// 浅水能看见的湖底/河床：沙砾偏黄褐，随深度变暗。
	float bed_pat = 0.72 + 0.36 * vnoise(p * 0.55 + vec2(body_seed * 0.9, 3.1));
	vec3 bed = mix(vec3(0.105, 0.096, 0.062), vec3(0.050, 0.047, 0.032), clamp(depth * 0.32, 0.0, 1.0)) * bed_pat;
	float NoL = max(dot(N, L), 0.0);
	float lamp = 0.54 + 0.62 * NoL;
	vec3 body = bed * trans * lamp * exp(-depth * 1.05) * (0.85 + 0.25 * day_l) + scatter * scat_k * lamp;

	// 6) Fresnel 反射程序化天空（视角越贴水面反射越强）。
	float NoV = clamp(dot(N, V), 0.0, 1.0);
	float F = clamp(0.02 + 0.98 * pow(1.0 - NoV, 5.0), 0.0, 0.92);
	vec3 R = reflect(-V, N);
	R.y = abs(R.y);
	vec3 sky = sky_radiance(R, L) * day_l;
	vec3 col = mix(body, sky, F);

	// 7) 泡沫：薄薄贴岸/拍岸白沫；浪大或流急才出现浪尖、顺流泡沫线。
	float n1 = vnoise(p * 1.05 + vec2(body_seed * 0.13, -body_seed * 0.09) + wind_dir * TIME * 0.22);
	float n2 = vnoise(p * 2.90 - wind_dir * TIME * (0.35 + wind_speed * 0.05) + 4.7);
	float foam_noise = smoothstep(0.42, 0.82, n1 * 0.60 + n2 * 0.40);

	float shore_energy = smoothstep(0.08, 0.70, wind01 + flow_speed * 0.09);
	float shore_band_w = 0.045 + 0.075 * wind01 + 0.02 * clamp(flow_speed * 0.15, 0.0, 1.0);
	float shore_band = exp(-depth / max(shore_band_w, 0.02));
	// 浪拍岸的来去：随拍岸相位起伏，泡沫带一呼一吸。
	float lap = 0.5 + 0.5 * sin(bank_phase * 0.72 + body_seed);
	float foam_shore = shore_band * foam_noise * (0.14 + 0.62 * shore_energy) * (0.55 + 0.45 * lap);

	// 浪尖白沫：只出现在涌浪波峰线 + 高频噪声断开的细碎白条上，避免大片塑料白块。
	float swell_crest = smoothstep(0.30, 0.78, swell_h);
	float crest_energy = smoothstep(0.50, 0.90, wind01 + flow_speed * 0.05);
	float crest_field = vnoise(p * 0.95 + wind_dir * TIME * (0.40 + wind_speed * 0.05) + vec2(body_seed * 0.41, 1.7));
	crest_field *= 0.64 + 0.36 * vnoise(p * 0.50 - wind_dir * TIME * 0.20 + 8.3);
	float crest_white = smoothstep(0.58, 0.82, crest_field) * swell_crest * crest_energy * foam_noise * 0.30;

	// 顺流泡沫线只在流速很高时淡淡的出现，常速河流主要靠水面色差与顺流波纹表现流动。
	float flow_foam = flow_streaks(p) * foam_noise * smoothstep(2.6, 7.5, flow_speed) * 0.16;
	float foam = clamp(foam_shore + crest_white + flow_foam, 0.0, 0.90);

	vec3 foam_col = mix(vec3(0.62, 0.70, 0.75), vec3(0.93, 0.95, 0.97), day_l) * (0.58 + 0.42 * NoL);
	col = mix(col, foam_col, foam);

	// 8) 太阳波光：宽高光 + 细碎闪点（微法线扰动），风越大越碎越亮。
	float spark = clamp(sparkle, 0.0, 1.0);
	float NoH = max(dot(N, H), 0.0);
	float rough_k = clamp(wave_height / 0.42 + 0.22 * wind01, 0.0, 1.0);
	float p_broad = mix(220.0, 36.0, rough_k);
	float p_fine = mix(820.0, 160.0, rough_k);
	float spec_broad = pow(NoH, p_broad) * mix(1.8, 1.0, spark);
	// 碎闪只在细粒噪声的峰顶出现（稀疏、成簇），沿太阳反射方向铺成一条“波光带”。
	float peak = smoothstep(1.00, 1.42, d0 + 0.45 * n2);
	float spec_fine = pow(NoH, p_fine) * mix(0.7, 4.2, spark) * peak * (0.55 + 0.45 * spark);
	float sun_vis = smoothstep(0.15, 0.55, daylight);
	col += sun_color * (spec_broad * 2.4 + spec_fine * 3.4) * sun_vis * (1.0 - foam * 0.7);

	// 9) 距离雾（与场景雾同色，线性偏指数近似）。
	float dist = length(camera_world_pos - v_world_pos);
	float fog_f = 1.0 - exp(-dist * fog_density);
	col = mix(col, fog_color, clamp(fog_f * 0.85, 0.0, 0.72));

	// 10) 透明度：浅水半透明露出真实湖底，深处趋不透明；反射与泡沫处更实。
	// 浅水 5~20 cm 内迅速变实：岸线只留一条很窄的抗锯齿过渡，不再泛出一圈淡蓝光晕。
	float body_alpha = 1.0 - exp(-depth * mix(30.0, 48.0, turbidity));
	float out_alpha = max(max(body_alpha, F * 0.92), foam);
	out_alpha = clamp(out_alpha, 0.0, 1.0) * shore_gate;
	ALBEDO = col;
	ALPHA = out_alpha;
}