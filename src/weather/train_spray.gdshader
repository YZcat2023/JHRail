shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, ambient_light_disabled, specular_disabled;
// 中性散射基色，环境明暗由昼光控制；真实局部灯光仍可染色。
uniform float daylight = 1.;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
varying vec4 spray;
float spray_hash(vec2 p) {
	vec3 h=fract(p.xyx*vec3(.103,.117,.127));
	h+=dot(h,h.yzx+33.33);
	return fract((h.x+h.y)*h.z);
}
float mist_noise(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(spray_hash(i),spray_hash(i+vec2(1.,0.)),f.x),
		mix(spray_hash(i+vec2(0.,1.)),spray_hash(i+1.),f.x),f.y);
}
void vertex() { spray=INSTANCE_CUSTOM; }
void fragment() {
	vec2 q=UV*2.-1.;
	vec2 p=q*vec2(3.8,1.9)+vec2(spray.z,spray.y*1.6);
	float curl=.7*mist_noise(p)+.3*mist_noise(p*2.9);
	float cloud=(1.-smoothstep(.0,1.,dot(q,q)))*(.36+.64*smoothstep(.10,.84,curl));
	ALBEDO=vec3(.12);
	EMISSION=vec3(.46,.455,.44)*mix(.011,1.,smoothstep(.0,.84,daylight));
	// 车体、路基穿过雾片时按视空间间隙淡出，不让深度测试切出直线。
	float z = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		z = z * 2.0 - 1.0;
	#endif
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float gap = VERTEX.z - scene.z / max(scene.w, 0.000001);
	ALPHA=cloud*spray.x*mix(.225,.139,spray.w)*smoothstep(0.0, 0.65, gap);
}
void light() {
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*.13;
	}
}
