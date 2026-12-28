shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, specular_schlick_ggx;
// 天窗玻璃：半透明青玻璃，白天透出一层柔和的日光，不做纯白亮带也不投影。
uniform vec3 tint : source_color = vec3(0.60, 0.76, 0.86);
uniform vec3 glow : source_color = vec3(0.50, 0.68, 0.82);
uniform float base_alpha = 0.34;
uniform float glow_energy = 0.5;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float f = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	float streak = 0.5 + 0.5 * sin(wpos.x * 6.5);
	ALBEDO = tint * (0.86 + 0.14 * streak);
	ALPHA = clamp(base_alpha + f * 0.46, 0.0, 0.86);
	EMISSION = glow * glow_energy * (0.7 + 0.3 * streak);
	ROUGHNESS = 0.06 + f * 0.05;
	SPECULAR = 0.9;
}
