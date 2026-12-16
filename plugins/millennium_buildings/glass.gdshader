shader_type spatial;
render_mode cull_back;
// 普通玻璃窗：反射高光、窗帘、夜间随机亮灯。UV2.x 是房间号。
uniform float lit = 0.55;
uniform float night = 0.0;
uniform float awake = 1.0;
uniform float curtain_amt = 0.42;
uniform float reflect = 0.12;
uniform float glass_rough = 0.10;
varying vec3 lp;
varying float seed_v;

void vertex() {
	lp = VERTEX;
	seed_v = fract(dot(MODEL_MATRIX[3].xz, vec2(0.0137, 0.0791)));
}

float h11(float n) {
	return fract(sin(n * 127.1 + 311.7) * 43758.5453);
}

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	// 量化：避免 UV2 插值抖动被哈希放大成每像素噪点
	float id = floor(UV2.x * 4064.0 + 0.5) + floor(seed_v * 1021.0 + 0.5) * 131.0;
	float r = h11(id + 17.0);
	float has_curtain = step(1.0 - curtain_amt, r);
	float fold = 0.82 + 0.18 * sin(UV.x * 7.0 + r * 30.0) * sin(UV.y * 4.0 + r * 12.0);
	vec3 cur_col = mix(vec3(0.48, 0.50, 0.45), vec3(0.20, 0.32, 0.40), step(0.62, h11(id + 31.0))) * fold;
	vec3 c = mix(base, cur_col, has_curtain * 0.55);
	float fres = pow(1.0 - clamp(dot(normalize(VIEW), NORMAL), 0.0, 1.0), 2.5);
	c += vec3(0.10, 0.16, 0.22) * fres * reflect * 4.0;
	ALBEDO = c;
	ROUGHNESS = glass_rough;
	METALLIC = 0.50;
	SPECULAR = 0.85;
	float on = step(h11(id + 2.0), lit) * night * awake;
	vec3 lc = mix(vec3(1.0, 0.58, 0.26), vec3(0.62, 0.86, 0.95), step(0.74, h11(id + 5.0)));
	float grad = 0.62 + 0.38 * sin(UV.y * 2.3 + r * 9.0);
	EMISSION = lc * on * (0.50 + 0.70 * has_curtain + 0.45 * grad) * 0.9;
}
