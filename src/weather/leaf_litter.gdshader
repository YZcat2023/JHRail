shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

// 树下落叶层（MultiMesh 实例）：秋季在落叶树根周铺开，起风后被刮起、翻卷、顺风飘走并淡出。
// 由 PropMeshFactory.set_season / set_wind 统一写入 season_autumn、wind_direction、wind_strength、wind_speed。
uniform float season_autumn : hint_range(0.0, 1.0) = 0.0;
uniform float litter_opacity : hint_range(0.0, 1.0) = 1.0;
uniform vec3 wind_direction = vec3(1.0, 0.0, 0.3);
uniform float wind_strength : hint_range(0.0, 1.0, 0.01) = 0.06;
uniform float wind_speed : hint_range(0.0, 10.0, 0.01) = 0.85;

varying float v_alpha;
varying vec3 v_tint;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float r0 = INSTANCE_CUSTOM.x;
	float r1 = INSTANCE_CUSTOM.y;
	float r2 = INSTANCE_CUSTOM.z;
	float r3 = INSTANCE_CUSTOM.w;
	// PropMeshFactory.set_wind: wind_strength = 0.06 + 0.36 * 风级
	float wind01 = clamp((wind_strength - 0.06) / 0.36, 0.0, 1.0);
	// 缓慢阵风，使落叶成阵被刮起而不是恒速平移
	float gust = 0.70 + 0.30 * sin(TIME * (0.45 + 0.55 * wind_speed) + origin.x * 0.06 + origin.z * 0.045);
	float w = wind01 * gust;
	float threshold = 0.20 + 0.60 * r1;
	float blown = smoothstep(threshold, threshold + 0.22, w);

	vec3 wdir = normalize(vec3(wind_direction.x, 0.0, wind_direction.z) + vec3(0.0001, 0.0, 0.0));
	vec3 perp = vec3(-wdir.z, 0.0, wdir.x);
	float travel = mix(10.0, 28.0, r0) * (0.5 + 0.8 * w);
	float rate = (0.055 + 0.075 * wind_speed) * (0.65 + 0.7 * r2) * (0.35 + 0.65 * w);
	float cyc = fract(TIME * rate + r3);

	vec3 v = VERTEX;
	float spin = cyc * 17.0 + r0 * 6.2831;
	float ay = spin;
	float ax = sin(spin * 0.7 + r1 * 6.2831) * 1.25 * blown;
	float az = cos(spin * 0.9 + r2 * 6.2831) * 1.05 * blown;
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
	float lift = arc * mix(0.25, 1.15, r2) * (0.35 + 0.75 * w);
	float flutter = sin(TIME * (4.5 + 4.0 * r1) + r3 * 19.0) * 0.30 * arc;
	vec3 offset = wdir * (travel * cyc * blown) + vec3(0.0, lift * blown, 0.0) + perp * (flutter * blown);
	// 用实例基向量把世界偏移换回局部空间（基向量正交，含统一缩放）。
	vec3 bx = MODEL_MATRIX[0].xyz;
	vec3 by = MODEL_MATRIX[1].xyz;
	vec3 bz = MODEL_MATRIX[2].xyz;
	float s2 = max(dot(bx, bx), 0.0001);
	VERTEX = v + vec3(dot(bx, offset), dot(by, offset), dot(bz, offset)) / s2;

	float fade = smoothstep(0.0, 0.10, cyc) * (1.0 - smoothstep(0.82, 1.0, cyc));
	v_alpha = season_autumn * litter_opacity * mix(1.0, fade, step(0.001, blown));
	v_tint = mix(vec3(0.78, 0.50, 0.13), vec3(0.56, 0.33, 0.12), r0);
	v_tint = mix(v_tint, vec3(0.86, 0.64, 0.20), 0.45 * r2);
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