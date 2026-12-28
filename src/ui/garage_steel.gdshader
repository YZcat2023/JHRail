shader_type spatial;
#include "res://src/ui/garage_noise.gdshaderinc"

uniform vec3 paint : source_color;
uniform bool crane = false;
uniform bool masonry = false;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 pos;
varying vec3 face;
varying vec3 local_pos;
varying vec3 dims;

void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = abs(NORMAL);
	dims = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	local_pos = VERTEX;
}

void fragment() {
	vec3 base = paint;
	// 直接在梁面按米画警示带，黑漆与黄漆共享同一个边界和磨损层。
	if (crane && face.z > 0.5) {
		float t = abs(pos.x) - 0.53 * (pos.y - 9.16);
		float aa = max(0.001, fwidth(t) * 0.5);
		float stripe = 1.0 - smoothstep(0.19-aa, 0.19+aa, abs(fract(t + 0.5) - 0.5));
		base = mix(base, vec3(0.015, 0.021, 0.024), stripe * step(10.5, t) * step(t, 20.5));
	}
	vec2 p = vec2(pos.x + pos.z, pos.y + face.y * pos.z);
	float grit = garage_noise(p * 24.0);
	float fleck = garage_noise(p * 6.3) * 0.55 + grit * 0.45;
	float stain = garage_noise(p * vec2(5.5, 0.53) + fleck * 0.32);
	float dust = garage_noise(p * 0.67) * 0.4 + stain * 0.42 + grit * 0.18;
	float foot = 1.0 - smoothstep(0.0, 1.4, pos.y);
	vec3 edge_dist = (0.5 - abs(local_pos)) * dims + face * 100.0;
	float edges = 1.0 - smoothstep(0.0, 0.078, min(min(edge_dist.x, edge_dist.y), edge_dist.z));
	float rust = smoothstep(0.73, 0.91, fleck * 0.60 + stain * 0.40 + edges * 0.15 + foot * 0.08);
	rust *= (masonry || pos.y < 0.05) ? 0.14 : 1.0;
	base *= (0.48 + 0.74 * dust) * (1.0 - 0.38 * foot);
	base = mix(base, vec3(0.18, 0.065, 0.022) * (0.32 + grit), rust * 0.88);
	ALBEDO = mix(base, vec3(0.21, 0.215, 0.20), smoothstep(0.62, 0.82, fleck) * edges * 0.56);
	// 混凝土孔隙用米制采样；漆面以沿轧制方向的细纹、蚀坑和焊缝表现。
	vec2 micro = texture(relief, p * (masonry ? vec2(0.39) : vec2(0.74, 2.9))).xy - 0.5;
	float seam = smoothstep(0.003, 0.018, min(edge_dist.x, min(edge_dist.y, edge_dist.z)));
	vec2 chips = vec2(dFdx(rust), dFdy(rust));
	NORMAL_MAP = vec3(0.5 + micro * (masonry ? 1.2 : 0.46) - chips * 0.16, 1.0);
	METALLIC = masonry ? 0.0 : mix(0.32, 0.04, rust);
	ROUGHNESS = masonry ? 0.84 : 0.30 + dust * 0.33 + rust * 0.18;
	ALBEDO *= 0.86 + 0.14 * seam;
}
