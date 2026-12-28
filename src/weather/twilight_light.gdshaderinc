// Both renderers use the same solar direction, day-locked palette and bank field.
// Desktop adds a high veil behind Sunshine; mobile colours its integrated volume here.
uniform sampler2D bank_map : repeat_enable, filter_linear;
uniform vec3 zenith_color : source_color;
uniform vec3 horizon_color : source_color;
uniform vec3 ground_horizon_color : source_color;
uniform vec3 ground_bottom_color : source_color;
uniform vec3 sun_direction;
uniform bool evening;
uniform int style;
uniform float afterglow;
uniform float strength;
uniform float cloud_amount;
uniform float dome_radius;

// 从球顶切点向外看，交点距离 / 云高。使用有理化形式避免高仰角相减损失精度。
float shell_slope(float up, float height) {
	float ratio = height / dome_radius;
	float k = 2.0 + ratio;
	return k / (up + sqrt(up * up + ratio * k));
}
#ifndef JH_CLOUD_CACHE
uniform vec2 bank_origin;
#endif

vec3 twilight_light(vec3 dir, vec2 volume) {
	float up = max(dir.y, 0.0);
	float facing = clamp(dot(dir, sun_direction), 0.0, 1.0);
	float broad = pow(facing, 4.0);
	float core = pow(facing, 72.0);
	float disc = smoothstep(0.99994, 0.99999, facing);
	float band = exp(-up * 6.0);
	vec3 sky = mix(zenith_color, horizon_color, band);
	sky += vec3(1.2, 0.81, 0.45) * (core * 0.23 + 4.0 * disc) * smoothstep(-0.14, 0.02, sun_direction.y);

#ifdef JH_CLOUD_CACHE
	float depth = volume.r;
	float light = clamp(volume.g / max(depth, 0.001), 0.0, 1.0);
	float daylight = smoothstep(-0.16, 0.39, sun_direction.y);
	vec3 cloud_lit = mix(vec3(0.004, 0.005, 0.012), vec3(0.95, 0.87, 0.78), daylight);
	sky = mix(sky, mix(zenith_color, cloud_lit, light * 0.6), depth);
	float broad_gain = 0.26;
#else
	vec2 uv = bank_origin + dir.xz * (0.21 * shell_slope(up, 5040.0));
	float n = textureLod(bank_map, uv, 0.0).r + 2.0 * cloud_amount - 1.0;
	// 桌面这层只是体积云背后的霾幕：不描自己的云块轮廓，省得和 Sunshine 的体积云
	// 变成两套形态（用户 2026-12-29 圈图指出：一排光滑椭球 vs 一圈硬边团块）。
	float depth = smoothstep(0.045, 0.52, n) * smoothstep(0.012, 0.15, up) * 0.62;
	float light = 1.0 - smoothstep(0.16, 0.62, n);
	float broad_gain = 0.14;
#endif
	// 暖光仅绕太阳展开，背日天空不跟着一起变橙。
	float facing_horizon = max(0.0, dot(normalize(dir.xz + vec2(1e-5)), normalize(sun_direction.xz + vec2(1e-5))));
	float arc = pow(facing_horizon, 3.0) * exp(-up * 1.8);
	vec3 high;
	vec3 low;
	vec3 base;
	vec3 rim;
	if (evening) {
		if (style == 0) {
			high = vec3(0.38, 0.075, 0.021);
			low = vec3(1.3, 0.145, 0.008);
			base = vec3(0.25, 0.042, 0.016);
			rim = vec3(2.3, 0.68, 0.094);
		} else {
			// 同一云场，随日轮在地平线下沉，金黄透光连续转成深红余晖。
			high = mix(vec3(0.55, 0.14, 0.053), vec3(0.092, 0.009, 0.016), afterglow);
			low = mix(vec3(2.0, 0.78, 0.11), vec3(1.1, 0.106, 0.002), afterglow);
			base = mix(vec3(0.25, 0.060, 0.025), vec3(0.035, 0.003, 0.004), afterglow);
			rim = mix(vec3(2.0, 0.63, 0.12), vec3(0.85, 0.048, 0.002), afterglow);
		}
	} else if (style == 0) {
		high = vec3(0.038, 0.012, 0.116);
		low = vec3(1.23, 0.126, 0.004);
		base = vec3(0.083, 0.009, 0.014);
		rim = vec3(2.9, 0.55, 0.025);
	} else if (style == 1) {
		high = vec3(0.09, 0.26, 0.35);
		low = vec3(2.25, 0.72, 0.048);
		base = vec3(0.24, 0.058, 0.043);
		rim = vec3(2.7, 0.43, 0.026);
	} else {
		high = vec3(0.10, 0.115, 0.145);
		low = vec3(1.66, 0.75, 0.32);
		base = vec3(0.084, 0.082, 0.093);
		rim = vec3(1.45, 0.45, 0.17);
		arc *= exp(-up * 4.8);
	}
	float falloff = evening ? 3.7 : (style == 2 ? 9.0 : 5.5);
	vec3 backdrop = mix(high, low, exp(-up * falloff));
	float sunward = smoothstep(0.0, 0.88, facing_horizon);
	// 背日面也按高度过渡；不用常量蓝底兜住另一半天空。
	backdrop = mix(mix(zenith_color, horizon_color, band), backdrop, sunward);
	backdrop += vec3(1.35, 0.45, 0.041) * core + vec3(8.0, 5.7, 1.8) * disc;
	float edge = light * (0.28 + 0.72 * light);
	vec3 bank = mix(zenith_color * 0.72, base, sunward) + rim * (arc + broad_gain * broad) * edge;
	vec3 col = mix(sky, mix(backdrop, bank, depth), strength);
	vec3 ground = mix(ground_horizon_color, ground_bottom_color, smoothstep(0.0, 0.16, -dir.y));
	return mix(ground, col, smoothstep(-0.004, 0.006, dir.y));
}
