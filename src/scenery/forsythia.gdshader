shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform float season_month = 4.0;
uniform float season_autumn = 0.0;
uniform float season_winter = 0.0;
uniform float wetness = 0.0;
uniform vec2 breeze = vec2(0.0);
void vertex() {
	float h=max(VERTEX.y,0.0);
	vec2 root=MODEL_MATRIX[3].xz;
	VERTEX += transpose(mat3(MODEL_MATRIX))*vec3(breeze.x,0.0,breeze.y)*
		sin(TIME*1.8+root.x*0.9+root.y*1.1+h*1.4)*h*h*0.016;
}
void fragment() {
	float kind=UV.x;
	float u=fract(UV.x);
	float m=season_month;
	if(kind>5.5 && kind<7.5 && (m<2.65 || m>4.45)) discard;
	if(kind<1.5 && (m<3.40 || m>10.2)) discard;
	if(kind>7.5 && (m<6.4 || m>10.6)) discard;
	vec3 base=COLOR.rgb;
	if(kind<1.5) {
		float vein=1.0-smoothstep(0.012,0.060,abs(u-0.5));
		float serration=cos(UV.y*44.0);
		base*=1.0+0.11*serration;
		base+=vein*vec3(0.065,0.12,0.035);
		base=mix(base,vec3(0.83,0.61,0.24),season_autumn*0.72);
		base=mix(base,vec3(0.43,0.38,0.29),season_winter*0.8);
	} else if(kind<5.5) {
		base*=0.83+0.14*cos(TAU*u*7.0);
	} else if(kind<7.5) {
		base*=0.94+0.08*cos(TAU*u*4.0);
	} else {
		base*=0.87+0.15*sin(TAU*u);
	}
	ALBEDO=base*(1.0-wetness*0.18);
	ROUGHNESS=0.83-wetness*0.18;
	SPECULAR=0.18;
}
