shader_type canvas_item;
render_mode unshaded, blend_disabled;

// 在原来的 640×288 / 6 Hz 半球缓存内积分。每条视线只查一次大尺度云带。
uniform sampler3D shape_tex : filter_linear, repeat_enable;
uniform vec2 offset;
uniform vec2 bank_offset;
uniform vec4 layer;
uniform vec3 structure;
#define JH_CLOUD_CACHE
#include "res://src/weather/twilight_light.gdshaderinc"
uniform bool twilight;
uniform float coverage;

const int STEPS = 18;
const float INV_STEPS = 1.0 / float(STEPS);

void fragment() {
	float az = (UV.x - 0.5) * TAU;
	float el = max(0.0, (UV.y * 288.0 - 0.5) / 287.0) * (0.5 * PI);
	vec3 dir = vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el));
	// 高积雨云压缩取样跨度，避免只有 18 个样本时远端出现重复的切片。
	float thickness = min(layer.y, mix(780.0, 3600.0, smoothstep(0.05, 0.72, dir.y)));
	float entry = layer.x * shell_slope(dir.y, layer.x);
	float ceiling = layer.x + thickness;
	float path = ceiling * shell_slope(dir.y, ceiling) - entry;
	vec3 span = dir * (path / 14500.0);
	vec3 origin = vec3(offset.x, 0.0, offset.y) + dir * (entry / 14500.0);
	vec2 uv = bank_offset + dir.xz * ((entry + 0.24 * path) / 24000.0);
	vec2 field = textureLod(bank_map, uv, 0.0).rg;
	float bank = field.r + 2.0 * cloud_amount - 1.0;
	float threshold = 1.0 - clamp(bank, 0.0, 0.56);
	float detail_weight = layer.w * mix(2.8, 5.3, smoothstep(0.04, 0.25, dir.y));
	float absorption = min(0.86, layer.z * thickness * INV_STEPS * 0.19);
	float relief = textureLod(shape_tex, origin * 4.0, 0.0).r - 0.827;
	threshold -= relief * (0.33 + 0.95 * structure.z);
	float through = 1.0;
	float moment = 0.0;
	float peak = mix(0.39, 0.18, structure.y);
	float taper = mix(0.28, 0.52, structure.y);
	for (int i = 0; i < STEPS && bank > 0.018; i++) {
		float h = (float(i) + 0.5) * INV_STEPS;
		float dh = h - peak;
		vec3 p = origin + span * h;
		float n = textureLod(shape_tex, p, 0.0).r;
		n += detail_weight * (textureLod(shape_tex, p * 3.47, 0.0).r - 0.827);
		float a = smoothstep(-0.016, 0.11, n - threshold - dh * dh * taper) * absorption;
		moment += through * a * h;
		through *= 1.0 - a;
		if (through < 0.018) { break; }
	}
	float opacity = 1.0 - through;
	float light = 0.0;
	if (opacity > 0.001) {
		float h = moment / opacity;
		vec3 q = origin + span * mix(peak, h, 0.90) + sun_direction * 0.024;
		float above = textureLod(shape_tex, q, 0.0).r;
		above += detail_weight * (textureLod(shape_tex, q * 3.47, 0.0).r - 0.827);
		float far_light = textureLod(shape_tex, q + sun_direction * 0.024, 0.0).r;
		float occlusion = mix(above, far_light, 0.20) - threshold - (h - peak) * (h - peak) * taper;
		float storm = structure.z;
		float roll = 0.095 + relief + 0.65 * (above - 0.827) + 0.25 * (bank - 0.25) + (field.g - 0.5) * 0.33;
		occlusion = mix(occlusion + relief * 0.55, roll, 0.8 * storm);
		float shadow = smoothstep(-0.025, 0.24, occlusion) * mix(0.64, 1.0, opacity);
		light = opacity * clamp(0.91 + h * 0.36 - 0.81 * shadow, 0.0, 1.0);
	}
	vec2 result = vec2(opacity, light) * smoothstep(0.015, 0.16, dir.y) * smoothstep(0.0, 0.035, coverage);
	if (twilight) {
		COLOR = vec4(twilight_light(dir, result), 1.0);
	} else {
		COLOR = vec4(result, 0.0, 1.0);
	}
}
