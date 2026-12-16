shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;
// 雨天积水面层：移植自 Faraz-Portfolio/demo-2023-rain-puddle（React Three Fiber 版, GPL-3.0）
// 的积水做法：
//  - 3D 视角的连续湿面由 terrain 自身 wetness 负责；本层只画“镜面水洼”；
//  - 水洼形状 = gl-noise 单纯形 fbm（4 层）+ 低频 fbm 湿度聚散（有的地方多、有的地方少）
//    + 真实地形洼地偏向；水位 standing_water 控制出现/扩张；
//  - 水面法线 = 参考 demo 的 getRipples：世界网格内随机相位/半径的扩张圆环（多格邻域叠加）；
//  - 浅水透明混合：水洼主体只有薄薄一层水，透出下面湿地面；只有掠射角（菲涅耳）才逐渐变成镜面反光。

uniform sampler2D corridor_mask : filter_linear_mipmap, repeat_disable;
uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 1.37;
uniform vec3 cam_pos = vec3(0.0, 4.0, 0.0);
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float daylight = 1.0;

const float WORLD_SIZE = 1000.0;
const float VIEW_DISTANCE = 240.0;

// 水洼场的主要尺度（每米周期缩放）与聚散增益
const float PUDDLE_SCALE = 0.45;     // 四层 fbm 细节到 ~0.14 m，主体 0.2-0.6 m，偶有 1 m 左右水洼
const float MACRO_SCALE = 0.035;     // ~28 m 周期：成片多水/go 少水区
const float MACRO_GAIN = 0.35;
const float RIPPLE_SCALE = 7.0;      // 涟漪网格 1 格 ≈ 0.14 m，扩散环最大半径 ≈ 0.28 m

varying vec3 world_pos;

// ------------------------------------------------------------------ gl-noise (MIT)
// 与参考 demo 的 gln_simplex / gln_sfbm 等价（seed=1, persistance=0.5, lacunarity=2）
vec3 gln_rand3(vec3 p) {
	return mod(((p * 34.0) + 1.0) * p, 289.0);
}

float gln_simplex(vec2 v) {
	const vec4 C = vec4(0.211324865405187, 0.366025403784439, -0.577350269189626, 0.024390243902439);
	vec2 i = floor(v + dot(v, C.yy));
	vec2 x0 = v - i + dot(i, C.xx);
	vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
	vec4 x12 = x0.xyxy + C.xxzz;
	x12.xy -= i1;
	i = mod(i, 289.0);
	vec3 p = gln_rand3(gln_rand3(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));
	vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);
	m = m * m;
	m = m * m;
	vec3 x = 2.0 * fract(p * C.www) - 1.0;
	vec3 h = abs(x) - 0.5;
	vec3 ox = floor(x + 0.5);
	vec3 a0 = x - ox;
	m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
	vec3 g;
	g.x = a0.x * x0.x + h.x * x0.y;
	g.yz = a0.yz * x12.xz + h.yz * x12.yw;
	return 130.0 * dot(m, g);
}

// 4 层 fbm（freq 1/2/4/8，幅度 1/0.5/0.25/0.125），结果约在 [-1, 1]
float fbm4(vec2 q) {
	float n0 = gln_simplex(q);
	float n1 = gln_simplex(q * 2.0);
	float n2 = gln_simplex(q * 4.0);
	float n3 = gln_simplex(q * 8.0);
	return (n0 + 0.5 * n1 + 0.25 * n2 + 0.125 * n3) / 1.875;
}

// 2 层低频 fbm，结果约在 [-1, 1]
float fbm2(vec2 q) {
	return (gln_simplex(q) + 0.5 * gln_simplex(q * 2.0)) / 1.5;
}

// ------------------------------------------------------------------ 参考 demo 的雨滴涟漪
// 返回世界 xz 切平面内叠加的圆环斜率（方向朝外，环随生命周期扩张并衰减）。
const float HASHSCALE1 = 0.1031;
const vec3 HASHSCALE3 = vec3(0.1031, 0.1030, 0.0973);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * HASHSCALE1);
	p3 += dot(p3, p3.yzx + 19.19);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * HASHSCALE3);
	p3 += dot(p3, p3.yzx + 19.19);
	return fract((p3.xx + p3.yz) * p3.zy);
}

vec2 get_ripples(vec2 uv, float t) {
	vec2 p0 = floor(uv);
	float time = t * 3.0;
	vec2 circles = vec2(0.0);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 pi = p0 + vec2(float(i), float(j));
			vec2 hsh = pi;
			vec2 p = pi + hash22(hsh);
			float tt = fract(0.3 * time + hash12(hsh));
			vec2 v = p - uv;
			float d = length(v) - 2.0 * tt;
			float h = 1e-3;
			float d1 = d - h;
			float d2 = d + h;
			float p1 = sin(31.0 * d1) * smoothstep(-0.6, -0.3, d1) * smoothstep(0.0, -0.3, d1);
			float p2 = sin(31.0 * d2) * smoothstep(-0.6, -0.3, d2) * smoothstep(0.0, -0.3, d2);
			vec2 dir = v / max(length(v), 1e-4);
			circles += 0.5 * dir * ((p2 - p1) / (2.0 * h) * (1.0 - tt) * (1.0 - tt));
		}
	}
	return circles / 9.0;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// 与地形逐顶点重合（几何零抬高）；仅给裁剪空间深度一个极小的向相机偏置防 z-fighting。
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z -= 0.00006 * POSITION.w;
}

void fragment() {
	float vdist = distance(world_pos, cam_pos);
	vec2 p = world_pos.xz;
	vec4 region = texture(corridor_mask, p / WORLD_SIZE + 0.5);
	float corridor = region.g;   // 1 = 轨道走廊内（不积水）
	float lowland = region.b;    // 真实地形洼地倾向（越高越易积水）

	// 种子偏移沿用线路种子，但限制在温和区间内（避免 float32 精度退化）
	vec2 o = vec2(mod(noise_seed * 7.31, 211.0), mod(noise_seed * 11.53, 197.0));

	// 水洼场：fbm 主形状 + 低频聚散 + 地形洼地偏向
	float base = 0.5 + 0.5 * fbm4((p + o) * PUDDLE_SCALE);
	float macro = 0.5 + 0.5 * fbm2((p + o * 0.37) * MACRO_SCALE);
	float field = base + MACRO_GAIN * (macro - 0.5) + 0.06 * lowland;

	// 水位 → 阈值：干 0；小雨只有零星；中雨(0.62)成片小水洼；暴雨略增；阈值下限防大水面
	float w = smoothstep(0.05, 0.62, standing_water);
	float threshold = mix(1.04, 0.80, w) - 0.012 * smoothstep(0.62, 0.92, standing_water);
	float d = field - threshold;

	// 轨道走廊（道砟/轨枕/钢轨 + 两侧路肩）不生成积水；远处平滑收小避免闪烁
	d = min(d, 0.42 - corridor * 0.72);
	d -= smoothstep(70.0, 190.0, vdist) * 0.20;
	float aa = max(fwidth(d), 0.0008);
	if (d < -aa || vdist > VIEW_DISTANCE) {
		discard;
	}
	float water = smoothstep(-aa, 0.006, d);
	float depth_k = smoothstep(0.0, 0.05, d);

	// 浅水不是一块不透明的深色漆：主体只给很轻的水色，真正透出下面湿地面；反光由菲涅耳随视角增强。
	vec3 mud = mix(vec3(0.050, 0.041, 0.031), vec3(0.022, 0.024, 0.018), wetness);
	vec3 shallow = vec3(0.030, 0.040, 0.038);
	vec3 albedo = mix(mud, mix(mud * 0.70, shallow, depth_k), water);

	// 法线：平坦水面 + 参考 demo 的网格涟漪扰动（随雨强起落，随距离淡出防摩尔纹）
	vec3 wn = vec3(0.0, 1.0, 0.0);
	float r_gain = smoothstep(0.02, 0.35, rain_amount) * water;
	float r_fade = 1.0 - smoothstep(4.0, 16.0, vdist);
	if (r_gain * r_fade > 0.01) {
		vec2 r = get_ripples(p * RIPPLE_SCALE, time_s);
		float rl = length(r);
		if (rl > 1.2) {
			r *= 1.2 / rl;
		}
		float k = 0.25 * r_gain * r_fade;
		wn = normalize(vec3(-r.x * k, 1.0, -r.y * k));
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	// 透明浅水：近处俯视基本透明（看到水下地面）；掠射角按菲涅耳增强反光与不透明度，呈现真实水面观感。
	vec3 view_w = normalize(CAMERA_POSITION_WORLD - world_pos);
	float ndotv = clamp(dot(wn, view_w), 0.0, 1.0);
	float fres = pow(1.0 - ndotv, 4.0);
	float body_a = mix(0.18, 0.46, depth_k);
	float water_a = clamp(body_a + fres * 0.50, 0.0, 0.88) * water;
	float rough_water = mix(mix(0.10, 0.024, depth_k), 0.075, smoothstep(40.0, 140.0, vdist));
	ALBEDO = albedo;
	ROUGHNESS = mix(0.38, rough_water, water);
	SPECULAR = mix(0.42, 0.56, water);
	METALLIC = 0.0;
	ALPHA = water_a;
}
