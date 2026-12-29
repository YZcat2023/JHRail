shader_type spatial;
render_mode cull_back;
// 红布的收边、两端绷紧的斜褶和扣眼。按米而非字数定纹理尺度。
uniform vec2 dimensions;

void fragment() {
	vec2 edge = min(UV, 1.0 - UV) * dimensions;
	float crease = sin(edge.y * 26.0 - edge.x * 8.0) * exp(-edge.x * 1.3);
	float ripple = sin(UV.x * dimensions.x * 10.0 + UV.y * 1.6);
	float hem = 1.0 - smoothstep(0.025, 0.045, min(edge.x, edge.y));
	vec3 dye = vec3(0.69, 0.007, 0.026) * (0.95 + 0.055 * ripple + 0.14 * crease - 0.32 * hem);
	float eye = 1.0 - smoothstep(0.013, 0.022, abs(length(edge - vec2(0.10)) - 0.037));
	ALBEDO = mix(dye, vec3(0.62, 0.46, 0.18), eye);
	EMISSION = dye * 0.28;
	ROUGHNESS = 0.9 - eye * 0.5;
}
