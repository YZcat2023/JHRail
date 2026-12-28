shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec2 breeze = vec2(0.0);
uniform float wetness = 0.0;
uniform float frost = 0.0;

void vertex() {
	vec2 root = MODEL_MATRIX[3].xz;
	float h = max(0.0, VERTEX.y);
	float gust = 0.55 + 0.3 * sin(3.2*TIME + dot(root, vec2(0.8, 1.45))) + 0.15 * sin(6.1*TIME + root.x*3.0 + h);
	vec3 sway = transpose(mat3(MODEL_MATRIX)) * vec3(breeze.x, 0.0, breeze.y);
	VERTEX += sway * (0.14 * h * h * gust);
}

void fragment() {
	vec3 base = COLOR.rgb;
	float u = fract(UV.x);
	float v = UV.y;
	if (UV.x < 1.5) {
		float across = abs(UV.x - 0.5);
		float rib = 1.0 - smoothstep(0.008, 0.037 + fwidth(UV.x)*0.2, across);
		float margin = smoothstep(0.43, 0.50, across);
		float veins = pow(max(cos((v - across * 0.21) * 90.0), 0.0), 10.0);
		float detail = 1.0 - smoothstep(0.01, 0.09, fwidth(v));
		base *= 0.94 + 0.095*detail*veins + 0.16*margin;
		base += (rib*(1.0 - v*0.72) + 0.42*margin) * vec3(0.115, 0.145, 0.039);
	} else if (UV.x < 5.5) {
		// Total longitudinal ribs per internode / involucre.
		float flute = cos(TAU * u * (UV.x < 3.5 ? 9.0 : 13.0));
		base *= 1.0 + 0.20*flute*(1.0 - smoothstep(0.01,0.08,fwidth(UV.x)));
	} else if (UV.x < 7.5) {
		float ray = cos(138.23*u);
		if (abs(v - 0.56) < 0.052 && ray < -0.45) discard;
		base = mix(vec3(0.87,0.83,0.71),vec3(0.81,0.53,0.095),smoothstep(0.65,0.75,v));
		base *= 0.92 + 0.10*ray;
	} else if (UV.x < 9.5) {
		float bristle = sin(194.78*u + v*2.0) * cos(87.96*u);
		if (abs(v - 0.56) < 0.17 && bristle < -0.22) discard;
		base *= 0.74 + 0.24*bristle;
	} else {
		// 黄色舌状花：五齿裂尖和纵向细脉。
		float groove = cos(31.41593*u);
		if (v > 0.965 - groove*0.032) discard;
		base *= 0.94 + 0.055 * groove;
	}
	if (!FRONT_FACING) NORMAL = -NORMAL;
	ALBEDO = mix(base * (1.0 - wetness*0.24), vec3(0.78,0.84,0.87), frost * 0.56);
	BACKLIGHT = base * (UV.x < 1.5 ? 0.46 : 0.16);
	ROUGHNESS = 0.81 - 0.32*wetness;
	SPECULAR = 0.19;
}
