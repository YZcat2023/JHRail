shader_type spatial;
render_mode cull_disabled;
uniform vec4 base : source_color;
uniform float metal;
uniform float rough;
uniform bool gear;
uniform bool tread;
uniform vec4 weather;
uniform float variation;
varying vec3 local_pos;
float grain(vec2 cell){
    vec3 p=fract(vec3(cell.xyx)*vec3(.1031,.11369,.13787));
    p+=dot(p,p.yzx+19.19);
    return fract((p.x+p.y)*p.z);
}
float value_at(vec2 p){
    vec2 i=floor(p);
    vec2 f=smoothstep(vec2(0.),vec2(1.),fract(p));
    return mix(mix(grain(i),grain(i+vec2(1,0)),f.x),mix(grain(i+vec2(0,1)),grain(i+vec2(1)),f.x),f.y);
}
void vertex(){
    local_pos=VERTEX;
}
void fragment(){
    if(!FRONT_FACING){NORMAL=-NORMAL;}
    vec3 p=local_pos;
    vec2 uv=vec2(p.z+p.x*.79,p.y+p.x*.05)+vec2(variation*.739,variation*.17);
    float mottling=value_at(uv*9.)*.57+value_at(uv*36.)*.43;
    float rain=value_at(uv*vec2(94.,1.23));
    float low=gear?1.:1.-smoothstep(.95,2.18,p.y);
    float joint=1.-smoothstep(.008,.09,abs(p.y-1.225));
    float wash=weather.y*smoothstep(.52,.96,rain)*(.36+.64*mottling);
    float powder=weather.x*(.1+.88*low)*(.3+.7*mottling);
    float oxide=smoothstep(.81,.99,mottling+weather.z*.53)*weather.z*max(low,joint);
    float bleach=weather.w*(gear?.09:smoothstep(1.,4.1,p.y))*(.5+mottling*.5);
    float wear=max(max(weather.x,weather.y),max(weather.z,weather.w));
    vec3 paint=base.rgb*mix(vec3(1),COLOR.rgb,wear);
    paint=mix(paint,paint*.87+vec3(.117,.112,.092),bleach);
    paint=mix(paint,vec3(.063,.045,.028),wash*.6);
    paint=mix(paint,vec3(.143,.105,.067),powder);
    paint=mix(paint,vec3(.19,.052,.014),oxide);
    float grime=clamp(powder+.65*wash+oxide,0.,1.);
    ALBEDO=tread?base.rgb:paint;
    ROUGHNESS=tread?rough:mix(rough,.93,grime);
    METALLIC=tread?metal:metal*(1.-grime);
}
