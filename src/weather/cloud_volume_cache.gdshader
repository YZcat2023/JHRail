shader_type canvas_item;
render_mode unshaded, blend_disabled;

// 与桌面共用 128³ R8 云体。只在缓存更新时步进，不采样视口颜色或深度。
uniform sampler3D shape_tex : filter_linear, repeat_enable;
uniform vec2 offset;
#define JH_CLOUD_CACHE
#include "res://src/weather/twilight_light.gdshaderinc"
uniform bool twilight;
uniform float coverage;

float field(vec3 p) {
	float n = textureLod(shape_tex, p, 0.0).r;
	float detail = textureLod(shape_tex, p * 3.47, 0.0).r;
	return n + 0.55 * (detail - 0.83);
}

void fragment() {
	// 上半球经纬图，横向无缝。天空像素不做步进。
	float az = (UV.x - 0.5) * TAU;
	float el = max(0.0, (UV.y * 288.0 - 0.5) / 287.0) * (0.5 * PI);
	vec3 dir = vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el));
	float slope = inversesqrt(dir.y * dir.y + 0.009);
	vec3 ray = vec3(dir.x * slope, 1.0, dir.z * slope);
	float thickness = mix(420.0, 1300.0, smoothstep(0.05, 0.72, dir.y));
	// 10 km 单元由 GDScript 将风与相机位移换算为 UV。
	vec3 step_uv = ray * (thickness / (10.0 * 10000.0));
	vec3 p = vec3(offset.x, 0.0879376, offset.y) + ray * (1400.0 / 10000.0) + 0.5 * step_uv;
	float threshold = 0.947 - 0.192 * coverage;
	float through = 1.0;
	float light = 0.0;
	for (int i = 0; i < 10 && coverage > 0.04; i++) {
		float h = (float(i) + 0.5) * 0.1;
		float edge = (h - 0.32) * (h - 0.32) * 0.255;
		float n = field(p) - edge;
		float a = clamp((n - threshold) * 23.0, 0.0, 0.96);
		if (a > 0.0) {
			float above = field(p + sun_direction * 0.024);
			float shadow = clamp((above - threshold - edge) * 24.0, 0.0, 1.0);
			float lit = clamp(0.87 + h * 0.34 - 0.77 * shadow, 0.0, 1.0);
			light += through * a * lit;
			through *= 1.0 - a;
			if (through < 0.018) { break; }
		}
		p += step_uv;
	}
	vec2 result = vec2(1.0 - through, light) * smoothstep(0.017, 0.18, dir.y) * smoothstep(0.04, 0.16, coverage);
	// 晨昏的散射、背日光和云缘着色也只在更新缓存时运行。
	if (twilight) {
		COLOR = vec4(twilight_light(dir, result), 1.0);
	} else {
		COLOR = vec4(result, 0.0, 1.0);
	}
}
