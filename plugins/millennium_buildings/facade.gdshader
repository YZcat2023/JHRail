shader_type spatial;
render_mode cull_disabled;
// 千禧年老建筑共用立面着色器：0 抹灰 1 白色条面砖 2 小方瓷砖 3 红砖 4 预制混凝土 5 水刷石 6 金属 7 亮漆
uniform int finish = 0;
uniform float age = 0.8;
uniform float tile_sx = 0.24;
uniform float tile_sy = 0.06;
uniform sampler2D plaster_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D plaster_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D brick_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D brick_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D concrete_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D concrete_nor : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D dirt_tex : repeat_enable, filter_linear_mipmap;

varying vec3 lp;
varying float seed_v;

void vertex() {
	lp = VERTEX;
	seed_v = fract(dot(MODEL_MATRIX[3].xz, vec2(0.0137, 0.0791)));
}

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	vec2 uv = UV;
	float dirt = texture(dirt_tex, uv * 0.11 + seed_v * 3.7).r;
	float streak = texture(dirt_tex, vec2(uv.x * 0.85, uv.y * 0.055) + seed_v).r;
	float damp = 1.0 - smoothstep(0.2, 2.8, lp.y + dirt * 0.6);
	float grime = clamp(dirt * 0.45 + streak * (0.22 + 0.78 * damp) + damp * 0.48, 0.0, 1.0);
	ROUGHNESS = 0.86;
	METALLIC = 0.0;
	SPECULAR = 0.35;
	if (finish == 0) {
		vec3 g = texture(plaster_tex, uv * 0.27).rgb;
		base *= mix(vec3(0.86), vec3(1.10), g.r);
		NORMAL_MAP = texture(plaster_nor, uv * 0.27).rgb;
		NORMAL_MAP_DEPTH = 0.55;
		ROUGHNESS = 0.86;
	} else if (finish == 1 || finish == 2) {
		vec2 tsz = finish == 1 ? vec2(tile_sx, tile_sy) : vec2(0.11, 0.11);
		vec2 tu = uv / tsz;
		vec2 f = fract(tu);
		vec2 e = min(f, 1.0 - f);
		vec2 cell = floor(tu);
		vec2 fw = fwidth(tu);
		float aa = clamp(max(fw.x, fw.y) * 1.8, 0.0, 1.0);
		float grout = (1.0 - smoothstep(0.025, 0.075, min(e.x, e.y))) * (1.0 - aa);
		float var = mix(1.0, 0.93 + 0.14 * h21(cell + floor(seed_v * 93.0)), 1.0 - aa);
		vec3 grout_col = mix(vec3(0.52), base, 0.30) * 0.70;
		base = mix(base * var, grout_col, grout * 0.80);
		vec2 tilt = (step(vec2(0.5), f) * 2.0 - 1.0) * (1.0 - smoothstep(0.05, 0.22, e)) * (1.0 - aa);
		NORMAL_MAP = normalize(vec3(tilt * 0.20, 1.0)) * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 1.2;
		ROUGHNESS = mix(0.40, 0.88, grout);
		SPECULAR = 0.55;
	} else if (finish == 3) {
		vec3 b = texture(brick_tex, uv * 0.45).rgb;
		base *= mix(vec3(0.72), vec3(1.20), b.r);
		NORMAL_MAP = texture(brick_nor, uv * 0.45).rgb;
		NORMAL_MAP_DEPTH = 1.1;
		ROUGHNESS = 0.90;
	} else if (finish == 4) {
		vec3 c = texture(concrete_tex, uv * 0.22).rgb;
		base *= mix(vec3(0.84), vec3(1.12), c.r);
		NORMAL_MAP = texture(concrete_nor, uv * 0.22).rgb;
		NORMAL_MAP_DEPTH = 0.6;
		vec2 seam = abs(fract(uv / vec2(2.4, 1.2)) - 0.5);
		float line = smoothstep(0.488, 0.5, max(seam.x, seam.y));
		base *= 1.0 - line * 0.28;
		ROUGHNESS = 0.84;
	} else if (finish == 5) {
		vec3 c = texture(concrete_tex, uv * 0.75).rgb;
		float sp = mix(0.5, c.r, 0.75) + 0.08 * h21(floor(uv * 7.0));
		base *= mix(vec3(0.84), vec3(1.12), sp);
		NORMAL_MAP = texture(concrete_nor, uv * 0.65).rgb;
		NORMAL_MAP_DEPTH = 0.75;
		ROUGHNESS = 0.93;
	} else if (finish == 6) {
		base *= 0.86 + 0.28 * dirt;
		ROUGHNESS = 0.34;
		METALLIC = 0.72;
		SPECULAR = 0.6;
	} else {
		vec3 g = texture(plaster_tex, uv * 0.3).rgb;
		base *= mix(vec3(0.90), vec3(1.06), g.r);
		ROUGHNESS = 0.42;
		SPECULAR = 0.5;
		NORMAL_MAP = texture(plaster_nor, uv * 0.3).rgb;
		NORMAL_MAP_DEPTH = 0.30;
	}
	float stre = clamp(grime * age, 0.0, 0.95);
	base *= mix(vec3(1.0), vec3(0.46, 0.40, 0.34), stre * (finish == 6 ? 0.45 : 0.82));
	ALBEDO = base;
}
