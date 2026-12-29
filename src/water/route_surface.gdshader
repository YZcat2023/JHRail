shader_type spatial;
render_mode cull_disabled;
uniform vec2 wind;
uniform float speed;
uniform float mud;
varying vec2 world;
void vertex(){
	world = VERTEX.xz;
	NORMAL = vec3(0.,1.,0.);
}
void fragment(){
	vec2 p = world - TIME*(wind*1.7+UV*speed);
	float a = sin(dot(p,vec2(1.3,2.1))+sin(p.y*0.6));
	float b = cos(dot(p,vec2(2.4,-1.2))+a);
	float strength = 0.025+0.085*length(wind)+0.009*speed;
	NORMAL = normalize(mat3(VIEW_MATRIX)*vec3(a*strength,1.,b*strength));
	float fresnel = pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),4.);
	ALBEDO = mix(mix(vec3(0.026,0.115,0.127),vec3(0.21,0.155,0.075),mud),vec3(0.38,0.49,0.56),fresnel);
	ROUGHNESS = 0.14+0.15*mud;
	ALPHA = 0.76+0.22*max(fresnel,mud);
}
