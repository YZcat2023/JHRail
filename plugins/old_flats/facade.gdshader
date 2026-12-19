shader_type spatial;
uniform sampler2D plaster : source_color,repeat_enable,filter_linear_mipmap;
uniform sampler2D dirt : repeat_enable,filter_linear_mipmap;
uniform float age;
uniform float lit;
uniform float night;
uniform float awake;
varying vec3 p;
varying vec3 n;
varying float seed;
void vertex(){
 p=VERTEX; n=NORMAL;
 seed=fract(dot(MODEL_MATRIX[3].xz,vec2(0.0137,0.0791)));
}
float rand1(float v){return fract(sin(v)*4375.123);}
void fragment(){
 vec2 q=abs(n.y)>0.5?p.xz:vec2(abs(n.x)>0.5?p.z:p.x,p.y);
 q+=seed*13.0;
 float kind=round(UV2.x);
 float id=UV2.y+seed*76.0;
 float r=rand1(id+17.0);
 vec3 base=COLOR.rgb;
 ROUGHNESS=0.88;
 if(kind<1.5){
  vec3 grain=texture(plaster,q*0.33).rgb;
  float patches=texture(dirt,q*0.135).r;
  // Sample a different drainage pattern at each slab, not a continuous wet band.
  float drop=mod(0.29-p.y,3.0);
  vec2 lip=vec2(q.x*0.71,(q.y+drop)*0.173+n.x*0.31);
  vec2 footprint=q*vec2(0.71,0.173);
  float flow=smoothstep(0.46,0.84,textureGrad(dirt,lip,dFdx(footprint),dFdy(footprint)).r);
  float streak=texture(dirt,q*vec2(1.37,0.095)).r;
  float trail=flow*(1.0-smoothstep(0.0,0.32+1.65*flow,drop));
  float bay=abs(mod(p.x+1.8,3.6)-1.8);
  float corner=1.0-smoothstep(0.0,0.16,abs(bay-(abs(p.x)<1.8?0.68:1.21)));
  float sill=mod(1.28-p.y,3.0);
  float run=abs(n.z)*corner*(1.0-smoothstep(0.0,0.35+patches,sill));
  float runoff=(trail*0.33+run*0.38)*smoothstep(0.2,0.8,streak);
  float damp=1.0-smoothstep(0.3,2.1,p.y+patches*0.7);
  float grime=clamp(patches*0.45+streak*0.12+runoff+damp*0.63,0.,0.93);
  base*=mix(vec3(1.0),vec3(0.36,0.27,0.19),min(1.,age*grime))*(0.68+grain*1.3);
  if(kind<0.5){
   base*=1.0+0.075*smoothstep(0.45,0.92,age*(patches*0.65+grain.r*0.6));
   EMISSION=night*vec3(0.58,0.29,0.10)*exp(-length(vec2(p.x,p.y-2.75))*1.8)*step(3.99,abs(p.z));
  }
 }else if(kind<3.5){
  float curtain=step(UV.x,0.08+0.66*r);
  float fold=0.84+0.16*sin(UV.x*84.0);
  base=mix(base*(0.37+r),vec3(0.24,0.27,0.21)*fold,curtain);
  ROUGHNESS=0.24;
  float on=kind>2.5?night:smoothstep(r*0.65,r*0.65+0.32,night)*step(rand1(id+2.0),lit*awake);
  vec3 light_color=mix(vec3(1.,0.52,0.20),vec3(0.68,0.87,1.),step(0.73,rand1(id+5.0)));
  EMISSION=light_color*on*(0.45+r)*mix(1.,fold*0.52,curtain)*(0.64+0.65*UV.y)*(kind>2.5?0.38:1.0);
 }else if(kind<4.5){
  float rad=length(UV-0.5);
  if(rad<0.46){base*=0.12+0.25*step(0.,sin(rad*97.));}
 }else{EMISSION=night*vec3(3.0,1.65,0.68);}
 ALBEDO=base;
}
