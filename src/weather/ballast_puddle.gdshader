shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, diffuse_burley, specular_schlick_ggx;
// 道砟带小水洼：由 PuddleLayer 直接复用实际道砟网格几何（逐顶点重合、不抬高），
// 通过 UV2 的支撑遮罩只在道床顶面与外侧平台内部保留水洼，边坡/边缘/外沿自动排除。
// 噪声与涟漪移植自 Faraz-Portfolio/demo-2023-rain-puddle（GPL-3.0）的 gl-noise 单纯形 fbm / getRipples，
// 水洼分布/阈值/距离淡出为 JHRail 自写。

uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 1.37;
uniform vec3 cam_pos = vec3(0.0, 4.0, 0.0);

const float VIEW_DISTANCE = 240.0;
const float PUDDLE_SCALE = 0.45;
const float MACRO_SCALE = 0.035;
const float MACRO_GAIN = 0.35;
const float RIPPLE_SCALE = 7.0;

varying vec3 world_pos;
varying vec2 support_uv2;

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
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	support_uv2 = UV2;
	// 与道砟网格逐顶点、逐三角形重合（不抬高）；仅用裁剪空间深度偏置防 z-fighting。
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z -= 0.00006 * POSITION.w;
}

void fragment() {
	// UV2.x = 沿断面的内侧/边缘缓冲参数，UV2.y = 顶面或平台区域标记；边坡与边缘直接丢弃。
	float flat_k = smoothstep(0.72, 0.96, support_uv2.y)
		* smoothstep(0.08, 0.20, support_uv2.x)
		* (1.0 - smoothstep(0.80, 0.92, support_uv2.x));
	if (flat_k < 0.01) {
		discard;
	}
	float vdist = distance(world_pos, cam_pos);
	vec2 p = world_pos.xz;
	vec2 o = vec2(mod(noise_seed * 7.31, 211.0), mod(noise_seed * 11.53, 197.0));
	float base = 0.5 + 0.5 * fbm4((p + o) * PUDDLE_SCALE);
	float macro = 0.5 + 0.5 * fbm2((p + o * 0.37) * MACRO_SCALE);
	float field = base + MACRO_GAIN * (macro - 0.5);

	float w = smoothstep(0.05, 0.62, standing_water);
	// 道砟透水，同水位下比泥地更稀疏一点
	float threshold = mix(1.06, 0.815, w) - 0.012 * smoothstep(0.62, 0.92, standing_water);
	float d = field - threshold - (1.0 - flat_k) * 0.45;
	d -= smoothstep(70.0, 190.0, vdist) * 0.20;
	float aa = max(fwidth(d), 0.0008);
	if (d < -aa || vdist > VIEW_DISTANCE) {
		discard;
	}
	float water = smoothstep(-aa, 0.006, d);
	float depth_k = smoothstep(0.0, 0.035, d);

	vec3 mud = mix(vec3(0.046, 0.044, 0.040), vec3(0.020, 0.021, 0.020), wetness);
	vec3 shallow = vec3(0.030, 0.040, 0.045);
	vec3 albedo = mix(mud, mix(mud * 0.70, shallow, depth_k), water);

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

	// 道砟间浅水同样透出石子，掠射角才增强菲涅耳反光。
	vec3 view_w = normalize(CAMERA_POSITION_WORLD - world_pos);
	float ndotv = clamp(dot(wn, view_w), 0.0, 1.0);
	float fres = pow(1.0 - ndotv, 4.0);
	float body_a = mix(0.16, 0.42, depth_k);
	float water_a = clamp(body_a + fres * 0.48, 0.0, 0.86) * water;
	float rough_water = mix(0.12, 0.03, depth_k);
	ALBEDO = albedo;
	ROUGHNESS = mix(0.40, rough_water, water);
	SPECULAR = mix(0.42, 0.56, water);
	METALLIC = 0.0;
	ALPHA = water_a;
}
