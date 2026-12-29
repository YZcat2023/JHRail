shader_type spatial;
#include "res://src/ui/garage_noise.gdshaderinc"

uniform float daylight = 1.0;
uniform vec3 sunlight : source_color = vec3(1.0);
varying vec3 pos;
varying vec2 coord;

void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	coord = vec2(pos.x + pos.z, pos.y + abs(NORMAL.y) * pos.z);
}

void fragment() {
	float dust = garage_noise(coord * 2.4) * 0.65 + garage_noise(coord * vec2(17.0, 0.83)) * 0.35;
	float frame = smoothstep(0.0, 0.09, min(min(UV.x, 1.0-UV.x), min(UV.y, 1.0-UV.y)));
	float frosted = 0.34 + dust * 0.42 + frame * 0.24;
	// 压花长虹玻璃：竖肋有独立法线，远景足迹覆盖多个周期后平滑掉细纹。
	float rib = sin(coord.x * 148.0) * (1.0 - smoothstep(0.0, 0.06, fwidth(coord.x)));
	NORMAL_MAP = vec3(0.5 + 0.20 * rib, 0.5 + (dust - 0.5) * 0.10, 1.0);
	ROUGHNESS = 0.22 + dust * 0.21;
	ALBEDO = vec3(0.036, 0.064, 0.079) * frosted;
	vec3 lit = sunlight * vec3(1.02, 1.27, 1.36) * (0.64 + pos.y * 0.055);
	EMISSION = mix(vec3(0.005, 0.015, 0.035), lit, daylight) * frosted;
}
