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
 float kind=max(0.0,round(UV2.x));
 float id=UV2.y+seed*76.0;
 float r=rand1(id+17.0);
 vec3 base=COLOR.rgb;
 ROUGHNESS=0.88;
 if(kind<1.5){
  vec3 grain=texture(plaster,q*0.33).rgb;
  float patches=texture(dirt,q*0.135).r;
  float damp=1.0-smoothstep(0.3,2.1,p.y+patches*0.7);
  float runoff=0.0;
  if(UV2.x<0.0){
   float streak=texture(dirt,q*vec2(1.13,0.073)).r;
   // The 0.22 m roof slab is centered at the wall top.
   float drop=-UV2.x-0.11-p.y;
   float eave=smoothstep(0.44,0.82,streak)*(1.0-smoothstep(0.0,0.65+2.4*patches,drop));
   float sill=0.0;
   if(abs(n.z)>0.9 && UV2.y>0.0 && UV.y>=0.0){
    float corner=abs(abs(UV.x)-UV2.y);
    sill=(1.0-smoothstep(0.015,0.145,corner))*(1.0-smoothstep(0.0,0.32+0.54*streak,UV.y));
   }
   runoff=0.38*eave+0.36*sill;
  }
  float grime=clamp(patches*0.45+damp*0.63+runoff,0.,0.93);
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
  // Circular guard with a fine square mesh over a recessed three-blade rotor.
  vec2 fan_p = UV - vec2(0.5);
  vec2 pixel = max(fwidth(fan_p), vec2(0.0001));
  float aa = max(pixel.x, pixel.y);
  float angle = atan(fan_p.y, fan_p.x + 0.00001);
  float blade = smoothstep(-0.06, 0.16, cos(3.0*angle - 5.5*rad))
              * (1.0-smoothstep(0.365,0.405,rad));
  vec3 rotor = base * mix(0.055,0.26,blade);
  rotor = mix(rotor,base*0.40,1.0-smoothstep(0.077,0.077+aa,rad));
  vec2 dist = abs(fract(fan_p*19.0+0.5)-0.5);
  vec2 footprint = pixel*19.0;
  vec2 wire = 1.0-smoothstep(vec2(0.075)-0.5*footprint,vec2(0.075)+0.5*footprint,dist);
  wire = mix(wire,vec2(0.15),smoothstep(vec2(0.35),vec2(0.95),footprint));
  vec3 grille = mix(rotor,base*0.86,1.0-(1.0-wire.x)*(1.0-wire.y));
  grille = mix(grille,base*0.68,smoothstep(0.427-aa*0.5,0.427+aa*0.5,rad));
  base = mix(grille,base,smoothstep(0.46-aa*0.5,0.46+aa*0.5,rad));
 }else{EMISSION=night*vec3(3.0,1.65,0.68);}
 ALBEDO=base;
}
