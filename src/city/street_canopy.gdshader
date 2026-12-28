shader_type spatial;

#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/leaf_rain.gdshaderinc"

uniform vec4 tint : source_color;

void vertex() {
	// CityBatch 合并了整排树冠。用静止位置为局部叶簇分相，球面接缝两侧保持一致。
	vec2 key = round((VERTEX.xz + VERTEX.y * vec2(0.41, 0.79)) * 32.0);
	float flex = smoothstep(-0.85, 0.65, NORMAL.y);
	float phase = dot(VERTEX.xz, vec2(0.31, 0.17));
	float sway = 0.13 + 0.09 * sin(TIME * 1.85 + phase) + 0.04 * sin(TIME * 3.1 + phase * 1.7);
	VERTEX.xz += foliage_weather.xz * (flex * sway);
	VERTEX.y += flex * leaf_rain_offset(key, TIME);
}

void fragment() {
	ALBEDO = tint.rgb;
	ROUGHNESS = 0.95;
}
