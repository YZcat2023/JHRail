shader_type sky;

#include "res://src/weather/twilight_light.gdshaderinc"

void sky() {
	COLOR = twilight_light(normalize(EYEDIR), vec2(0.0));
}
