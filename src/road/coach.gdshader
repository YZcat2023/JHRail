shader_type spatial;
render_mode cull_disabled;
uniform int finish;
uniform vec2 axles;
uniform float wear;
varying vec3 local;
void vertex(){ local = VERTEX; }
float grain(vec2 p){
    vec3 a = fract(p.xyx * vec3(.1031,.11369,.13787));
    a += dot(a,a.yzx+19.19);
    return fract((a.x+a.y)*a.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=smoothstep(vec2(0.),vec2(1.),fract(p));
    return mix(mix(grain(i),grain(i+vec2(1,0)),f.x),
               mix(grain(i+vec2(0,1)),grain(i+1.),f.x),f.y);
}
void fragment(){
    vec2 uv=vec2(local.x+local.z,local.y);
    float streak=noise2(uv*vec2(83.,1.7));
    float speck=noise2(uv*115.);
    float film=noise2(uv*5.)*.6+streak*.25+speck*.15;
    float dz=min(abs(local.z-axles.x),abs(local.z-axles.y));
    float spray=1.-smoothstep(.5,1.18,length(vec2(dz,local.y-.44)));
    float dust=wear*(1.-smoothstep(.24,1.12,local.y)+spray*.67)*film;
    vec3 base=COLOR.rgb;
    if(finish==1){
        ALBEDO=base*(.55+film*.38);
        ROUGHNESS=.065+.09*film;
        SPECULAR=.72;
        METALLIC=.16;
    }else{
        float fade=wear*film*.078;
        ALBEDO=mix(base*(.92+film*.12)+fade*.26,vec3(.19,.138,.088),clamp(dust,0.,.76));
        ROUGHNESS=clamp((finish==0?.29:.54)+film*.13+dust*.38,0.,.96);
        SPECULAR=finish==0?.43:.31;
        CLEARCOAT=finish==0?.32*(1.-dust):0.;
        CLEARCOAT_ROUGHNESS=.34;
    }
}
