// 地形、道床、硬质表面共用同一个静态汇水场。gl-noise / 哈希源自
// Faraz-Portfolio/demo-2023-rain-puddle (GPL-3.0)；水位曲线和落点波场为本项目实现。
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

global uniform sampler2D rain_wave_data : filter_nearest, repeat_disable;
global uniform vec4 rain_wave_grid;

// 网格只加速检索，不再从格心生成雨点。每个波包来自真实的水花事件。
// 同一片水只计算一次反射，波峰和波谷的有符号梯度先干涉、抵消。
vec2 local_waves(vec3 pos, float dist, float pixel) {
	if (dist>=7.4 || rain_wave_grid.w<1.) return vec2(0.);
	ivec2 cell=ivec2(floor((pos.xz-rain_wave_grid.xy)*rain_wave_grid.z));
	int count=int(rain_wave_grid.w);
	ivec2 start=ivec2(cell.x*count*2,cell.y);
	ivec2 bounds=textureSize(rain_wave_data,0);
	if (start.x<0 || start.y<0 || start.x>=bounds.x || start.y>=bounds.y) return vec2(0.);
	vec2 slope=vec2(0.);
	for(int i=0;i<count;i++) {
		vec4 hit=texelFetch(rain_wave_data,start+ivec2(i*2,0),0);
		if(hit.w<=0.) break;
		vec3 rel=pos-hit.xyz;
		if(dot(rel,rel)>=hit.w*hit.w) continue;
		vec4 wave=texelFetch(rain_wave_data,start+ivec2(i*2+1,0),0);
		vec3 normal=vec3(wave.x,sqrt(max(0.,1.-dot(wave.xy,wave.xy))),wave.y);
		if(abs(dot(normal,rel))>.012) continue;
		float age=wave.w;
		float d=length(rel);
		float r=d/hit.w;
		// 第一峰跟着水冠张开，随后才脱离冠沿向外传播，水冠塌下后自然衰减。
		float lip=wave.z*(1.-pow(max(0.,1.-age/.21),2.));
		float front=lip+(.91-wave.z)*age*(1.46-.46*age);
		float phase=(r-front)*13.;
		float k=sin(phase*1.98)*exp(-.19*(phase+1.05)*(phase+1.05));
		k*=smoothstep(0.,.065,age)*(1.-age)*(1.-smoothstep(.81,1.,r));
		slope+=rel.xz/max(d,.0001)*k*min(1.,.18*hit.w/max(.0001,pixel));
	}
	return slope*(1.-smoothstep(5.2,7.4,dist));
}

vec3 pool_normal(vec3 pos, float seconds, float rain, float strength, float dist) {
	float px=length(fwidth(pos.xz))*.5;
	vec2 slope=local_waves(pos,dist,px)*.177;
	// 暴雨碎波只扰动连续法线，不再铺第二套规则圆圈。
	float storm=smoothstep(.38,.96,rain)*(1.-smoothstep(.012,.050,px));
	if (storm>.002 && dist<12.) {
		vec2 q=pos.xz*38.+seconds*vec2(1.23,-.81);
		slope+=vec2(gln_simplex(q),gln_simplex(q.yx+31.7))*storm*.034;
	}
	slope*=smoothstep(.0,.55,strength);
	return normalize(vec3(-slope.x,1.,-slope.y));
}

// 环只是法线扰动；掠射角也不能用波峰把底材涂成白圈。
float shallow_alpha(float rim, float depth, float fres, float water) {
	return mix(.13*rim,min(.59,.135+.185*depth+.32*fres),water);
}

// 雨量，不是累计湿度或手动水位。35% 开始，42.5% 半浸润，50% 连续水膜。
float rain_film(float rain) {
	return smoothstep(.35,.50,rain);
}
