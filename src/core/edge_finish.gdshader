shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_back;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform float edge_meters = 0.05;
varying vec3 adjacent;
void vertex(){
	adjacent = normalize(MODELVIEW_NORMAL_MATRIX * (COLOR.rgb*2.0-1.0));
}
void fragment(){
	float u = UV.x;
	float notch = smoothstep(0.35,0.92,sin(u*147.0+sin(u*51.0))*0.69+sin(u*317.0)*0.31);
	float wear = smoothstep(0.08,0.85,COLOR.a);
	float width = mix(0.04,1.0,wear)*(1.0-0.46*notch)*min(edge_meters/0.05,1.0);
	if (UV.y >= width) {discard;}
	float arc = smoothstep(0.0,width,width-UV.y);
	vec3 bevel = normalize(mix(NORMAL,adjacent,mix(0.035,0.5,wear)*arc));
	vec3 sun = mat3(VIEW_MATRIX)*normalize(vec3(0.45,0.84,0.29));
	float shade = dot(bevel-NORMAL,sun)*0.84-0.18*notch*arc*wear;
	ALBEDO = textureLod(scene_color,SCREEN_UV,0.0).rgb*clamp(1.0+shade,0.54,1.46);
	ALPHA = 1.0;
}
