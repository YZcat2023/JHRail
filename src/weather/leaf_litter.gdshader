shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

// 风程历史由 LeafFlight 积分，按叶龄取样，风速变化不会让叶片倒退。
uniform vec2 wind_path[65];
uniform vec2 partial_wind;
uniform float tick_age;
uniform float leaf_clock;
uniform float season_autumn : hint_range(0.0, 1.0) = 0.0;
uniform float litter_opacity : hint_range(0.0, 1.0) = 1.0;
uniform vec3 wind_direction = vec3(1.0, 0.0, 0.3);
uniform float wind_strength : hint_range(0.0, 1.0, 0.01) = 0.06;
uniform float wind_speed : hint_range(0.0, 10.0, 0.01) = 0.85;

varying float v_alpha;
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
	v_tint = mix(vec3(0.78, 0.50, 0.13), vec3(0.56, 0.33, 0.12), r0);
	v_tint = mix(v_tint, vec3(0.86, 0.64, 0.20), 0.45 * r1);
}

void fragment() {
	// 程序化叶片轮廓（UV: 0,0 叶柄 → 1,1 叶尖）：避免方形卡片浮在草地上。
	vec2 lp = UV * 2.0 - 1.0;
	float along = clamp(UV.y, 0.0, 1.0);
	float half_w = 0.46 * pow(max(sin(along * 3.14159265), 0.0001), 0.72);
	float edge = abs(lp.x) - half_w;
	float leaf_mask = 1.0 - smoothstep(-0.06, 0.025, edge);
	float alpha = v_alpha * leaf_mask;
	if (alpha < 0.015) {
		discard;
	}
	float mid_vein = 1.0 - smoothstep(0.0, 0.055, abs(lp.x));
	float ribs = 0.5 + 0.5 * cos((along * 6.5 - abs(lp.x) * 3.2) * 6.2831853);
	float vein = clamp(mid_vein * 0.55 + ribs * 0.25 * smoothstep(0.05, 0.35, abs(lp.x)), 0.0, 1.0);
	ALBEDO = v_tint * (0.86 + 0.22 * (1.0 - along)) * (1.0 - 0.22 * vein);
	ALPHA = alpha;
	ROUGHNESS = 0.86;
	SPECULAR = 0.18;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}