shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

// 机车车顶独立积雪帽：顶点由雪量/厚度抬升，片元只在风堆、轮廓距离与雪量共同
// 达到阈值时显现，初雪因此是稀疏薄斑，厚雪才连成整顶；不再在低雪量时整片盖出。
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float snow_thickness_m : hint_range(0.02, 0.35) = 0.13;
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform vec3 snow_tint : source_color = vec3(0.90, 0.92, 0.95);

#include "res://src/weather/snow_grain.gdshaderinc"
varying vec3 v_base;
varying vec2 v_roof;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.56);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 r = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = r * p * 2.03 + vec2(11.3, 5.7);
		a *= 0.5;
	}
	return v;
}

// p: 车顶局部坐标；roof_uv.x: 到真实射线轮廓的网格距离(米)；roof_uv.y: 顶面保留度。
float roof_snow_alpha(vec3 p, vec2 roof_uv) {
	if (snow_cover < 0.035) {
		return 0.0;
	}
	float rim = clamp(roof_uv.x, 0.0, 0.64);
	float support = clamp(roof_uv.y, 0.0, 1.25);
	float cov = clamp(snow_cover, 0.0, 1.0);
	float t_norm = clamp(snow_thickness_m / 0.26, 0.0, 1.0);
	vec2 wdir = normalize(wind_dir + vec2(0.0001, 0.0));
	vec2 perp = vec2(-wdir.y, wdir.x);
	vec2 q = vec2(dot(p.xz, wdir) * 0.72, dot(p.xz, perp) * 1.05);
	float scour = fbm(p.xz * 3.9 + p.y * 2.5);
	float drift = fbm(q * 0.55 + p.y * 0.31 + vec2(3.1, 7.2));
	float fine = fbm(p.xz * 2.6 + p.y * 1.3);
	float up = smoothstep(0.38, 0.78, support + 0.42 * (scour - 0.48));
	// 轮廓处给一个随噪声起伏的进入带，避免网格边缘留下直角或刀切直线。
	float edge = smoothstep(0.015, 0.13, rim + (fine - 0.5) * 0.11 + (drift - 0.5) * 0.06);
	float cover = cov * up * edge * (0.44 + 0.72 * drift) * (0.66 + 0.42 * t_norm);
	return smoothstep(0.24, 0.58, cover + (fine - 0.5) * 0.10);
}

void vertex() {
	v_base = VERTEX;
	v_roof = UV;
	float a = roof_snow_alpha(VERTEX, UV);
	vec3 base_n = normalize(NORMAL);
	vec2 base_slope = -base_n.xz / max(base_n.y, 0.12);
	const float EPS = 0.06;
	float ax = roof_snow_alpha(VERTEX + vec3(EPS, 0.0, 0.0), UV);
	float az = roof_snow_alpha(VERTEX + vec3(0.0, 0.0, EPS), UV);
	vec2 snow_slope = vec2(ax - a, az - a) / EPS * snow_thickness_m * 0.78;
	NORMAL = normalize(vec3(-(base_slope.x + snow_slope.x), 1.0, -(base_slope.y + snow_slope.y)));
	VERTEX.y += a * snow_thickness_m * 0.78;
}

void fragment() {
	float a = roof_snow_alpha(v_base, v_roof);
	if (a < 0.01) {
		discard;
	}
	float fine = fbm(v_base.xz * 1.8 + v_base.y * 1.1);
	float grain = powder3(v_base + vec3(0.0, 0.015, 0.0));
	ALBEDO = snow_tint * (0.90 + 0.15 * fine + grain);
	ROUGHNESS = 0.86 - 0.36 * grain;
	SPECULAR = 0.30;
	ALPHA = a;
}
