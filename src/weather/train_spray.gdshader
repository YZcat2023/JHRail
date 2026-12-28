shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;
// 同批次的低位雾片。随车速和降雨生成，沿局部后向散开，不调整全局雾。
varying vec3 spray;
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
void vertex() { spray=INSTANCE_CUSTOM.xyz; }
void fragment() {
	vec2 q=UV*2.-1.;
	vec2 p=q*vec2(3.8,1.9)+vec2(spray.z,spray.y*1.6);
	float curl=.7*mist_noise(p)+.3*mist_noise(p*2.9);
	float cloud=(1.-smoothstep(.03,1.,dot(q,q)))*smoothstep(.14,.78,curl);
	ALBEDO=vec3(.61,.68,.72);
	ROUGHNESS=1.;
	ALPHA=cloud*spray.x*.24;
}
