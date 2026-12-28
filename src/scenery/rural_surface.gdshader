shader_type spatial;
global uniform float building_wet;
uniform int finish;
uniform int tile_style = 0;
uniform vec3 tint : source_color;
varying vec2 seed;
varying vec3 p;
varying vec3 n;
varying vec3 tone;
varying vec3 wN;
varying vec3 wTx;
varying vec3 wTy;
float rnd(vec2 v){
	vec3 q=fract(v.xyx*vec3(.1031,.1030,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
void vertex(){
	seed=MODEL_MATRIX[3].xz+vec2(tint.r,tint.g)*18.;p=VERTEX; n=NORMAL;
	// 每栋房屋按世界坐标得到稳定的色偏，同一栋不随帧变化
	vec2 ip=floor(MODEL_MATRIX[3].xz*4.0+0.5);
	tone=vec3(rnd(ip+vec2(3.1,7.7)),rnd(ip+vec2(13.7,1.9)),rnd(ip+vec2(5.3,21.1)));
	// 世界空间法线与 UV 切向基（供瓷砖凹凸用）
	wN=normalize((MODEL_MATRIX*vec4(NORMAL,0.)).xyz);
	vec3 tx=abs(NORMAL.x)>.6?vec3(0.,0.,1.):vec3(1.,0.,0.);
	vec3 ty=abs(NORMAL.y)>.6?vec3(0.,0.,1.):vec3(0.,1.,0.);
	wTx=normalize((MODEL_MATRIX*vec4(tx,0.)).xyz);
	wTy=normalize((MODEL_MATRIX*vec4(ty,0.)).xyz);
}
float noise2(vec2 v){
	vec2 i=floor(v),f=fract(v);
	f=f*f*(3.-2.*f);
	return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fbm(vec2 v){return noise2(v)*.5+noise2(v*2.8)*.25+noise2(v*6.3)*.15+noise2(v*16.)*.1;}
void fragment(){
	vec2 uv=abs(n.y)>.6?p.xz:vec2(abs(n.x)>.6?p.z:p.x,p.y);
	float cloud=fbm(uv*1.3+seed);
	float fleck=noise2(uv*105.);
	float drip=fbm(uv*vec2(12.,.85)+seed);
	float damp=1.-smoothstep(.3,1.1,p.y+.63*(cloud-.5));
	float peel=cloud+.18*fleck+.14*drip-.25*damp;
	vec3 c=tint;
	bool ceramic=finish==2;
	bool wood=finish==3;
	bool base=ceramic && p.y<.73;
	// 竖条瓷砖：宽 4–5cm、高 23–28cm，明显细长；tile_style 区分几组规格
	vec2 tile_scale=vec2(.050,.260);
	if(tile_style==1){tile_scale=vec2(.052,.285);}
	else if(tile_style==2){tile_scale=vec2(.046,.255);}
	else if(tile_style==3){tile_scale=vec2(.042,.235);}
	else if(tile_style==0){tile_scale=vec2(.052,.262);}
	vec2 scale=ceramic&&!base?tile_scale:vec2(.25,.083);
	vec2 grid=(uv+(ceramic?vec2(0.):.003*vec2(cloud,fleck)))/scale;
	if(!ceramic||base){grid.x+=.5*mod(floor(grid.y),2.);}
	float brick=rnd(floor(grid));
	vec2 d=(.5-abs(fract(grid)-.5))*scale;
	float aa=max(.0005,.42*length(fwidth(uv)));
	float line=ceramic?(tile_style>0?.0024:.0018):.004;
	float gap=1.-smoothstep(line-aa,line+aa,min(d.x,d.y));
	gap=mix(gap,ceramic?.07:.12,smoothstep(.012,.05,aa));
	vec3 clay=mix(vec3(.21,.082,.043),vec3(.53,.26,.14),brick)*(.64+.77*cloud);
	clay=mix(clay,vec3(.43,.36,.29),gap);
	if(finish==1){c=clay;}
	else if(ceramic){
		float tv=tile_style>0?(.86+.20*brick+.05*cloud):(.95+.08*brick);
		c=mix(base?vec3(.21,.033,.022):tint,vec3(.21,.19,.17),gap)*tv;
		// 瓷砖法线：砖缝凹槽 + 砖面微鼓 + 每块砖轻微倾斜
		if(!base){
			float bevel=.009;
			float m=min(d.x,d.y);
			float h0=smoothstep(0.,bevel,m);
			float hx=smoothstep(0.,bevel,min(d.x+.002,d.y));
			float hy=smoothstep(0.,bevel,min(d.x,d.y+.002));
			vec2 sd=vec2(fract(grid.x)<.5?1.:-1.,fract(grid.y)<.5?1.:-1.);
			vec2 g=vec2((hx-h0)*sd.x,(hy-h0)*sd.y)/.002;
			// 砖面内的轻微不均匀起伏
			float micro=noise2(uv*vec2(240.,36.)+floor(grid)*7.3)-.5;
			g+=vec2(micro*.6,(brick-.5)*.5);
			float k=tile_style>0?.0032:.0024;
			vec3 wn=normalize(wN-(wTx*g.x+wTy*g.y)*k);
			NORMAL=normalize((VIEW_MATRIX*vec4(wn,0.)).xyz);
		}
	}
	else if(wood){c*=.6+.75*noise2(uv*vec2(78.,1.7))+.45*cloud;}
	else if(finish==0||finish==4){
		c=mix(clay,c,smoothstep(.36,.41,peel));
		c*=.53+.78*cloud+.27*drip;
		if(finish==4){c*=.73+.27*smoothstep(.0,.025,abs(noise2(uv*3.+cloud)-.47));}
	}
	float streak=smoothstep(.58,.85,drip)*(1.-smoothstep(.0,.35,abs(fract((p.y-.38)/3.1)-.93)));
	c*=1.-.32*damp-.3*streak;
	c*=1.+(fleck-.5)*(ceramic?.045:.32)+(cloud-.5)*(ceramic?.11:.42);
	// 每栋房屋独立的冷暖、明度、饱和度微调（围绕原配色基色）
	float warm=tone.x*2.0-1.0;
	float lum=dot(c,vec3(.299,.587,.114));
	c=mix(c,vec3(lum),tone.z*.22);
	c*=vec3(1.0+.075*warm,1.0+.012*(tone.y*2.0-1.0),1.0-.085*warm)*mix(.88,1.12,tone.y);
	ALBEDO=c;
	// 白瓷砖保留釉面高反射；用云噪声让反射略有斑驳
	float wet=building_wet*smoothstep(-.25,.06,wN.y)*(.74+.26*drip);
	ALBEDO*=1.-wet*(ceramic?.045:.14);
	ROUGHNESS=ceramic?mix(.14,.26,cloud)-.055*wet:.89-(wood?.31:.22)*wet;
	SPECULAR=(ceramic?.68:.35)+.08*wet;
}
