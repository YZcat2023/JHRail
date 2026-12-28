shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

// 风程历史由 LeafFlight 积分，按叶龄取样，风速变化不会让叶片倒退。
uniform vec2 wind_path[65];
uniform vec2 partial_wind;
uniform float tick_age;
uniform float leaf_clock;
uniform int leaf_form = 1; // tint family follows the originating deciduous species.
uniform float season_autumn : hint_range(0.0, 1.0) = 0.0;
uniform float litter_opacity : hint_range(0.0, 1.0) = 1.0;
uniform vec3 wind_direction = vec3(1.0, 0.0, 0.3);
uniform float wind_strength : hint_range(0.0, 1.0, 0.01) = 0.06;

uniform float wind_speed : hint_range(0.0, 10.0, 0.01) = 0.85;

// 4×2 叶片图集：明暗及叶脉、枯斑、残绿分布、轮廓。按数据读取，不做 sRGB 转换。
uniform sampler2D leaf_atlas : filter_linear_mipmap, repeat_disable;

varying float v_alpha;
varying float v_green;
varying vec3 v_tint;

void vertex() {
	float r0 = INSTANCE_CUSTOM.x;
	float r1 = INSTANCE_CUSTOM.y;
	float height = max(INSTANCE_CUSTOM.z, 0.0);
	float r3 = INSTANCE_CUSTOM.w;
	float flying = step(0.1, height);
	float duration = mix(7.0, 14.0, r1);
	float age = mod(leaf_clock + r3 * 24.0, 24.0);
	float cyc = clamp(age / duration, 0.0, 1.0);
	float sample_index = clamp((age - tick_age) * 4.0, 0.0, 63.99);
	int i = int(floor(sample_index));
	vec2 drift = partial_wind * min(age / max(tick_age, 0.0001), 1.0);
	drift += mix(wind_path[i], wind_path[i+1], fract(sample_index));
	float spin = age * (1.4 + r1) + r0 * 6.2831;
	float ay = spin * flying;
	float ax = sin(spin * 0.7 + r1 * 6.2831) * 0.92 * flying;
	float az = cos(spin * 0.9 + r3 * 6.2831) * 0.81 * flying;
	vec3 v = VERTEX;
	// 仅取实例常量，翻卷或风向变化时不换叶形、颜色。
	float tile = floor(clamp(r1, 0.0, 0.9999) * 8.0);
	vec2 uv = UV;
	if (r1 > 0.5) { uv.x = 1.0 - uv.x; }
	UV = (uv + vec2(mod(tile, 4.0), floor(tile / 4.0))) * vec2(0.25, 0.5);
	v.y *= mix(0.66, 0.81, r3);
	v.x *= mix(0.81, 1.0, r0);
	float cy = cos(ay);
	float sy = sin(ay);
	float cx = cos(ax);
	float sx = sin(ax);
	float cz = cos(az);
	float sz = sin(az);
	mat3 rot = mat3(
		vec3(cy * cz, sy * cz, -sz),
		vec3(cy * sz * sx - sy * cx, sy * sz * sx + cy * cx, cz * sx),
		vec3(cy * sz * cx + sy * sx, sy * sz * cx - cy * sx, cz * cx));
	v = rot * v;

	float arc = sin(cyc * 3.14159265);
	vec2 swing = vec2(sin(spin), cos(spin * 0.74)) * 0.22 * arc;
	vec2 planar = (drift * (0.66 + 0.30 * r0) + swing) * flying;
	float lift = height * (1.0 - cyc) + flying * min(height * 0.025, 0.08) * sin(spin * 1.7) * arc;
	vec3 offset = vec3(planar.x, lift, planar.y);
	// 用实例基向量把世界偏移换回局部空间（基向量正交，含统一缩放）。
	vec3 bx = MODEL_MATRIX[0].xyz;
	vec3 by = MODEL_MATRIX[1].xyz;
	vec3 bz = MODEL_MATRIX[2].xyz;
	float s2 = max(dot(bx, bx), 0.0001);
	VERTEX = v + vec3(dot(bx, offset), dot(by, offset), dot(bz, offset)) / s2;

	float fade = smoothstep(0.0, 0.10, cyc) * (1.0 - smoothstep(0.82, 1.0, cyc));
	v_alpha = season_autumn * litter_opacity * mix(1.0, fade, flying);
	float hue = fract(5.0 * r0 + 3.0 * r3 + float(leaf_form) * 0.31);
	v_tint = mix(vec3(0.20, 0.085, 0.034), vec3(0.51, 0.19, 0.045), smoothstep(0.0, 0.31, hue));
	v_tint = mix(v_tint, vec3(0.93, 0.43, 0.045), smoothstep(0.31, 0.62, hue));
	v_tint = mix(v_tint, vec3(0.96, 0.76, 0.16), smoothstep(0.62, 1.0, hue));
	v_tint = mix(v_tint, vec3(0.52, 0.37, 0.22), 0.86 * smoothstep(0.72, 1.0, r0));
	v_green = smoothstep(0.82, 0.96, fract(r0 * 9.0 + r1 * 11.0));
}

void fragment() {
	// 最小保留每格 8×8，避免远处混入相邻叶形。
	vec2 pixels = UV * vec2(textureSize(leaf_atlas, 0));
	float footprint = max(length(dFdx(pixels)), length(dFdy(pixels)));
	vec4 leaf = textureLod(leaf_atlas, UV, clamp(log2(max(1.0, footprint)), 0.0, 5.0));
	float alpha = v_alpha * leaf.a;
	if (alpha < 0.015) {
		discard;
	}
	vec3 tint = mix(v_tint, vec3(0.32, 0.44, 0.075), v_green * leaf.b * 0.85);
	ALBEDO = tint * leaf.r * mix(vec3(1.0), vec3(0.68, 0.38, 0.28), leaf.g);
	ALPHA = alpha;
	ROUGHNESS = 0.86;
	SPECULAR = 0.18;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}





