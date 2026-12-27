shader_type canvas_item;
render_mode unshaded, blend_disabled;

// 与桌面共用 128³ R8 云体。只在缓存更新时步进，不采样视口颜色或深度。
uniform sampler3D shape_tex : filter_linear, repeat_enable;
uniform vec2 offset;
#define JH_CLOUD_CACHE
#include "res://src/weather/twilight_light.gdshaderinc"
uniform bool twilight;
uniform float coverage;

const int STEPS = 18;
const float INV_STEPS = 1.0 / float(STEPS);

void fragment() {
	// 上半球经纬图，横向无缝。天空像素不做步进。
	float az = (UV.x - 0.5) * TAU;
	float el = max(0.0, (UV.y * 288.0 - 0.5) / 287.0) * (0.5 * PI);
	vec3 dir = vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el));
	float slope = inversesqrt(dir.y * dir.y + 0.009);
	vec3 ray = vec3(dir.x * slope, 1.0, dir.z * slope);
	float thickness = mix(420.0, 1300.0, smoothstep(0.05, 0.72, dir.y));
	// 10 km 单元由 GDScript 将风与相机位移换算为 UV。
	vec3 span = ray * (thickness / 10000.0);
	vec3 origin = vec3(offset.x, 0.0879376, offset.y) + ray * 0.14;
	float threshold = 0.942 - 0.192 * coverage;
	// 低仰角步距大，降低细噪声权重，避免稀疏云边重复成排。
	float detail_weight = mix(0.39, 0.55, smoothstep(0.04, 0.25, dir.y));
	float through = 1.0;
	// 按每个样本对最终不透明度的贡献，累计可见云层的深度一阶矩。
	float moment = 0.0;

	for (int i = 0; i < STEPS && coverage > 0.04; i++) {
		float h = (float(i) + 0.5) * INV_STEPS;
		float dh = h - 0.32;
		float edge = dh * dh * 0.255;
		vec3 p = origin + span * h;
		float n = textureLod(shape_tex, p, 0.0).r;
		float detail = textureLod(shape_tex, p * 3.47, 0.0).r;
		n += detail_weight * (detail - 0.83);
		float a = smoothstep(-0.016, 0.063, n - threshold - edge) * 0.62;
		moment += through * a * h;
		through *= 1.0 - a;
		if (through < 0.018) { break; }
	}
	float opacity = 1.0 - through;
	float light = 0.0;
	if (opacity > 0.001) {
		// 在连续的加权深度上求一次近、远遮光。逐层求硬阴影会露出等距切片。
		float h = moment / opacity;
		vec3 p = origin + span * mix(0.32, h, 0.90);
		vec3 q = p + sun_direction * 0.024;
		float edge = (h - 0.32) * (h - 0.32) * 0.255;
		float above = textureLod(shape_tex, q, 0.0).r;
		above += 0.45 * (textureLod(shape_tex, q * 3.47, 0.0).r - 0.83);

		float far_light = textureLod(shape_tex, q + sun_direction * 0.024, 0.0).r;
		float occlusion = mix(above, far_light, 0.20) - threshold - edge;
		float shadow = smoothstep(-0.034, 0.059, occlusion) * mix(0.64, 1.0, opacity);
		light = opacity * clamp(0.87 + h * 0.34 - 0.78 * shadow, 0.0, 1.0);
	}
	vec2 result = vec2(opacity, light) * smoothstep(0.017, 0.18, dir.y) * smoothstep(0.04, 0.16, coverage);
	// 晨昏的散射、背日光和云缘着色也只在更新缓存时运行。
	if (twilight) {
		COLOR = vec4(twilight_light(dir, result), 1.0);
	} else {
		COLOR = vec4(result, 0.0, 1.0);
	}
}
