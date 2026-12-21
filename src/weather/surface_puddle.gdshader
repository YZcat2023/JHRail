shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
// 物体表面（屋顶/车顶/岩石等）的雨天湿膜 + 小水洼层：作为 snow_coat 的下一级 next_pass 叠加，
// 不改模型网格/UV。噪声与涟漪移植自 Faraz-Portfolio/demo-2023-rain-puddle（GPL-3.0）的
// gl-noise 单纯形 fbm / getRipples，坡度分级、湿膜与水洼阈值是 JHRail 自写。
//  - 缓坡/顶面（世界法线 y >= 0.90）按水位出现小水洼，水平面才变镜面；
//  - 更陡的朝上表面只留半透明湿反光；
//  - 积雪覆盖时整层关闭，不与雪层打架。

uniform float wet_amount : hint_range(0.0, 1.0) = 0.0;
uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 3.17;
uniform bool road_surface = false;

const float SURF_PUDDLE_SCALE = 0.55;   // 物体上的水洼略小：主体 0.2-0.5 m
const float SURF_MACRO_SCALE = 0.05;
const float SURF_MACRO_GAIN = 0.32;
const float RIPPLE_SCALE = 8.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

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

float fbm4(vec2 q) {
	float n0 = gln_simplex(q);
	float n1 = gln_simplex(q * 2.0);
	float n2 = gln_simplex(q * 4.0);
	float n3 = gln_simplex(q * 8.0);
	return (n0 + 0.5 * n1 + 0.25 * n2 + 0.125 * n3) / 1.875;
}

float fbm2(vec2 q) {
	return (gln_simplex(q) + 0.5 * gln_simplex(q * 2.0)) / 1.5;
}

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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_NORMAL_MATRIX * NORMAL).xyz);
}

void fragment() {
	float snow_gate = 1.0 - smoothstep(0.03, 0.16, snow_cover);
	if (max(wet_amount, standing_water) <= 0.002 || snow_gate <= 0.001) {
		discard;
	}
	float up = clamp(v_world_normal.y, 0.0, 1.0);
	// 朝上表面湿膜（垂直墙面由基础材质的既有打湿逻辑处理）
	float sheen = smoothstep(0.18, 0.62, up) * wet_amount * snow_gate;

	vec2 p = v_world_pos.xz;
	vec2 o = vec2(mod(noise_seed * 7.31, 211.0), mod(noise_seed * 11.53, 197.0));
	float base = 0.5 + 0.5 * fbm4((p + o) * SURF_PUDDLE_SCALE);
	float macro = 0.5 + 0.5 * fbm2((p + o * 0.37) * SURF_MACRO_SCALE);
	float field = base + SURF_MACRO_GAIN * (macro - 0.5);

	float w = smoothstep(0.05, 0.62, standing_water);
	float threshold = mix(1.06, 0.815, w) - 0.012 * smoothstep(0.62, 0.92, standing_water);
	if (road_surface) {
		threshold = mix(1.06, 0.63, smoothstep(0.0, 0.55, standing_water))
			- 0.06 * smoothstep(0.55, 1.0, standing_water);
	}
	float d = field - threshold;
	float aa = max(fwidth(d), 0.0008);
	// 缓坡（约 26° 以内，含屋顶坡面）与水平顶面才留小水洼；更陡只剩湿反光
	float flat_k = smoothstep(0.84, 0.90, up);
	float dist_fade = 1.0 - smoothstep(70.0, 150.0, distance(v_world_pos, CAMERA_POSITION_WORLD));
	float puddle = smoothstep(-aa, 0.006, d) * flat_k * snow_gate * dist_fade * smoothstep(0.0, 0.05, standing_water);

	float break_n = 0.5 + 0.5 * fbm2((p + 7.3) * 1.7);
	float sheen_a = sheen * mix(0.10, 0.24, break_n) * (1.0 - smoothstep(0.55, 0.85, field));
	float water = clamp(puddle, 0.0, 1.0);
	float alpha = max(water, sheen_a);
	if (alpha < 0.01) {
		discard;
	}

	// 水洼按水平水面打光；湿膜保持模型法线
	if (water > 0.02) {
		vec3 wn = vec3(0.0, 1.0, 0.0);
		float r_gain = smoothstep(0.02, 0.35, rain_amount) * water;
		if (r_gain > 0.01) {
			vec2 r = get_ripples(p * RIPPLE_SCALE, time_s);
			float rl = length(r);
			if (rl > 1.2) {
				r *= 1.2 / rl;
			}
			float k = 0.25 * r_gain;
			wn = normalize(vec3(-r.x * k, 1.0, -r.y * k));
		}
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	}

	vec3 sheen_col = vec3(0.030, 0.038, 0.043);
	vec3 water_col = vec3(0.030, 0.042, 0.048);
	// 物体上的浅水洼也透出本体材质：近处低不透明度，掠射角用菲涅耳增强反光；湿膜保持轻薄。
	vec3 view_w = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float up_w = clamp(dot(normalize(vec3(0.0, 1.0, 0.0)), view_w), 0.0, 1.0);
	float fres = pow(1.0 - up_w, 4.0);
	float depth_k = smoothstep(0.0, 0.045, d);
	float water_alpha = water * clamp(mix(0.16, 0.40, depth_k) + fres * 0.46, 0.0, 0.86);
	ALBEDO = mix(sheen_col, water_col, water);
	ROUGHNESS = mix(0.20, 0.035, water);
	SPECULAR = mix(0.50, 0.62, water);
	ALPHA = max(water_alpha, sheen_a);
}
