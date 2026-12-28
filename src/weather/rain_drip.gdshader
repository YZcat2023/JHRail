shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
varying vec4 drip;
void vertex() { drip = INSTANCE_CUSTOM; }
void fragment() {
	vec2 q=UV*2.-1.;
	// 还是一张共享面片，挂住时上方颈部收窄，脱离后变成有头尾的短水丝。
	float neck=drip.z*drip.w;
	q.x += (drip.y-.5)*.22*q.y;
	q.x *= 1.07-q.y*(.14+.39*neck);
	float r=dot(q,q);
	float body=1.-smoothstep(.56,1.,r);
	if (body<.005) discard;
	vec2 slope=vec2(q.x,-q.y);
	NORMAL=normalize(vec3(slope*1.3,.83));
	vec3 bg=textureLod(screen_tex,SCREEN_UV-q*vec2(.009,.017),0.).rgb;
	ALBEDO=vec3(.031,.042,.050);
	EMISSION=bg*(1.-.72*smoothstep(.15,.91,r));
	SPECULAR=.69;
	ROUGHNESS=.085;
	ALPHA=body*drip.x*mix(.69,.96,neck);
}
