shader_type spatial;
#include "res://src/weather/tree_wind.gdshaderinc"
uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D bark_tex : source_color, hint_default_white, repeat_enable;
uniform float bark_roughness = 1.0;
uniform bool use_color = false;
void vertex() {
	VERTEX += tree_bend(VERTEX, MODEL_MATRIX, TIME);
}
void fragment() {
	ALBEDO = tint.rgb * texture(bark_tex, UV).rgb * (use_color ? COLOR.rgb : vec3(1.0));
	ROUGHNESS = bark_roughness;
}
