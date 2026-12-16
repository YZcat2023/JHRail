shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
varying float fade;
void vertex() {
	fade = INSTANCE_CUSTOM.x;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.x *= 1.14 - 0.32 * p.y;
	float r = dot(p,p);
	float glint = 1.0 - smoothstep(0.01, 0.22, dot(p - vec2(-0.26, -0.3), p - vec2(-0.26, -0.3)));
	float rim = smoothstep(0.32, 0.86, r);
	ALBEDO = mix(vec3(0.035,0.055,0.075), vec3(0.55,0.66,0.76), 0.32 + 0.26*p.x + 0.34*rim + glint);
	ALPHA = (1.0 - smoothstep(0.52, 1.0, r)) * (0.26 + 0.18*glint) * fade;
}
