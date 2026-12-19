shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

// 屋顶/岩石/车辆等非 solid_snow 模型上的全局积雪层：通过 next_pass 叠加，不改模型网格/UV。
// 厚度沿用 roof_snow.gdshader 的 0.78 × 雪厚顶点抬升；顶点阶段只用两次廉价噪声，细节留给片元。
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float snow_thickness_m : hint_range(0.02, 0.35) = 0.13;
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform vec3 snow_tint : source_color = vec3(0.90, 0.92, 0.95);

#include "res://src/weather/snow_grain.gdshaderinc"
varying vec3 v_world_normal;
varying vec3 v_world_pos;
varying vec3 local_m;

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

// 与 roof_snow.gdshader 同式的覆盖函数：法线朝上处积存，风堆/雪厚决定边界与连片程度。
float snow_coat_alpha(vec3 lm, vec3 wn, float fine) {
	float scour = fbm(lm.xz * 3.9 + lm.y * 2.5);
	float up = smoothstep(0.42, 0.82, wn.y + 0.46 * (scour - 0.48));
	float cov = clamp(snow_cover, 0.0, 1.0);
	float t_norm = clamp(snow_thickness_m / 0.26, 0.0, 1.0);
	vec2 wdir = normalize(wind_dir + vec2(0.0001, 0.0));
	vec2 perp = vec2(-wdir.y, wdir.x);
	vec2 q = vec2(dot(lm.xz, wdir) * 0.65, dot(lm.xz, perp));
	float drift = fbm(q * 0.55 + lm.y * 0.31 + vec2(3.1, 7.2));
	float cover = cov * up * (0.44 + 0.72 * drift) * (0.66 + 0.42 * t_norm);
	return smoothstep(0.24, 0.58, cover + (fine - 0.5) * 0.10);
}

// 顶点阶段廉价抬升权重：2 次 vnoise，仅在积雪时执行。
float snow_coat_lift(vec3 lm, vec3 wn) {
	float cov = clamp(snow_cover, 0.0, 1.0);
	float t_norm = clamp(snow_thickness_m / 0.26, 0.0, 1.0);
	float scour = vnoise(lm.xz * 3.9 + lm.y * 2.5);
	float up = smoothstep(0.42, 0.82, wn.y + 0.46 * (scour - 0.48));
	vec2 wdir = normalize(wind_dir + vec2(0.0001, 0.0));
	vec2 perp = vec2(-wdir.y, wdir.x);
	vec2 q = vec2(dot(lm.xz, wdir) * 0.65, dot(lm.xz, perp));
	float drift = vnoise(q * 0.30 + lm.y * 0.17 + vec2(3.1, 7.2));
	float cover = cov * up * (0.44 + 0.72 * drift) * (0.66 + 0.42 * t_norm);
	return smoothstep(0.20, 0.50, cover);
}

#include "res://src/weather/tree_wind.gdshaderinc"
uniform bool tree_coat = false;
uniform bool geometry_snow = false;
void vertex() {
	vec3 rest_position = VERTEX;
	if (tree_coat) {
		VERTEX += tree_bend(VERTEX, MODEL_MATRIX, TIME);
	}
	vec3 wnormal = normalize((MODEL_NORMAL_MATRIX * NORMAL).xyz);
	v_world_normal = wnormal;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local_m = rest_position * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	if (!geometry_snow && snow_cover > 0.015) {
		float a = snow_coat_lift(local_m, wnormal);
		float lift_m = a * snow_thickness_m * 0.78;
		vec3 ln = normalize(NORMAL);
		float n_len = length((MODEL_MATRIX * vec4(ln, 0.0)).xyz);
		VERTEX += ln * (lift_m / max(n_len, 0.0001));
	}
}

void fragment() {
	if (geometry_snow || snow_cover <= 0.015) {
		discard;
	}
	vec3 wn = normalize(v_world_normal);
	float fine = fbm(local_m.xz * 2.2 + local_m.y * 1.3);
	float alpha = snow_coat_alpha(local_m, wn, fine);
	if (alpha < 0.01) {
		discard;
	}
	float grain = powder3(local_m);
	float eps = 0.16;
	vec3 wp = v_world_pos;
	float h0 = vnoise(wp.xz * 5.5 + wp.y * 2.0);
	float hx = vnoise((wp + vec3(eps, 0.0, 0.0)).xz * 5.5 + wp.y * 2.0);
	float hz = vnoise((wp + vec3(0.0, 0.0, eps)).xz * 5.5 + wp.y * 2.0);
	vec3 nw = normalize(wn + vec3(h0 - hx, 0.0, h0 - hz) / eps * snow_thickness_m * 0.35);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = snow_tint * (0.90 + 0.15 * fine + grain);
	ROUGHNESS = 0.86 - 0.36 * grain;
	SPECULAR = 0.30;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
