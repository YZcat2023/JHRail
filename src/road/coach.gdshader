shader_type spatial;
render_mode cull_disabled;
uniform int finish;
uniform vec2 axles;
uniform float wear;
uniform float mud_wetness;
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
    float fade=wear*film*.078;
    ALBEDO=base*(.92+film*.12)+fade*.26;
    ROUGHNESS=(finish==0?.29:.54)+film*.13;
    SPECULAR=finish==0?.43:.31;
    if(finish==0){
        // Pin the spray pattern to the body. Only the optical state changes in rain.
        vec2 spots=uv+vec2(36.7,14.1)*wear;
        float density=clamp((1.-smoothstep(.28,.92,local.y))*.56+spray*.8,0.,1.);
        float flecks=noise2(spots*83.)*.68+noise2(spots*39.)*.32;
        float threshold=.91-density*.22;
        float aa=clamp(fwidth(flecks)*.45,.025,.15);
        float mud=clamp(dust*.46+smoothstep(threshold-aa,threshold+aa,flecks)*density*wear,0.,.95);
        vec3 soil=mix(vec3(.34,.249,.155),vec3(.092,.052,.023),mud_wetness);
        ALBEDO=mix(ALBEDO,soil*(.68+.58*film),mud);
        ROUGHNESS=mix(ROUGHNESS,mix(.92,.19,mud_wetness),mud);
        SPECULAR=mix(SPECULAR,mix(.15,.62,mud_wetness),mud);
        CLEARCOAT=.32*(1.-mud)+.42*mud*mud_wetness;
        CLEARCOAT_ROUGHNESS=mix(.34,.16,mud_wetness);
    }
}
