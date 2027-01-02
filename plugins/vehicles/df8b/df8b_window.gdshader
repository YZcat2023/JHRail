shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back, diffuse_burley, specular_schlick_ggx;

// Adapted from the 25G window style: blue-gray tint, low roughness,
// strong but restrained reflected highlight, and real geometry behind it.
uniform vec4 glass_tint : source_color = vec4(0.045, 0.095, 0.13, 1.0);
uniform float transmission_alpha : hint_range(0.05, 0.75) = 0.28;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.72;

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float edge = pow(1.0 - facing, 4.0);
	ALBEDO = glass_tint.rgb;
	ROUGHNESS = mix(0.11, 0.045, edge);
	METALLIC = 0.04;
	SPECULAR = mix(0.62, 0.95, edge) * reflection_strength;
	EMISSION = glass_tint.rgb * (0.025 + edge * 0.08);
	ALPHA = clamp(transmission_alpha + edge * 0.20, 0.0, 0.85);
}
