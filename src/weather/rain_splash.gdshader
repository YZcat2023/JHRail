shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
// 雨滴水花：移植 Faraz-Portfolio/demo-2023-rain-puddle 的 Splashes（4×5 翻页图集 Splash.png）。
// 图集本身只有白色 + alpha，这里用普通透明混合和低饱和水色，避免加法混合把水花打成一片白。
uniform sampler2D splash_atlas : source_color, filter_linear_mipmap;
uniform float frame_cols = 4.0;
uniform float frame_rows = 5.0;
uniform float daylight = 1.0;
varying vec2 impact;
void vertex() {
	impact = INSTANCE_CUSTOM.xy;
}
float frame_alpha(vec2 uv, float frame) {
	vec2 cell = vec2(mod(frame, frame_cols), floor(frame / frame_cols));
	return texture(splash_atlas, (uv + cell) / vec2(frame_cols, frame_rows)).a;
}
void fragment() {
	float age = clamp(impact.x, 0.0, 1.0);
	float seed = impact.y;
	float frames = frame_cols * frame_rows;
	float frame = age * (frames - 1.0);
	float a = mix(frame_alpha(UV, floor(frame)), frame_alpha(UV, ceil(frame)), fract(frame));
	float light = smoothstep(0.0, 0.60, daylight);
	ALBEDO = vec3(0.34, 0.42, 0.50) * mix(0.42, 1.0, light);
	float fade = 1.0 - smoothstep(0.84, 1.0, age);
	ALPHA = a * fade * mix(0.18, 0.30, seed) * mix(0.72, 1.0, light);
}
