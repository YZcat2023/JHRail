// 表面坐标以米计，+Y 向上。返回覆盖率、两轴法线斜率、薄湿印。
// 所有随机量锁在玻璃/车体局部；同一颗珠子从吸附到滑落保持同一条歪曲路径。
vec3 bead_hash(vec2 cell) {
	vec3 q = fract(vec3(cell.xyx) * vec3(.1031,.1030,.0973));
	q += dot(q,q.yxz+33.33);
	return fract((q.xxy+q.yzz)*q.zyx);
}

float wet_noise(vec2 p) {
	vec2 id=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(bead_hash(id).x,bead_hash(id+vec2(1.,0.)).x,f.x),
		mix(bead_hash(id+vec2(0.,1.)).x,bead_hash(id+1.).x,f.x),f.y);
}

// 局部米制的多尺度聚散：相邻水珠共享一个汇水区，不把每格都填满。
float bead_patch(vec2 p) {
	float pool = wet_noise(p*vec2(3.8,2.6)+6.17);
	float detail = wet_noise(p*vec2(13.7,9.5)+pool*2.7);
	return .035+.965*smoothstep(.305,.685,.60*pool+.40*detail);
}

// 距离场的平滑并集同时混合梯度，接触处长出细颈而非两圈相交的亮边。
vec3 bead_join(vec3 a, vec3 b, float k) {
	float h = clamp(0.5 + 0.5*(b.x-a.x)/k, 0.0, 1.0);
	vec3 v = mix(b,a,h);
	v.x -= k*h*(1.0-h);
	return v;
}

vec3 lobe(vec2 q, float r, float sag) {
	q.x *= 1.0 + sag*q.y;
	q.y *= 1.0 - 0.26*sag;
	return vec3(length(q)-r, q/max(r,0.01));
}

vec4 bead_cluster(vec2 p, float scale, float seed, float t, float density, float drag, float footprint) {
	vec2 g = p*scale + vec2(seed, seed*.53);
	vec2 id = floor(g);
	vec3 h = bead_hash(id);
	vec3 v = bead_hash(id+35.7);
	float keep = smoothstep(h.z-.055,h.z+.055,density);
	if (keep < .001) return vec4(0.0);
	float ph = fract(t/(3.5+5.3*v.y)+v.z);
	float born = smoothstep(0.0,.13,ph);
	float slide = smoothstep(.54,.95,ph);
	float end = 1.0-smoothstep(.90,1.0,ph);
	float travel = .16+.15*h.y;
	float fall = travel*slide;
	float spread = smoothstep(.06,.62,ph);
	float r = (.031+.105*v.x*v.x)*(.64+.36*spread);
	// 上小下大，偏心的侧瓣先挂住，水头下行时把邻珠拉成一体并吞并。
	vec2 q = fract(g)-.5 - vec2((h.x-.5)*.40,.076+.16*(h.y-.5));
	float along = clamp(-q.y,0.0,travel);
	float lean = drag*.29+(v.z-.5)*.18;
	q.x -= along*lean + .019*sin(17.0*q.y+v.y*25.0) + .008*sin(44.0*q.y+h.x*18.0);
	vec2 head = q + vec2(0.,fall);
	vec3 shape = lobe(head,r, .42+.52*h.y);
	vec2 neighbour = vec2((h.x>.5?-1.:1.)*(.05+.062*v.x),-.115-.04*h.x);
	vec3 small = lobe(q - mix(neighbour,vec2(0.,-fall),smoothstep(.28,.77,slide)),
		r*(.37+.36*h.y)*(1.-slide),.28);
	shape = bead_join(shape, small, .048);
	vec2 lip = vec2((v.y-.5)*r*1.18,r*(.46+.69*v.z));
	shape = bead_join(shape,lobe(head-lip,r*.58,.3),.04);
	float aa = clamp(footprint*scale*.56,.009,.14);
	float cover = (1.-smoothstep(-aa,aa,shape.x))*born*end*smoothstep(.34*aa,1.4*aa,r);
	float trail = smoothstep(-fall,-fall+.05,q.y)*(1.-smoothstep(.0,.055,q.y));
	float track = (1.-smoothstep(r*.11,r*.47+aa,abs(q.x)))*trail*(1.-smoothstep(.82,1.,ph));
	return vec4(cover*keep,clamp(shape.yz,vec2(-1.),vec2(1.)),track*keep);
}

// 第二尺度的小珠稳定钉在漆面，太小无法分辨时淡出而不是闪烁。
vec4 micro_beads(vec2 p, float scale, float density, float footprint) {
	vec2 g = p*scale;
	vec3 h = bead_hash(floor(g));
	vec2 q = fract(g)-.5-(h.xy-.5)*.60;
	q.y *= .78+.29*h.x;
	q.x += q.y*(h.y-.5)*.54;
	float r = .034+.112*h.x*h.x;
	float aa = max(.012,footprint*scale*.55);
	float m = (1.-smoothstep(r-aa,r+aa,length(q)))*step(h.z,density)*smoothstep(.45*aa,1.3*aa,r);
	return vec4(m,clamp(q/r,vec2(-1.),vec2(1.)),0.);
}

vec4 bead_field(vec2 p, float t, float density, float drag, float pixel, float detail) {
	float cluster = density*bead_patch(p);
	vec2 warp = vec2(sin(p.y*21.+sin(p.x*15.)),cos(p.x*17.+p.y*14.))*.007;
	p += warp;
	vec4 drops = bead_cluster(p,16.7,3.7,t,cluster,drag,pixel);
	if (detail > .01) {
		vec4 fine = micro_beads(p,73.,cluster*.81,pixel);
		vec4 mid = bead_cluster(p+warp.yx,32.3,5.16,t*.84,cluster*.84,drag,pixel);
		fine.x *= detail;
		mid.xw *= detail;
		if (fine.x > mid.x) mid.xyz = fine.xyz;
		if (mid.x > drops.x) drops.xyz = mid.xyz;
		drops.w = max(drops.w,mid.w);
	}
	return drops;
}

// 每个汇水点延迟启滑，短暂加速后断流。只在走过的路径上留下更平的湿印。
// 路程 3–15 cm；液头半宽不超过 2.5 mm，亚像素时减淡，禁止扩大核来抗锯齿。
vec4 flow_layer(vec2 p, float t, float rain, float pixel) {
	vec2 grid = p*vec2(13.,3.7);
	grid.y += bead_hash(vec2(floor(grid.x),9.3)).x;
	vec2 cell = floor(grid);
	vec3 h = bead_hash(cell+2.13);
	vec3 j = bead_hash(cell-17.1);
	float life = 3.4+4.1*j.y;
	float age = mod(t+life*j.x,life);
	float enabled = smoothstep(h.z-.09,h.z+.06,.06+.54*rain);
	float visible = 1.-smoothstep(.002,.009,pixel);
	if (enabled*visible < .001) return vec4(0.);
	float y = (.78+.14*h.y-fract(grid.y))/3.7;
	float dx = (fract(grid.x)-.5-(h.x-.5)*.72)/13.
		+.0019*sin(y*53.+j.x*26.)+.00074*sin(y*131.+j.y*13.);
	float travel = .03+.12*j.z;
	float d = travel*smoothstep(.24,.85+h.y*.49,age);
	float r = .0011+.0014*h.y;
	float aa = clamp(.46*pixel,.00016,.001);
	float head = length(vec2(dx,(y-d)*.71));
	float cap = (1.-smoothstep(r-aa,r+aa,head))*smoothstep(0.,.24,age)*(1.-smoothstep(1.14,1.7,age));
	float behind = d-y;
	float wet = smoothstep(-.001,.005,behind)*smoothstep(-.002,.008,y);
	float pinch = .64+.35*sin(y*180.+28.*j.y);
	float line = (1.-smoothstep(.0003,.0014+aa,abs(dx)))*wet*pinch
		*(1.-smoothstep(.004,.041,behind))*(1.-smoothstep(.75,1.35,age));
	float mark = (1.-smoothstep(.001,.0039+aa,abs(dx)))*wet*(.47+.53*pinch)*(1.-smoothstep(1.15,life,age));
	return vec4(max(cap,line)*enabled*visible,clamp(dx/r,-1.,1.),clamp((y-d)/r,-1.,1.),mark*enabled*visible);
}

// 凸透镜的暗弧随坡度偏向一侧，内部颜色由真实背景折射提供，亮弧只取背景光。
vec3 bead_transmission(vec3 bg, vec3 refracted, vec2 slope) {
	float rim = smoothstep(.36,1.14,length(slope));
	float top = smoothstep(-.58,.59,slope.y-.27*slope.x);
	return refracted*(1.-rim*(.30+.60*top)) + bg*rim*(1.-top)*.32;
}
