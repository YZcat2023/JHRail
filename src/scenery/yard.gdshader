shader_type spatial;
global uniform float building_wet;
uniform bool whitewash;
varying vec3 p;
varying vec3 n;
void vertex(){ p = VERTEX; n = NORMAL; }
float hash2(vec2 v){
	vec3 q=fract(v.xyx*vec3(.1031,.1030,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise2(vec2 v){
	vec2 i=floor(v), f=fract(v);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash2(i),hash2(i+vec2(1,0)),f.x),mix(hash2(i+vec2(0,1)),hash2(i+1.0),f.x),f.y);
}
void fragment(){
	bool flat_face=abs(n.y)>.5;
	vec2 uv=flat_face?p.xz:vec2(abs(n.x)>.5?p.z:p.x,p.y);
	float grain=.12*(noise2(uv*84.)-.5)+.09*(noise2(uv*7.)-.5)+.13*(noise2(uv*1.5)-.5);
	bool slab=flat_face && p.y<.01;
	vec2 cell=uv/(slab?vec2(3.25):vec2(.44,.21));
	if(!slab){ cell.x+=.5*mod(floor(cell.y),2.); }
	vec2 edge=(.5-abs(fract(cell)-.5))*(slab?vec2(3.25):vec2(.44,.21));
	float aa=max(.002,length(fwidth(uv))*.5);
	float joint=1.-smoothstep(.004-aa,.008+aa,min(edge.x,edge.y));
	float c=.35+.085*(hash2(floor(cell))-.5)-joint*.16;
	if(flat_face && !slab){ c=.23; }
	if(whitewash && !flat_face){ c=.78-.025*joint-.15*noise2(uv*2.); }
	if(!flat_face){ c*=.62+.38*smoothstep(.0,.42,p.y+.14*noise2(uv*4.)); }
	ALBEDO=vec3(1.,.98,.93)*(c+grain);
	ROUGHNESS=.89-.22*building_wet;
	SPECULAR=.5+.055*building_wet;
}
