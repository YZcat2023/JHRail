shader_type spatial;
uniform float wear;
uniform float axle;
uniform float radius;
varying vec3 local;

void vertex(){
	local=VERTEX;
}

float hash(vec2 p){
	vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float grain(vec2 p){
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
		mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

void fragment(){
	vec2 p=vec2(local.z+local.x*.47+wear*17.,local.y);
	float d=length(vec2(abs(local.z)-axle,local.y-radius))-radius;
	float arch=1.0-smoothstep(.025,.21,d);
	float fine=grain(p*92.);
	float patch=grain(p*vec2(9.,17.));
	float drip=smoothstep(.51,.89,grain(p*vec2(64.,3.)));
	float skirt=1.-smoothstep(.21,.54,p.y+.115*(patch-.5));
	float spray=smoothstep(.64,.86,fine)*max(arch,1.-smoothstep(.4,.68,p.y));
	float grime=(.55+wear*.65)*clamp((skirt*.83+arch*.75)*(.18+patch*.67+fine*.33)
		+spray*.87+drip*.26*(1.-smoothstep(.36,.79,p.y)),0.,.94);
	vec3 enamel=pow(COLOR.rgb,vec3(2.2));
	ALBEDO=mix(enamel,vec3(.095,.061,.034)*(.62+patch),grime);
	ROUGHNESS=mix(.245+.17*wear,.94,grime);
	METALLIC=.22*(1.-grime);
	CLEARCOAT=.45*(1.-grime);
	CLEARCOAT_ROUGHNESS=.22;
}
