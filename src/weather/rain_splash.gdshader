shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
// 雨滴水花：移植 Faraz-Portfolio/demo-2023-rain-puddle 的 Splashes（4×5 翻页图集 Splash.png）。
// 图集本身只有白色 + alpha，这里用普通透明混合和低饱和水色，避免加法混合把水花打成一片白。
uniform sampler2D splash_atlas : source_color, filter_linear_mipmap;
uniform float frame_cols = 4.0;
uniform float frame_rows = 5.0;
uniform float daylight = 1.0;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
varying vec3 impact;
void vertex() {
	impact = INSTANCE_CUSTOM.xyz;
}
float frame_alpha(vec2 uv, float frame) {
	vec2 cell = vec2(mod(frame, frame_cols), floor(frame / frame_cols));
	return texture(splash_atlas, (uv + cell) / vec2(frame_cols, frame_rows)).a;
}
// 飞溅范围限在原支撑面内。非对称冠沿先升后塌，独立小滴沿抛物线回落。
vec3 crown(vec2 p, float t, float seed, float px) {
	float phase=seed*37.;
	float radius=.15+.61*smoothstep(0.,.54,t);
	float lift=smoothstep(.0,.27,t)*(1.-smoothstep(.27,.77,t));
	float x=p.x/max(radius+.48*p.y,.01);
	float peaks=pow(.5+.5*sin(16.*x+phase+sin(5.*x)),3.);
	float lip=lift*(.093+.21*x*x+.135*peaks+.033*sin(8.*x+phase));
	float dx=abs(p.x)-radius-.48*p.y+.021*sin(41.*p.y+phase+4.*x);
	float dy=p.y-lip;
	float edge=1.-smoothstep(.004,.018+px,abs(dy));
	float sheet=(1.-smoothstep(-px,px,dy))*(1.-smoothstep(-px,px,dx))*lift;
	float lace=sin(31.*x+phase+7.*p.y)*sin(63.*p.y-3.*x);
	float water=sheet*(.48+.52*edge)*(.86+.14*lace)*(1.-smoothstep(.69,.98,lace)*smoothstep(.09,.24,p.y));
	vec2 slope=vec2(.52*sin(13.*x+phase+19.*p.y)+.23*sin(47.*p.y+19.*x),clamp(-dy*13.,-1.,1.));
	for(int i=0;i<10;i++) {
		float id=float(i);
		vec2 h=fract(sin(vec2(4.82,8.117)*id+seed*71.)*421.63);
		float age=clamp((t-.045-.075*h.x)/(.66+.22*h.x),0.,1.);
		float dir=mod(id,2.)*2.-1.;
		vec2 at=vec2(dir*(.055+.32*h.x+age*(.18+.39*h.y)),
			age*(1.-age)*(1.24+2.44*h.y));
		vec2 q=(p-at)*vec2(.75,1.);
		float r=.009+.022*h.x;
		float m=(1.-smoothstep(r-px,r+px,length(q)))*smoothstep(.0,.16,age)*(1.-smoothstep(.8,1.,age));
		if (m>water) {
			water=m;
			slope=q/r;
		}
	}
	return vec3(water,slope);
}

void fragment() {
	float age = clamp(impact.x, 0.0, 1.0);
	float seed = impact.y;
	float frames = frame_cols * frame_rows;
	float frame = age * (frames - 1.0);
	float a = mix(frame_alpha(UV, floor(frame)), frame_alpha(UV, ceil(frame)), fract(frame));
	float light = smoothstep(0.0, 0.60, daylight);
	EMISSION = vec3(0.34, 0.42, 0.50) * mix(0.42, 1.0, light);
	ALBEDO = vec3(0.);
	SPECULAR = 0.;
	float fade = 1.0 - smoothstep(0.84, 1.0, age);
	ALPHA = a * fade * mix(0.18, 0.30, seed) * mix(0.72, 1.0, light);
	if (impact.z>.001) {
		vec2 p=vec2(2.*UV.x-1.,1.-UV.y);
		vec3 c=crown(p,age,seed,max(.002,fwidth(p.y)*.48));
		vec2 bend=vec2(c.y,-c.z);
		vec3 bg=textureLod(screen_tex,SCREEN_UV-bend*.017,0.).rgb;
		NORMAL=normalize(vec3(c.yz,.69));
		SPECULAR=.41*impact.z;
		ROUGHNESS=.26;
		EMISSION=mix(EMISSION,bg*(.55+.37*c.z),impact.z);
		ALPHA=mix(ALPHA,c.x*fade,impact.z);
	}
}
