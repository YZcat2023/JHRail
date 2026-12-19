uniform vec3 wind_direction = vec3(1.0, 0.0, 0.3);
uniform float wind_strength = 0.06;
uniform float wind_speed = 1.0;

vec3 tree_bend(vec3 p, mat4 model, float t) {
	// Undo the leaf flutter baseline. Keep both LODs in the same rest space.
	float s = clamp((wind_strength - 0.06) / 0.36, 0.0, 1.0);
	float h = max(p.y, 0.0);
	float phase = dot(model[3].xz, vec2(0.31, 0.17));
	float gust = 0.075 + 0.043*sin(t*1.85 + phase) + 0.019*sin(t*3.1 + phase*1.7);
	float trunk = h*h / (h + 3.0) * gust;
	float r = length(p.xz);
	float twig = smoothstep(0.0, 1.0, h) * r*r / (r + 0.7)
		* (0.065 + 0.055*sin(t*4.8 + phase + dot(p, vec3(0.8, 0.6, 1.1))));
	return normalize(wind_direction * mat3(model)) * (trunk + twig) * s*s;
}
