shader_type canvas_item;
render_mode unshaded;

float glow(vec2 p, vec2 center, float spread) {
	vec2 d = p - center;
	return exp(-dot(d,d) * spread);
}

void fragment() {
	vec3 base = vec3(0.043, 0.104, 0.165);
	base += vec3(0.035,0.30,0.32) * glow(UV,vec2(0.19,0.28),6.5);
	base += vec3(0.22,0.16,0.36) * glow(UV,vec2(0.93,0.19),8.0);
	base += vec3(0.05,0.22,0.22) * glow(UV,vec2(0.74,0.94),11.0);
	float grain = fract(52.982 * fract(dot(FRAGCOORD.xy,vec2(0.06711,0.00584))));
	COLOR = vec4(base + (grain - 0.5) * 0.018, 1.0);
}
