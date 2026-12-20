shader_type spatial;
render_mode cull_disabled, depth_draw_always;

uniform sampler2D soil_detail : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D soil_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D farm_mask : filter_linear, repeat_disable;
uniform vec4 mask_rect = vec4(-500.0, -500.0, 1000.0, 1000.0);
uniform vec2 warp_phase = vec2(0.0, 0.0);
uniform int field_count = 0;
uniform ivec2 field_grid = ivec2(9, 10);
uniform vec2 field_centers[96];
uniform vec2 field_rows[96];
uniform vec3 field_colors[96];
uniform vec4 field_canopy[96];
uniform float field_height[96];
instance uniform bool is_canopy = false;
uniform float field_state[96];
uniform float field_row_spacing[96];
uniform float season = 1.0;
uniform float wetness = 0.0;
uniform float frost = 0.0;

uniform float snow_cover = 0.0;
uniform float snow_thickness_m = 0.13;
uniform float retention = 0.93;
uniform sampler2D snow_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
#include "res://src/weather/surface_snow.gdshaderinc"
varying vec3 world_pos;
varying float farm_up;

float hash21(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return s;
}

// 与 FarmlandField.warp_at() 完全同式：CPU 分类和 GPU 地表分田共享同一条曲边。
vec2 field_warp(vec2 p) {
	return vec2(
		sin(p.y * 0.0105 + p.x * 0.0031 + warp_phase.x) * 7.5 + sin(p.y * 0.0240 - p.x * 0.0080 + 1.7) * 2.6 + sin((p.x + p.y) * 0.0390 + 0.4) * 0.7,
		cos(p.x * 0.0112 - p.y * 0.0038 + warp_phase.y) * 7.5 + cos(p.x * 0.0220 + p.y * 0.0070 + 2.2) * 2.6 + cos((p.x - p.y) * 0.0360 + 1.1) * 0.7
	);
}

int field_at(vec2 p, out float boundary) {
	vec2 q = p + field_warp(p);
	float d1 = 1.0e9;
	float d2 = 1.0e9;
	int owner = 0;
	// 田块按 9x10 抖动格排布；最近田心与次近田心都在 q 所在格子的 3x3 邻域内（已用 30 万点核验）。
	int cx = clamp(int(round((q.x + 448.0) / 112.0)), 0, field_grid.x - 1);
	int cz = clamp(int(round((q.y + 450.0) / 100.0)), 0, field_grid.y - 1);
	for (int oz = -1; oz <= 1; oz++) {
		int zz = cz + oz;
		if (zz < 0 || zz >= field_grid.y) { continue; }
		for (int ox = -1; ox <= 1; ox++) {
			int xx = cx + ox;
			if (xx < 0 || xx >= field_grid.x) { continue; }
			int i = zz * field_grid.x + xx;
			if (i >= field_count) { continue; }
			vec2 v = q - field_centers[i];
			float d = dot(v, v);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				owner = i;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	boundary = sqrt(d2) - sqrt(d1);
	return owner;
}

void vertex() {
	farm_up = (MODEL_NORMAL_MATRIX * NORMAL).y;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (is_canopy) {
		float edge_distance;
		int id = field_at(world_pos.xz, edge_distance);
		float rise = smoothstep(14.0, 42.0, distance(CAMERA_POSITION_WORLD.xz, world_pos.xz));
		VERTEX.y += field_height[id] * rise;
	}
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 uv = (p - mask_rect.xy) / mask_rect.zw;
	if (uv != clamp(uv, vec2(0.0), vec2(1.0))) { discard; }
	float mask = texture(farm_mask, uv).r;
	if (mask < 0.5) { discard; }
	float bund_v = clamp(1.0 - COLOR.r, 0.0, 1.0);
	float boundary;
	int owner = field_at(p, boundary);
	float state = field_state[owner];
	vec2 row = field_rows[owner];
	float spacing = max(field_row_spacing[owner], 0.18);

	float broad = fbm(p * 0.085 + 13.0);
	float mid = fbm(p * 0.42 + 4.7);
	float micro = vnoise(p * 5.3) * 0.55 + vnoise(p * 13.0) * 0.45;

	// 垄沟与跨行微地形：远处根据屏幕导数淡出，防止摩尔纹。
	float across = dot(p, vec2(-row.y, row.x));
	float along = dot(p, row);
	// 同步 FarmlandField 的植株留空范围，横埂止于纵沟。
	vec2 offset = p - field_centers[owner];
	vec2 span = vec2(14.0 + float(owner % 7) * 1.5, 36.0 + float(owner % 5) * 5.0);
	vec2 plot = vec2(dot(offset, vec2(-row.y, row.x)), dot(offset, row)) / span + 0.5;
	plot.y += floor(plot.x) * 0.37;
	vec2 bank_dist = abs(plot - round(plot)) * span;
	vec2 pixel = max(vec2(0.025), 0.5 * vec2(fwidth(across), fwidth(along)));
	vec2 width = vec2(0.69, 0.42) + 0.12 * (mid - 0.5);
	vec2 banks = clamp((width + pixel - bank_dist) / (2.0 * pixel), vec2(0.0), min(vec2(1.0), width / pixel));
	float ditch = clamp((0.26 + pixel.x - bank_dist.x) / (2.0 * pixel.x), 0.0, min(1.0, 0.26 / pixel.x));
	float wobble = spacing * (0.09 * sin(along * 0.31) + 0.07 * (mid - 0.5));
	float wave = 0.5 + 0.5 * cos((across + wobble) * 6.2831853 / spacing);
	float lod = clamp(fwidth(across) / spacing * 1.7, 0.0, 1.0);
	wave = mix(wave, 0.5, lod);
	float ridge = mix(0.5, wave, 0.52 + 0.42 * mid);

	// field_state: 0=收割裸地/留茬，1=旱作，2=水田/藕田（有苗），3=精耕菜地，4=未播种的泡田水面。
	float paddy = step(1.5, state) * step(state, 2.5);
	float veg = step(2.5, state) * step(state, 3.5);
	float flood = step(3.5, state);
	float bare = 1.0 - smoothstep(0.45, 1.45, state);
	// 基础土色统一压深到湿润深褐土（原目录土色过亮会晒成白沙）
	vec3 soil = field_colors[owner] * vec3(0.112, 0.098, 0.101);
	soil *= 0.76 + 0.42 * broad + 0.16 * (mid - 0.5);
	float furrow_strength = mix(0.18, 0.62, clamp(bare + veg * 0.72, 0.0, 1.0));
	vec3 dry_soil = soil * mix(0.80, 1.24, ridge * furrow_strength + (1.0 - furrow_strength) * 0.45);
	// 只提取地表照片的明暗和细碎法线，土色仍由每块田和湿度控制。
	vec2 soil_uv = p * 0.24 + vec2(broad, mid) * 0.13;
	float grain = dot(texture(soil_detail, soil_uv).rgb, vec3(0.30, 0.58, 0.12));
	vec2 clods = texture(soil_normal, soil_uv).rg * 2.0 - 1.0;
	dry_soil *= (0.80 + 0.38 * micro) * clamp(0.55 + 2.3 * sqrt(grain), 0.55, 1.65);

	// 收割后散落的短秸秆：随行向偏转，亚像素时淡出。
	vec2 cell = vec2(along, across) * 3.4;
	vec2 id = floor(cell);
	float seed = hash21(id);
	vec2 local = fract(cell) - 0.5;
	local -= 0.33 * (vec2(hash21(id + 7.0), hash21(id - 4.0)) - 0.5);
	float angle = (seed - 0.5) * 2.6;
	vec2 axis = vec2(cos(angle), sin(angle));
	float edge = length(local - axis * clamp(dot(local, axis), -0.26, 0.26));
	float aa = max(fwidth(cell.x) + fwidth(cell.y), 0.001);
	float straw = (1.0 - smoothstep(0.01, 0.024 + aa * 0.35, edge)) * (1.0 - smoothstep(0.04, 0.27, aa));
	dry_soil = mix(dry_soil, vec3(0.22, 0.128, 0.043), straw * bare * step(0.42, seed) * 0.70);
	// 水深由低频泥滩决定，水纹与播种方向无关。
	float basin = 0.58 * broad + 0.34 * mid + 0.08 * micro;
	float water_l = smoothstep(0.22, 0.60, basin);
	float water_mix = mix(0.46 + 0.52 * water_l, 0.96, flood) * max(paddy, flood);
	vec3 water_col = mix(vec3(0.026, 0.032, 0.018), vec3(0.026, 0.061, 0.047), water_l);
	vec3 col = mix(dry_soil, mix(soil * 0.68, water_col, water_mix), max(paddy, flood));
	// 近处垄侧受光，远处用当季冠层覆盖接替逐级减密的模型。
	float dist = length(CAMERA_POSITION_WORLD.xz - p);
	float dry = 1.0 - max(paddy, flood);
	float slope = sin((across + wobble) * 6.2831853 / spacing) * (1.0 - lod);
	vec2 bump = vec2(-row.y, row.x) * slope * (0.10 + 0.23 * mid);
	bump += vec2(clods.x, -clods.y) * 0.82 * (1.0 - smoothstep(5.0, 24.0, dist));
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(bump.x, 0.0, bump.y) * dry);
	vec4 canopy = field_canopy[owner];
	// 单行不足一像素时保留成组垄带；在田界处也按屏幕足迹滤波。
	float footprint = fwidth(across);
	float bed_width = spacing * max(3.0, ceil(2.4 / spacing));
	float bed_phase = (across + wobble) / bed_width;
	float bed = cos(6.2831853 * bed_phase) * (1.0 - smoothstep(0.16, 0.52, footprint / bed_width));
	float vigor = smoothstep(0.0, 1.0, canopy.a);
	float cover = vigor * (1.0 - flood);
	float shade = 0.94 + 0.20 * (mid - 0.5) + 0.10 * sin(p.x * 0.11 + p.y * 0.07)
		+ 0.032 * bed + 0.16 * (ridge - 0.5);
	col *= 1.0 - cover * ridge * 0.38;
	if (is_canopy) {
		if (dist <= 14.0 || canopy.a <= 0.02 || bund_v > 0.1 || mask < 0.68 ||
				boundary < 1.30 || bank_dist.x < 0.75 || bank_dist.y < 0.48) { discard; }
		float density = smoothstep(14.0, 37.0, dist) * mix(0.48, 1.0, vigor);
		if (micro > density + 0.24 * (ridge - 0.5)) { discard; }
		col = canopy.rgb * shade;
		water_mix = 0.0;
	}

	// 田埂：共享曲边上覆一条压实土/草埂；干田偏土色，水田偏深湿土。
	float bund_w = 0.78;
	float edge_px = max(0.02, 0.5 * fwidth(boundary));
	float bund = clamp((bund_w + edge_px - boundary) / (2.0 * edge_px), 0.0, min(1.0, bund_w / edge_px));
	vec3 bund_col = vec3(0.052, 0.042, 0.028) * (0.78 + 0.42 * broad + 0.16 * (micro - 0.5));
	float grass = smoothstep(0.55, 0.82, fbm(p * 0.26 + 31.0)) * (1.0 - max(paddy, flood * 0.65) * 0.75);
	bund_col = mix(bund_col, vec3(0.050, 0.085, 0.032), grass * 0.50);
	float shoulder = max(banks.x, banks.y);
	vec3 bank = mix(bund_col, vec3(0.032, 0.060, 0.014), smoothstep(0.29, 0.64, mid));
	col = mix(col, bank * (0.58 + 0.65 * micro), shoulder);
	float channel_water = max(max(paddy, flood), wetness);
	col = mix(col, mix(soil * 0.45, water_col * 0.62, channel_water), ditch);
	water_mix = water_mix * (1.0 - shoulder) + ditch * channel_water;
	col = mix(col, bund_col, bund);

	// 梯田梯壁 / 田埂唇边：湿土夹草的压实面，不画水纹、不反光。
	vec3 terr_bund = vec3(0.050, 0.040, 0.024) * (0.80 + 0.42 * broad + 0.20 * (micro - 0.5));
	float tgrass = smoothstep(0.42, 0.76, fbm(p * 0.55 + 17.0));
	terr_bund = mix(terr_bund, vec3(0.050, 0.088, 0.030), tgrass * 0.62);
	col = mix(col, terr_bund, bund_v * 0.92);

	// 实体田埂：蓝通道标记，绿通道从坡脚到埂顶。
	if (COLOR.b < 0.5) {
		vec3 clay = vec3(0.090, 0.054, 0.027);
		vec3 turf = vec3(0.055, 0.094, 0.023);
		col = mix(clay, turf, smoothstep(0.38, 0.63, tgrass + 0.28 * (1.0 - COLOR.g)));
		col *= (0.55 + 0.60 * COLOR.g) * (0.52 + 2.4 * sqrt(grain));
	}
	// 季节、降雨、霜冻：冬季收割裸地中性偏冷；湿土变深且更亮滑。
	float w = clamp(wetness, 0.0, 1.0);
	col *= is_canopy ? mix(1.0, 0.74, w * 0.62) : mix(1.0, 0.67, w * (1.0 - paddy * 0.6));
	float winter = step(2.5, season);
	col = mix(col, col * vec3(0.90, 0.92, 0.96), winter * 0.32);
	col = mix(col, vec3(0.68, 0.74, 0.82), clamp(frost, 0.0, 1.0) * 0.18);

	ALBEDO = col;
	// 水面（有苗稻田浅水 / 未播种泡田）：低粗糙度 + 高镜面反射天空；泡田水面最平滑。
	water_mix *= (1.0 - bund_v) * (1.0 - bund);
	if (water_mix > 0.0) {
		vec2 ripple = vec2(vnoise(p * vec2(1.6, 5.4) + TIME * 0.42),
			vnoise(p * vec2(3.1, 0.85) - TIME * 0.31)) - 0.5;
		vec3 tilt = vec3(ripple.x, 0.0, ripple.y) * 0.085 * water_mix;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * tilt);
	}
	float water_rough = mix(0.36, 0.13, flood * (0.35 + 0.65 * water_l));
	ROUGHNESS = mix(mix(0.98, 0.86, w) - 0.02 * mid, water_rough, water_mix);
	SPECULAR = mix(mix(0.045, 0.105, w), mix(0.38, 0.52, flood), water_mix);
	if (snow_cover > 0.0) {
		vec3 tint, sn;
		float rough, amount;
		surface_snow(VIEW_MATRIX, world_pos, farm_up, tint, sn, rough, amount);
		ALBEDO = mix(col, tint, amount);
		NORMAL = normalize(mix(NORMAL, sn, amount));
		ROUGHNESS = mix(ROUGHNESS, rough, amount);
		SPECULAR = mix(SPECULAR, 0.28, amount);
	}

}
