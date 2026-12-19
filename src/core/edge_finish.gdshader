shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_back;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform float edge_meters = 0.035;
varying vec3 adjacent;
void vertex(){
	adjacent = normalize(MODELVIEW_NORMAL_MATRIX * (COLOR.rgb*2.0-1.0));
}
void fragment(){
	float u = UV.x;
	float notch = smoothstep(0.35,0.92,sin(u*147.0+sin(u*51.0))*0.69+sin(u*317.0)*0.31);
	float width = COLOR.a*(1.0-0.64*notch)*min(edge_meters/0.035,1.0);
	if (UV.y >= width) {discard;}
	float arc = smoothstep(0.0,width,width-UV.y);
	vec3 bevel = normalize(mix(NORMAL,adjacent,0.5*arc));
	vec3 sun = mat3(VIEW_MATRIX)*normalize(vec3(0.45,0.84,0.29));
	float shade = dot(bevel-NORMAL,sun)*0.62-0.13*notch*arc;
	ALBEDO = textureLod(scene_color,SCREEN_UV,0.0).rgb*clamp(1.0+shade,0.65,1.32);
	ALPHA = 1.0;
}
