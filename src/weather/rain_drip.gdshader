shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
varying float fade;
void vertex() {
	fade = INSTANCE_CUSTOM.x;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.x *= 1.10 - 0.18 * p.y;
	float r = dot(p,p);
	float glint = 1.0 - smoothstep(0.012, 0.095, dot(p - vec2(-0.25, -0.28), p - vec2(-0.25, -0.28)));
	float body = 1.0 - smoothstep(0.48, 1.0, r);
	float shade = smoothstep(0.18, 0.92, r);
	ALBEDO = mix(vec3(0.018,0.028,0.038), vec3(0.20,0.27,0.34), 0.30 + 0.30*shade);
	ALBEDO = mix(ALBEDO, vec3(0.55,0.65,0.74), glint * 0.24);
	ALPHA = body * (0.34 + 0.18*shade + 0.12*glint) * fade;
}
