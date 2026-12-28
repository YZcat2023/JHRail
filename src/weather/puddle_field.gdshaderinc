// 地形、道床、硬质表面共用同一个静态汇水场。gl-noise / 哈希源自
// Faraz-Portfolio/demo-2023-rain-puddle (GPL-3.0)；水位曲线和双层法线环为本项目实现。
// ------------------------------------------------------------------ gl-noise (MIT)
// 与参考 demo 的 gln_simplex / gln_sfbm 等价（seed=1, persistance=0.5, lacunarity=2）
vec3 gln_rand3(vec3 p) {
	return mod(((p * 34.0) + 1.0) * p, 289.0);
}

float gln_simplex(vec2 v) {
	const vec4 C = vec4(0.211324865405187, 0.366025403784439, -0.577350269189626, 0.024390243902439);
	vec2 i = floor(v + dot(v, C.yy));
	vec2 x0 = v - i + dot(i, C.xx);
	vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
	vec4 x12 = x0.xyxy + C.xxzz;
	x12.xy -= i1;
	i = mod(i, 289.0);
	vec3 p = gln_rand3(gln_rand3(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));
	vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);
	m = m * m;
	m = m * m;
	vec3 x = 2.0 * fract(p * C.www) - 1.0;
	vec3 h = abs(x) - 0.5;
	vec3 ox = floor(x + 0.5);
	vec3 a0 = x - ox;
	m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
	vec3 g;
	g.x = a0.x * x0.x + h.x * x0.y;
	g.yz = a0.yz * x12.xz + h.yz * x12.yw;
	return 130.0 * dot(m, g);
}

// 4 层 fbm（freq 1/2/4/8，幅度 1/0.5/0.25/0.125），结果约在 [-1, 1]
float fbm4(vec2 q) {
	float n0 = gln_simplex(q);
	float n1 = gln_simplex(q * 2.0);
	float n2 = gln_simplex(q * 4.0);
	float n3 = gln_simplex(q * 8.0);
	return (n0 + 0.5 * n1 + 0.25 * n2 + 0.125 * n3) / 1.875;
}

// 2 层低频 fbm，结果约在 [-1, 1]
float fbm2(vec2 q) {
	return (gln_simplex(q) + 0.5 * gln_simplex(q * 2.0)) / 1.5;
}

const float HASHSCALE1 = 0.1031;
const vec3 HASHSCALE3 = vec3(0.1031, 0.1030, 0.0973);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * HASHSCALE1);
	p3 += dot(p3, p3.yzx + 19.19);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * HASHSCALE3);
	p3 += dot(p3, p3.yzx + 19.19);
	return fract((p3.xx + p3.yz) * p3.zy);
}


// 阈值只受水位影响，雨停后水面静下来，原洼地就地收缩。小尺度噪声只破碎岸线。
float basin_field(vec2 p, float seed, float scale) {
	vec2 o = vec2(mod(seed * 7.31, 211.0), mod(seed * 11.53, 197.0));
	vec2 q = (p + o) * scale;
	return 0.5 + 0.48 * fbm4(q) + 0.13 * fbm2((p + o * 0.37) * 0.049)
		+ 0.024 * gln_simplex(q * 21.0);
}

float fill_line(float level) {
	return 0.975 - 0.27 * smoothstep(0.0, 0.58, level) - 0.087 * smoothstep(0.45, 1.0, level);
}

// 单元内的多道波峰在触及格边前衰减，不需逐点差分。
vec2 wave_slope(vec2 g, float t, float rain) {
	vec2 id = floor(g);
	float phase = t + hash12(id);
	float age = fract(phase);
	vec2 h = hash22(id + floor(phase) * vec2(1.0, 13.0));
	vec2 v = fract(g) - 0.5 - (h - 0.5) * 0.32;
	float r = length(v);
	float d = (r - 0.34 * age*(1.32-.32*age)) * 29.0;
	float k = sin(d*2.95)*exp(-.116*(d+1.45)*(d+1.45))*.57;
	float strength = (1.0 - smoothstep(0.42, 0.98, age)) * smoothstep(0.0, 0.12, age);
	return v / max(0.001, r) * k * strength * smoothstep(h.y - 0.15, h.y + 0.15, rain);
}

global uniform sampler2D rain_wave_data : filter_nearest, repeat_disable;
global uniform vec4 rain_wave_grid;

// 在受雨面切平面上计算行进的波峰与波谷，先合成有符号坡度，最后只做一次光照。
vec2 local_waves(vec3 pos, float dist) {
	if (dist>=5.6 || rain_wave_grid.w<1.) return vec2(0.);
	ivec2 cell=ivec2(floor((pos.xz-rain_wave_grid.xy)*rain_wave_grid.z));
	int count=int(rain_wave_grid.w);
	ivec2 start=ivec2(cell.x*count*2,cell.y);
	vec2 slope=vec2(0.);
	for(int i=0;i<count;i++) {
		vec4 hit=texelFetch(rain_wave_data,start+ivec2(i*2,0),0);
		if(hit.w<=0.) break;
		vec3 rel=pos-hit.xyz;
		float d=length(rel);
		if(d>=hit.w) continue;
		vec4 wave=texelFetch(rain_wave_data,start+ivec2(i*2+1,0),0);
		if(abs(dot(wave.xyz,rel))>.021) continue;
		float age=wave.w;
		float r=d/hit.w;
		float phase=(r-.90*age*(1.51-.51*age))*15.;
		float k=sin(phase*2.28)*exp(-.18*(phase+1.26)*(phase+1.26));
		k*=smoothstep(0.,.09,age)*(1.-age)*(1.-smoothstep(.83,1.,r));
		slope+=rel.xz/max(d,.0001)*k;
	}
	return slope*(1.-smoothstep(3.8,5.6,dist));
}

vec3 pool_normal(vec3 pos, float seconds, float rain, float strength, float dist) {
	vec2 p=pos.xz;
	vec2 hits=local_waves(pos,dist);
	float gain = strength * smoothstep(0.0, 0.28, rain) * (1.0 - smoothstep(5.0, 16.0, dist));
	if (gain < 0.005) return normalize(vec3(-hits.x*.29,1.,-hits.y*.29));
	vec2 jitter=vec2(sin(p.y*31.+p.x*13.+seconds*2.),sin(p.x*43.-p.y*28.-seconds*1.7));
	p+=jitter*(.001+.004*smoothstep(.35,.93,rain))+.006*hits;
	vec2 slope = wave_slope(p * 3.3, seconds * 1.85, rain)
		+ wave_slope(p * 4.6 + 12.31, seconds * 2.3, rain) * 0.68;
	float storm = smoothstep(.41,.95,rain)*(1.-smoothstep(4.,10.,dist));
	if (storm>.005) {
		// 两个旋转的细尺度波场叠加，暴雨近景不断打断旧环和灯光倒影。
		mat2 rot = mat2(vec2(.8,.6),vec2(-.6,.8));
		vec2 q = rot*p;
		slope += storm*transpose(rot)*(wave_slope(q*6.1+9.17,seconds*2.67,rain)
			+wave_slope(q*8.37-3.13,seconds*3.12,rain)*.71);
		gain = mix(gain, max(gain,.85),storm);
	}
	slope = slope*.39*gain+hits*.29;
	return normalize(vec3(-slope.x, 1.0, -slope.y));
}

// 雨量，不是累计湿度或手动水位。35% 开始，42.5% 半浸润，50% 连续水膜。
float rain_film(float rain) {
	return smoothstep(.35,.50,rain);
}
