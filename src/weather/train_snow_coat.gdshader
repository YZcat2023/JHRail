shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

// 屋顶/岩石等不透明模型上的全局积雪薄层：通过 next_pass 叠加，不改任何模型网格/UV。
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float snow_thickness_m : hint_range(0.02, 0.35) = 0.13;
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform vec3 snow_tint : source_color = vec3(0.90, 0.92, 0.95);

varying vec3 v_world_normal;
#include "res://src/weather/snow_grain.gdshaderinc"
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

void vertex() {
	v_world_normal = normalize((MODEL_NORMAL_MATRIX * NORMAL).xyz);
	local_m = VERTEX * vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
}

void fragment() {
	float scour = fbm(local_m.xz*3.9+local_m.y*2.5);
	float up = smoothstep(0.42, 0.82, v_world_normal.y + 0.46*(scour-0.48));
	float cov = clamp(snow_cover, 0.0, 1.0);
	float t_norm = clamp(snow_thickness_m / 0.26, 0.0, 1.0);
	vec2 wdir = normalize(wind_dir + vec2(0.0001, 0.0));
	vec2 perp = vec2(-wdir.y, wdir.x);
	vec2 q = vec2(dot(local_m.xz, wdir) * 0.65, dot(local_m.xz, perp));
	float drift = fbm(q * 0.55 + local_m.y * 0.31 + vec2(3.1, 7.2));
	float fine = fbm(local_m.xz * 2.2 + local_m.y * 1.3);
	float cover = cov * up * (0.44 + 0.72 * drift) * (0.66 + 0.42 * t_norm);
	float alpha = smoothstep(0.24, 0.58, cover + (fine - 0.5) * 0.10);
	if (alpha < 0.01) {
		discard;
	}
	float grain = powder3(local_m);
	ALBEDO = snow_tint * (0.94 + 0.10 * fine + grain);
	ROUGHNESS = 0.82 - 0.35*grain;
	SPECULAR = 0.32;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
