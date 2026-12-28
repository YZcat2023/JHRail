uniform vec3 zenith_color : source_color = vec3(0.10, 0.18, 0.42);
uniform vec3 horizon_color : source_color = vec3(0.90, 0.58, 0.40);
uniform vec3 ground_horizon_color : source_color = vec3(0.20, 0.16, 0.15);
uniform vec3 ground_bottom_color : source_color = vec3(0.03, 0.03, 0.035);
uniform vec3 sun_direction = vec3(0.0, 0.1, -1.0);
uniform bool evening = false;
uniform float evening_clouds = 1.0;
uniform vec3 sun_glow_color : source_color = vec3(1.0, 0.55, 0.22);
uniform vec3 anti_glow_color : source_color = vec3(0.68, 0.28, 0.43);
uniform float warm_strength : hint_range(0.0, 1.5) = 0.8;
uniform float glow_strength : hint_range(0.0, 2.0) = 0.9;
uniform float anti_strength : hint_range(0.0, 1.0) = 0.35;
uniform float horizon_density : hint_range(1.0, 20.0) = 6.5;
uniform float energy_multiplier = 1.0;

uniform float veil_amount;
uniform float veil_weight;
uniform int veil_style;
#ifndef JH_CLOUD_CACHE
uniform sampler2D veil_noise : repeat_enable, filter_linear_mipmap;
uniform vec2 veil_drift;
uniform vec2 veil_origin;

// Staggered, ragged cloudlets in banks, with perspective supplied by the layer.
float scales(vec2 p, float warp, float body, float wisps) {
	vec2 cell = p * vec2(32.0, 23.0) + vec2(warp, body) * 1.3;
	cell.x += floor(cell.y) * 0.5;
	vec2 id = floor(cell);
	vec2 jitter = fract(sin(vec2(dot(id, vec2(17.3, 31.7)), dot(id, vec2(72.1, 9.3)))) * 4375.2);
	float radius = length(fract(cell) - 0.5 + (jitter - 0.5) * 0.24);
	return 0.49 + (warp - 0.5) * 0.65 + (wisps - 0.5) * 0.31
		+ (0.27 - radius) * 0.55 + (jitter.x - 0.5) * 0.08;
}

#endif

// Project onto a high wind-sheared layer. Fade distant detail into horizon haze.
vec3 veil_light(vec3 sky_col, vec3 dir, float facing, float fire, vec2 volume) {
	float edge = mix(0.63, 0.45, veil_amount);
#ifdef JH_CLOUD_CACHE
	// 用体积积分出的不透明度、受光量代替薄云噪声。后续配色与桌面共用。
	float opacity = volume.r;
	float shade = 1.0 - clamp(volume.g / max(opacity, 0.001), 0.0, 1.0);
	float mass = edge + (opacity - 0.5) * 0.12 + shade * 0.08;
	float wisps = 0.65 - shade * 0.35;
#else
	vec2 p = dir.xz / (max(dir.y, 0.0) + 0.065) * 0.085 - veil_drift + veil_origin;
	float warp = texture(veil_noise, p * 0.52).r;
	vec2 stretch = veil_style == 0 ? vec2(1.65, 0.48) :
		(veil_style == 1 ? vec2(1.1, 0.95) : (veil_style == 2 ? vec2(2.3, 1.8) : vec2(0.78, 0.58)));
	vec2 uv = p * stretch + vec2(warp * 0.038, warp * 0.016);
	float body = texture(veil_noise, uv).r;
	float wisps = texture(veil_noise, uv * 3.17 + vec2(0.31, 0.76)).r;
	float mass = 0.46 * body + 0.32 * warp + 0.22 * wisps;
	if (veil_style == 1) {
		mass = scales(p, warp, body, wisps);
	} else if (veil_style == 3) {
		mass += 0.038;
	}
	float opacity = smoothstep(edge - 0.055, edge + 0.12, mass);
	float shade = smoothstep(edge + 0.05, edge + 0.24, mass);
#endif
	float haze = smoothstep(0.015, 0.18, dir.y);
	if (evening) {
		// Cool, shaded cloud bases; only thin edges facing the setting sun catch amber light.
		vec3 base = mix(zenith_color, horizon_color, 0.28) * (0.86 - 0.46 * shade);
		float rim = (1.0 - smoothstep(edge, edge + 0.15, mass)) * facing * warm_strength;
		vec3 lit_edge = base + vec3(0.86, 0.40, 0.065) * rim;
		return mix(sky_col, lit_edge, opacity * haze * veil_weight * evening_clouds * 0.88);
	}
	vec3 lit = mix(anti_glow_color, sun_glow_color, 0.28 + 0.72 * facing);
	vec3 shadow = mix(zenith_color, anti_glow_color, 0.27);
	vec3 cloud = mix(lit * (0.9 + facing * 0.28), shadow, shade);
	// Thin, sun-facing fringes transmit gold; dense cores absorb the low sun.
#ifdef JH_CLOUD_CACHE
	float detail = 0.12 - 0.32 * shade;
#else
	float detail = texture(veil_noise, uv * 12.7).r - 0.5;
#endif
	float depth = mass - edge + detail * 0.13 + 0.025;
	float cover = smoothstep(-0.028, 0.048, depth);
#ifdef JH_CLOUD_CACHE
	cover = opacity;
#endif
	float rim = 1.0 - smoothstep(0.0, 0.065, depth);
	float exposure = (0.12 + 0.88 * facing) * clamp(0.62 + detail + 1.9 * (wisps - 0.5), 0.04, 1.2);
	vec3 ember = mix(vec3(0.13, 0.009, 0.002), vec3(0.026, 0.001, 0.004),
		smoothstep(0.045, 0.15, depth));
	vec3 burning = ember + exposure * (rim * vec3(1.65, 0.19, 0.003)
		+ pow(rim, 5.0) * vec3(1.0, 0.51, 0.018));
	if (veil_style == 1) {
		burning = mix(vec3(1.7, 0.84, 0.16) * (0.22 + facing), vec3(0.04, 0.045, 0.085), smoothstep(0.0, 0.19, depth));
	}
	vec3 normal = mix(sky_col, cloud, opacity * haze * veil_weight * 0.57);
	return mix(normal, mix(sky_col, burning, cover * smoothstep(0.01, 0.115, dir.y)), fire);
}

vec3 twilight_light(vec3 dir, vec2 volume) {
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
	if (evening) {
		float facing = sqrt(broad);
		float arc = exp(-hy * 3.7) * facing;
		col = mix(col, vec3(1.0, 0.42, 0.055), arc * warm_strength);
		col += (vec3(1.15, 0.52, 0.14) * (mid * 0.4 + core * 0.65)
			+ vec3(5.0, 3.4, 1.6) * smoothstep(0.99988, 0.99996, sun_cos)) * warm_strength;
		if (veil_weight > 0.001) {
			col = veil_light(col, dir, facing, 0.0, volume);
		}
	} else {
		float near_horizon = 0.25 + 0.75 * band;
		col += sun_glow_color * ((broad * 0.16 + mid * 0.22 + core * 0.42) * near_horizon * glow_strength * warm_strength);

		vec2 sh = normalize(sd.xz + vec2(1e-5));
		vec2 dh = normalize(dir.xz + vec2(1e-5));
		float anti = clamp(dot(dh, -sh) * 0.5 + 0.5, 0.0, 1.0);
		float anti_lobe = smoothstep(0.25, 0.95, anti);
		col += anti_glow_color * anti_lobe * band * anti_strength * warm_strength;
		float fire = veil_weight * smoothstep(0.35, 0.72, warm_strength);
		vec3 dawn = mix(vec3(0.021, 0.014, 0.088), vec3(0.9, 0.072, 0.002),
			exp(-hy * 8.5) * (0.48 + 0.52 * broad));
		if (veil_style == 1) {
			dawn = mix(vec3(0.009, 0.039, 0.15), vec3(0.99, 0.49, 0.05), exp(-hy * 7.0) * (0.25 + 0.75 * broad));
		}
		dawn += vec3(1.5, 0.31, 0.006) * core + vec3(2.5, 1.4, 0.05) * pow(sun_cos, 830.0);
		dawn += vec3(6.0, 5.0, 2.0) * smoothstep(0.99988, 0.99996, sun_cos);
		if (veil_weight > 0.001) {
			col = veil_light(mix(col, dawn, fire), dir, broad, fire, volume);
		}
	}

	float underground = clamp(-y / 0.16, 0.0, 1.0);
	vec3 ground = mix(ground_horizon_color, ground_bottom_color, smoothstep(0.0, 1.0, underground));
	float above = smoothstep(-0.004, 0.006, y);
	return mix(ground, col, above) * energy_multiplier;
}
