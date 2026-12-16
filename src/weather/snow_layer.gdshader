shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

// 近景积雪层：遮罩来自稀疏碰撞采样；多尺度风积雪漂移 + 物理厚度参数（小/中/大）。
// 不修改任何源模型/网格/UV：全部通过独立雪层平面、全局参数与顶点位移实现。
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D snow_mask : filter_linear, repeat_disable;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float snow_thickness_m : hint_range(0.02, 0.35) = 0.13;
uniform vec2 center_xz = vec2(0.0, 0.0);
uniform float half_extent = 64.0;
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float drift_freq = 0.072;
uniform vec3 snow_tint : source_color = vec3(0.90, 0.92, 0.95);
// 地表高度图（R8 编码 ground_min..ground_max），由 SnowAccumulation 从 TerrainField 烘焙。
uniform sampler2D ground_h_tex : filter_linear, repeat_disable;
uniform float ground_min = 0.0;
uniform float ground_max = 0.0;
uniform float ground_half = 500.0;

varying vec2 v_world_xz;
#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/drift.gdshaderinc"

float ground_h_at(vec2 wxz) {
	vec2 guv = clamp((wxz + vec2(ground_half)) / (2.0 * ground_half), vec2(0.0), vec2(1.0));
	return mix(ground_min, ground_max, textureLod(ground_h_tex, guv, 0.0).r);
}

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.56);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 r = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = r * p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return v;
}

vec2 wind_space(vec2 wxz, vec2 wdir) {
	vec2 perp = vec2(-wdir.y, wdir.x);
	return vec2(dot(wxz, wdir) * 0.52, dot(wxz, perp));
}

float drift_at(vec2 wxz, vec2 wdir) {
	return fbm(wind_space(wxz, wdir) * drift_freq);
}

// 雪面雪包/雪团起伏（约 -0.6..0.6）：与 patch_snow.gdshader 同式同参数，保证两层雪面起伏对齐。
float snow_lumps(vec2 p, float fine_gain) {
	mat2 turn = mat2(vec2(0.799, 0.601), vec2(-0.601, 0.799));
	mat2 turn2 = turn * turn;
	float broad = 0.42 * drift_noise(turn2 * p * 0.55 + vec2(1.3, 4.2));
	float clump = 0.46 * drift_noise(p * 1.35 + vec2(3.1, 8.4))
		+ 0.24 * drift_noise(turn2 * p * 2.6 + vec2(11.7, 2.9));
	float fine = 0.12 * drift_noise(turn * p * 6.4 + vec2(5.3, 12.1));
	return broad + clump + fine * fine_gain;
}

float snow_edge(vec2 uv) {
	vec2 d = abs(uv - vec2(0.5)) * 2.0;
	return 1.0 - smoothstep(0.76, 0.99, max(d.x, d.y));
}

float snow_mask_at(vec2 wxz) {
	vec2 uv = (wxz - (center_xz - vec2(half_extent))) / (2.0 * half_extent);
	return textureLod(snow_mask, uv, 0.0).r;
}

// 几何位移与法线共用同一高度函数，避免厚雪时几何面与光照法线错位。
float snow_relief(vec2 wxz, float cov_, float catch_, vec2 wdir) {
	float drift_ = drift_at(wxz, wdir);
	float med_ = fbm(wxz * 0.31 + vec2(7.1, 3.3));
	float base_ = cov_ * catch_ * (0.36 + 1.02 * drift_) + (med_ - 0.5) * 0.24 * cov_ * catch_;
	// 米级雪包：随雪量与积雪坡度增强，构成可见的雪团、沟壑与堆雪起伏。
	float lumps_ = snow_lumps(wxz, 0.0);
	return base_ + lumps_ * 0.78 * cov_ * catch_ * (0.30 + 0.70 * clamp(drift_, 0.0, 1.0));
}

float snow_height_m(vec2 wxz, float cov_, float catch_, vec2 wdir) {
	return snow_relief(wxz, cov_, catch_, wdir) * snow_thickness_m * 1.15;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_xz = wp.xz;
	vec2 uv = (wp.xz - (center_xz - vec2(half_extent))) / (2.0 * half_extent);
	float edge = snow_edge(uv);
	float catch_m = textureLod(snow_mask, uv, 0.0).r;
	float cov = clamp(snow_cover, 0.0, 1.0);
	vec2 wdir = normalize(wind_dir + vec2(0.0001, 0.0));
	float height = snow_height_m(wp.xz, cov, catch_m, wdir);
	// 物理厚度直接决定雪面起伏；叠在真实地形高度上（地面不再按 y=0 平面处理）。
	float gh = ground_h_at(wp.xz);
	VERTEX.y = gh + height * edge;
	// 顶点位移不会由引擎自动重算法线；这里把地形坡度 + 雪层厚度斜率合并写入平滑顶点法线。
	float eps = 0.22;
	float snow_x = snow_height_m(wp.xz + vec2(eps, 0.0), cov, snow_mask_at(wp.xz + vec2(eps, 0.0)), wdir);
	float snow_z = snow_height_m(wp.xz + vec2(0.0, eps), cov, snow_mask_at(wp.xz + vec2(0.0, eps)), wdir);
	float dhx = (snow_x - height) * edge + (ground_h_at(wp.xz + vec2(eps, 0.0)) - gh);
	float dhz = (snow_z - height) * edge + (ground_h_at(wp.xz + vec2(0.0, eps)) - gh);
	vec3 nw = normalize(vec3(-dhx / eps, 1.0, -dhz / eps));
	NORMAL = normalize((inverse(mat3(MODEL_MATRIX)) * nw));
}

void fragment() {
	vec2 wxz = v_world_xz;
	vec2 uv = (wxz - (center_xz - vec2(half_extent))) / (2.0 * half_extent);
	float catch_m = texture(snow_mask, uv).r;
	float cov = clamp(snow_cover, 0.0, 1.0);
	float edge = snow_edge(uv);
	vec2 wdir = normalize(wind_dir + vec2(0.0001, 0.0));
	vec2 q = wind_space(wxz, wdir);
	float drift = fbm(q * drift_freq);
	float med = fbm(wxz * 0.31 + vec2(7.1, 3.3));
	float fine = fbm(wxz * 1.9);
	float clump = drift_noise(mat2(vec2(0.799, 0.601), vec2(-0.601, 0.799)) * mat2(vec2(0.799, 0.601), vec2(-0.601, 0.799)) * wxz * 0.9 + 3.7);
	float depth = cov * catch_m * (0.40 + 1.00 * drift) + (med - 0.5) * 0.24 * cov;
	// 薄雪只在低洼/漂移带连片；厚雪把浅沟也填满。
	float t_norm = clamp(snow_thickness_m / 0.26, 0.0, 1.25);
	float lo = mix(0.44, 0.12, t_norm);
	float hi = lo + mix(0.40, 0.48, t_norm);
	float cover = smoothstep(lo, hi, depth + (fine - 0.5) * 0.045 * cov);
	float amount_gate = smoothstep(0.055, 0.14, snow_thickness_m * cov);

	// 雪包法线：细步长有限差分，米级雪团的亮面/暗沟能在天光下读出来。
	float footprint = max(length(dFdx(wxz)), length(dFdy(wxz)));
	float fine_gain = 1.0 - smoothstep(0.015, 0.05, footprint);
	float eps = 0.16;
	float h0 = snow_relief(wxz, cov, catch_m, wdir) * snow_thickness_m * 1.15;
	float hx = snow_height_m(wxz + vec2(eps, 0.0), cov, snow_mask_at(wxz + vec2(eps, 0.0)), wdir);
	float hz = snow_height_m(wxz + vec2(0.0, eps), cov, snow_mask_at(wxz + vec2(0.0, eps)), wdir);
	float gh = ground_h_at(wxz);
	float dhx = (hx - h0) * edge + (ground_h_at(wxz + vec2(eps, 0.0)) - gh);
	float dhz = (hz - h0) * edge + (ground_h_at(wxz + vec2(0.0, eps)) - gh);
	vec3 nw = normalize(vec3(-dhx / eps, 1.0, -dhz / eps));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);

	// 雪面明暗：凸起雪包偏亮，沟槽偏冷灰；沟槽处略透底，避免整片白茫茫一块。
	float lumps = snow_lumps(wxz, fine_gain);
	float crest = smoothstep(-0.42, 0.36, lumps);
	float gap = smoothstep(-0.48, -0.20, lumps);
	float fill = mix(0.60, 1.0, gap);
	ALBEDO = snow_tint * (0.88 + 0.17 * crest + 0.08 * (fine - 0.5) + 0.05 * (med - 0.5));
	ROUGHNESS = mix(0.92, 0.68, clamp(crest * 0.85 + fine * 0.15, 0.0, 1.0));
	SPECULAR = 0.32;
	float alpha = cover * edge * amount_gate * fill;
	// Forward+ reversed Z: measure vertical separation from the opaque slope.
	float z = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec4 under = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	vec3 gap_v = VERTEX - under.xyz / max(under.w, 0.000001);
	float clearance = abs((mat3(INV_VIEW_MATRIX) * gap_v).y);
	float width = min(0.22, snow_thickness_m * cov * 0.85) * (0.8 + 0.4 * fine);
	float contact = smoothstep(0.0, max(width, 0.01), clearance);
	ALPHA = clamp(alpha * contact, 0.0, 1.0);
}
