shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

uniform vec3 leaf_color : source_color = vec3(0.25, 0.47, 0.16);
uniform vec3 mature_color : source_color = vec3(0.68, 0.55, 0.22);
uniform vec3 fruit_color : source_color = vec3(0.84, 0.70, 0.32);
uniform vec3 flower_color : source_color = vec3(0.95, 0.78, 0.12);
uniform vec3 stem_color : source_color = vec3(0.23, 0.36, 0.13);
uniform float ripe = 0.0;
uniform float bloom = 1.0;
uniform float fruit = 1.0;
uniform float season = 1.0;
uniform float wetness = 0.0;
uniform float snow_cover = 0.0;
uniform float wind_strength = 0.2;
uniform vec2 wind_dir = vec2(1.0, 0.0);

varying float v_t;
varying float v_part;
varying vec2 v_root;

float hash21(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void vertex() {
	v_t = UV.y;
	v_part = UV2.x;
	vec3 root = MODEL_MATRIX[3].xyz;
	// 以整株根部为锚点，远景由地表冠层接替，避免稀疏的大叶片悬在田面上。
	float retreat = smoothstep(31.0, 65.0, distance(root.xz, CAMERA_POSITION_WORLD.xz));
	VERTEX = mix(VERTEX, root, retreat);
	v_root = root.xz;
	vec2 wd = normalize(wind_dir + vec2(0.0001, 0.0));
	vec2 side = vec2(-wd.y, wd.x);
	float height = max(VERTEX.y - root.y, 0.0);
	float phase = root.x * 0.073 + root.z * 0.061;
	float gust = 0.62 + 0.38 * sin(TIME * 1.45 + phase) + 0.18 * sin(TIME * 3.1 + phase * 2.3);
	float k = (0.028 + wind_strength * 0.13) * pow(v_t, 1.8) * height;
	VERTEX.xz += wd * k * gust + side * k * 0.22 * sin(TIME * 2.05 + phase * 1.7);
}

void fragment() {
	int part = int(v_part + 0.5);
	// 藕田花梗、花瓣和花心按同一株的花期一起出现。
	if (part >= 7 && hash21(floor(v_root * 3.2)) >= bloom * 0.31) { discard; }
	if (part >= 7) { part = part == 7 ? 3 : part - 7; }
	if (v_part < 7.0 && part == 1 && bloom < 0.35) { discard; }
	if (v_part < 7.0 && part == 2 && fruit < 0.25) { discard; }

	float rnd = hash21(floor(v_root * 2.7));
	float fine = hash21(floor(v_root * 17.3) + vec2(3.1, 7.7));
	vec3 leaf = mix(leaf_color, mature_color, clamp(ripe * 0.74, 0.0, 1.0));
	leaf *= 0.82 + 0.30 * rnd + 0.09 * (fine - 0.5);
	vec3 stem = mix(stem_color, mature_color * 0.72, ripe * 0.48);
	vec3 c = leaf;
	if (part == 6) { c *= mix(0.58, 1.24, UV.x); }
	if (part == 1) {
		c = flower_color * (0.86 + 0.28 * rnd);
		c = mix(c, c * vec3(0.75, 0.68, 0.48), clamp(ripe * 0.5, 0.0, 0.5));
	} else if (part == 2) {
		c = fruit_color * (0.82 + 0.30 * rnd + 0.08 * fine);
		c = mix(c, mature_color, clamp((ripe - 0.55) * 0.45, 0.0, 0.35));
	} else if (part == 3) {
		c = stem * (0.82 + 0.28 * rnd);
	} else if (part == 5) {
		c = mix(leaf, vec3(0.38, 0.51, 0.16), 0.35) * (0.88 + 0.16 * rnd);
	}
	// 行内色差：同块田的远看色调略有起伏，避免像塑料模型。
	float macro = 0.94 + 0.10 * sin(v_root.x * 0.11 + v_root.y * 0.07);
	c *= macro;
	float wet_k = clamp(wetness, 0.0, 1.0);
	c *= mix(1.0, 0.74, wet_k * 0.62);
	float snow = clamp(snow_cover, 0.0, 1.0) * smoothstep(0.42, 0.94, v_t * 0.86 + fine * 0.22 + 0.08);
	c = mix(c, vec3(0.80, 0.85, 0.92), snow * 0.84);
	ALBEDO = c;
	ROUGHNESS = mix(mix(0.82, 0.64, wet_k), 0.92, snow);
	SPECULAR = mix(0.24, 0.36, wet_k);
}
