shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.10, 0.18, 0.42);
uniform vec3 horizon_color : source_color = vec3(0.90, 0.58, 0.40);
uniform vec3 ground_horizon_color : source_color = vec3(0.20, 0.16, 0.15);
uniform vec3 ground_bottom_color : source_color = vec3(0.03, 0.03, 0.035);
uniform vec3 sun_direction = vec3(0.0, 0.1, -1.0);
uniform vec3 sun_glow_color : source_color = vec3(1.0, 0.55, 0.22);
uniform vec3 anti_glow_color : source_color = vec3(0.68, 0.28, 0.43);
uniform float warm_strength : hint_range(0.0, 1.5) = 0.8;
uniform float glow_strength : hint_range(0.0, 2.0) = 0.9;
uniform float anti_strength : hint_range(0.0, 1.0) = 0.35;
uniform float horizon_density : hint_range(1.0, 20.0) = 6.5;
uniform float energy_multiplier = 1.0;

void sky() {
	vec3 dir = normalize(EYEDIR);
	float y = dir.y;
	float hy = max(y, 0.0);
	float band = exp(-hy * horizon_density);
	float height_mix = smoothstep(0.0, 1.0, pow(clamp(hy / 0.62, 0.0, 1.0), 0.72));
	vec3 col = mix(horizon_color, zenith_color, height_mix);
	col = mix(col, horizon_color, band * 0.32);
	col += horizon_color * band * warm_strength * 0.08;

	vec3 sd = normalize(sun_direction);
	float sun_cos = clamp(dot(dir, sd), 0.0, 1.0);
	float broad = pow(sun_cos, 6.0);
	float mid = pow(sun_cos, 24.0);
	float core = pow(sun_cos, 140.0);
	float near_horizon = 0.25 + 0.75 * band;
	col += sun_glow_color * ((broad * 0.16 + mid * 0.22 + core * 0.42) * near_horizon * glow_strength * warm_strength);

	vec2 sh = normalize(sd.xz + vec2(1e-5));
	vec2 dh = normalize(dir.xz + vec2(1e-5));
	float anti = clamp(dot(dh, -sh) * 0.5 + 0.5, 0.0, 1.0);
	float anti_lobe = smoothstep(0.25, 0.95, anti);
	col += anti_glow_color * anti_lobe * band * anti_strength * warm_strength;

	float underground = clamp(-y / 0.16, 0.0, 1.0);
	vec3 ground = mix(ground_horizon_color, ground_bottom_color, smoothstep(0.0, 1.0, underground));
	float above = smoothstep(-0.004, 0.006, y);
	COLOR = mix(ground, col, above) * energy_multiplier;
}
