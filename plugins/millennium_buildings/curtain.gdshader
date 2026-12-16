shader_type spatial;
render_mode cull_disabled;
// 蓝色玻璃幕墙：分格竖梃 + 玻璃反射 + 轻微亮灯。
uniform sampler2D dirt_tex : repeat_enable, filter_linear_mipmap;
uniform vec2 panel = vec2(1.10, 1.55);
uniform float lit = 0.35;
uniform float night = 0.0;
uniform float awake = 1.0;
uniform float age = 0.4;
varying float seed_v;

void vertex() {
	seed_v = fract(dot(MODEL_MATRIX[3].xz, vec2(0.0137, 0.0791)));
}

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	vec2 uv = UV;
	vec2 g = uv / panel;
	vec2 cell = floor(g);
	vec2 f = fract(g);
	vec2 e = min(f, 1.0 - f) * panel;
	float frame = 1.0 - smoothstep(0.02, 0.05, min(e.x, e.y));
	float rv = h21(cell + floor(seed_v * 71.0));
	vec3 glass = base * (0.72 + 0.56 * rv);
	float fres = pow(1.0 - clamp(dot(normalize(VIEW), NORMAL), 0.0, 1.0), 2.6);
	glass += vec3(0.12, 0.24, 0.36) * fres;
	vec3 mullion = vec3(0.045, 0.06, 0.08);
	vec3 c = mix(glass, mullion, frame);
	float dirt = texture(dirt_tex, vec2(uv.x * 0.12 + seed_v, uv.y * 0.02)).r;
	c *= mix(1.0, 0.62, clamp(dirt * age, 0.0, 0.8));
	ALBEDO = c;
	ROUGHNESS = mix(0.06, 0.45, frame);
	METALLIC = mix(0.55, 0.70, frame);
	SPECULAR = 0.85;
	float on = step(h21(cell + 9.0), lit) * night * awake * (1.0 - frame);
	EMISSION = vec3(0.95, 0.72, 0.42) * on * 0.55;
}
