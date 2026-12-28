float garage_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float garage_noise(vec2 p) {
	vec2 u = fract(p);
	u = u * u * (3.0 - 2.0 * u);
	vec2 i = floor(p);
	return mix(mix(garage_hash(i), garage_hash(i + vec2(1, 0)), u.x),
			   mix(garage_hash(i + vec2(0, 1)), garage_hash(i + vec2(1, 1)), u.x), u.y);
}
