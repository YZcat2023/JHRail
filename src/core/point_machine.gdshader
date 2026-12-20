shader_type spatial;
uniform vec4 paint : source_color;
varying vec3 p;

void vertex() {
	p = VERTEX - vec3(1.9,0.,0.);
}

float hash(vec2 a) {
	vec3 q = fract(a.xyx * vec3(.1031,.1030,.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x+q.y)*q.z);
}

float noise2(vec2 a) {
	vec2 k = floor(a);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(a));
	return mix(mix(hash(k),hash(k+vec2(1,0)),t.x),
		mix(hash(k+vec2(0,1)),hash(k+vec2(1)),t.x),t.y);
}

void fragment() {
	vec2 uv = p.xz + p.y * vec2(.71,1.13);
	float coarse = noise2(uv*6.);
	float fleck = noise2(uv*68.)*.6 + noise2(uv*225.)*.4;
	float edge = min(.365-abs(p.x),.44-abs(p.z));
	float rim = (1.-smoothstep(.003,.034,abs(edge))) * smoothstep(.10,.18,p.y);
	float bolt = (1.-smoothstep(.015,.063,length(abs(p.xz)-vec2(.29,.34)))) * smoothstep(.13,.19,p.y);
	float seam = 1.-smoothstep(.012,.055,abs(p.y-.145));
	float foot = 1.-smoothstep(-.16,.005,p.y);
	float drip = noise2(vec2((p.x+p.z)*89.,p.y*4.));
	float corrosion = max(max(rim,bolt),max(seam*.7,foot*.8));
	float rust = smoothstep(.78,1.13,fleck+corrosion*.52+coarse*.16);
	vec3 faded = paint.rgb * (.56+coarse*.86+fleck*.46);
	faded += vec3(.053,.045,.032)*smoothstep(.14,.21,p.y)*coarse;
	vec3 oxide = mix(vec3(.039,.017,.009),vec3(.265,.081,.023),fleck*coarse);
	vec3 finish = mix(faded,oxide,rust);
	finish *= 1.-.38*seam-.22*foot-.21*drip;
	float oil = (1.-smoothstep(-.21,-.125,p.y))*(1.-smoothstep(.10,.19,abs(p.z+.055)));
	ALBEDO = mix(finish,vec3(.014,.011,.008),oil*.83);
	ROUGHNESS = mix(.64+.25*rust,.26,oil);
	METALLIC = .16;
}
