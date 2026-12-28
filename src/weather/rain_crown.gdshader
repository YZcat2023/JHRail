shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
// 共用局部切平面：X/Z 径向，Y 向上。CUSTOM = 年龄比例、种子、寿命秒数、近景权重。
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float daylight = 1.;
varying float coverage;
varying float rim;
varying float bead;
varying vec2 radial;

void vertex() {
	float t = INSTANCE_CUSTOM.x;
	float seed = INSTANCE_CUSTOM.y*49.4;
	float life = INSTANCE_CUSTOM.z;
	float size = max(.001,length(MODEL_MATRIX[0].xyz));
	bead = UV.y;
	coverage = INSTANCE_CUSTOM.w;
	if (bead < .5) {
		float a = UV.x;
		float h = VERTEX.y;
		float lobes = sin(4.*a+seed)+.43*sin(7.*a-2.*seed)+.58*sin(2.*a+seed);
		float tooth = smoothstep(-.85,1.65,lobes);
		float lift = smoothstep(0.,.24,t)*(1.-smoothstep(.24,.73,t));
		float spread = .075+.38*smoothstep(.0,.63,t);
		float radius = spread*(1.+.065*lobes)+h*h*lift*(.088+.087*tooth);
		radial = VERTEX.xz;
		VERTEX.xz = radial*radius;
		VERTEX.y = h*lift*(.112+.208*tooth*tooth+.049*sin(seed+2.*a+4.*t));
		NORMAL = normalize(vec3(radial.x,-.23-h*.7,radial.y));
		coverage *= lift*(1.-smoothstep(.28,.69,t)*(1.-tooth));
		rim = h;
	} else {
		// 每粒小滴独立出射角、半径和飞行时间；按米制重力回落到同一面。
		vec3 h = fract(sin(seed+vec3(7.1,1.93,5.32)*(UV.x+1.))*421.73);
		float a = seed+UV.x*2.39996+1.6*h.y;
		radial = vec2(cos(a),sin(a));
		float flight = (.52+.32*h.z)*life;
		float age = clamp((t-.046-.091*h.x)*life/flight,0.,1.);
		float r = .15+age*(.32+.41*h.x);
		float y = 4.905*flight*flight*age*(1.-age)/size;
		NORMAL = VERTEX;
		coverage *= smoothstep(0.,.09,age)*(1.-smoothstep(.85,1.,age));
		VERTEX *= (.016+.026*h.y)*vec3(1.,1.+.44*abs(2.*age-1.),1.);
		VERTEX += vec3(radial.x*r,y,radial.y*r);
		rim = 1.;
	}
}

void fragment() {
	if (coverage < .006) discard;
	vec3 n = normalize(NORMAL);
	float lace = sin(29.*radial.x+rim*5.)*sin(21.*radial.y-rim*9.);
	float edge = smoothstep(.47,.96,rim);
	float fres = pow(1.-clamp(abs(dot(n,VIEW)),0.,1.),3.);
	float light = smoothstep(.0,.66,daylight);
	vec3 env = vec3(.46,.48,.49)*mix(.036,1.,light);
	vec3 bg = textureLod(screen_tex,SCREEN_UV+n.xy*.004,0.).rgb;
	float sparkle = .14+.28*edge+.19*fres+.13*bead;
	EMISSION = mix(bg*.89,env,sparkle);
	ALBEDO = vec3(.017);
	ROUGHNESS = .16;
	SPECULAR = .34;
	// 薄壳前后两面都要合成，单面只留一层弱反光；飞滴边缘软化，避免白色菱形。
	float film = (.145+.166*edge+.072*fres)*(.81+.19*lace);
	float drop = .36*smoothstep(.0,.48,abs(dot(n,VIEW)));
	ALPHA = coverage*mix(film,drop,bead);
}
