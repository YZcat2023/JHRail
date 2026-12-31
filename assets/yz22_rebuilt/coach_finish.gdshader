shader_type spatial;
render_mode cull_disabled;
uniform vec4 base : source_color;
uniform float metal;
uniform float rough;
uniform bool gear;
uniform bool underside=false;
uniform bool end_enamel=false;
uniform bool tread;
uniform vec4 weather;
uniform float variation;
uniform sampler2D deposits : filter_linear_mipmap_anisotropic, repeat_disable;
uniform int roof_mode=0;
uniform sampler2D finish_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_scale=0.0;
uniform vec3 detail_offset;
uniform float sharpness=1.0;
uniform bool world_space=false;
varying vec3 local_pos;
varying vec3 detail_pos;
varying vec3 detail_axis;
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
    detail_pos=(world_space?(MODEL_MATRIX*vec4(VERTEX,1.)).xyz:VERTEX)*detail_scale+detail_offset;
    detail_axis=world_space?MODEL_NORMAL_MATRIX*NORMAL:NORMAL;
}
void fragment(){
    if(!FRONT_FACING){NORMAL=-NORMAL;}
    // Local coordinates keep the end-wall mask stable when the car turns.
    float cap=end_enamel?smoothstep(11.62,11.735,abs(local_pos.z))*smoothstep(3.22,3.56,local_pos.y):0.;
    if(detail_scale>0.){
        vec3 n=normalize(detail_axis);
        // Avoid projecting a single grazing texel row along the entire curved roof.
        vec3 weights=pow(abs(n),vec3(sharpness))*smoothstep(vec3(.015),vec3(.23),abs(n));
        weights/=max(dot(weights,vec3(1.)),.001);
        vec2 a=texture(finish_normal,detail_pos.zy).rg*2.-1.;
        vec2 b=texture(finish_normal,detail_pos.xz).rg*2.-1.;
        vec2 c=texture(finish_normal,detail_pos.xy).rg*2.-1.;
        vec3 bump=weights.x*vec3(0.,a.y,a.x)+weights.y*vec3(b.x,0.,b.y)+weights.z*vec3(c.x,c.y,0.);
        bump-=dot(n,bump)*n;
        vec3 delta=mat3(VIEW_MATRIX)*(world_space?bump:MODEL_NORMAL_MATRIX*bump);
        delta*=mix(1.,.30,cap);
        NORMAL=normalize(NORMAL+(FRONT_FACING?delta:-delta));
    }
    vec3 p=local_pos;
    vec2 uv=vec2(p.z+p.x*.79,p.y+p.x*.05)+vec2(variation*.739,variation*.17);
    float mottling=value_at(uv*9.)*.57+value_at(uv*36.)*.43;
    if(underside){
        // The side projection loses one dimension on horizontal floors and lids.
        vec2 plan=p.xz+vec2(variation*.739,variation*.17);
        float grime_xz=value_at(plan*9.)*.57+value_at(plan*36.)*.43;
        mottling=mix(mottling,grime_xz,smoothstep(.35,.87,abs(detail_axis.y)));
    }
    float rain=value_at(uv*vec2(94.,1.23));
    if(underside) rain=mix(rain,mottling,smoothstep(.35,.87,abs(detail_axis.y)));
    float low=gear?1.:1.-smoothstep(.95,2.18,p.y);
    float joint=1.-smoothstep(.008,.09,abs(p.y-1.225));
    float wash=weather.y*smoothstep(.52,.96,rain)*(.36+.64*mottling);
    float powder=weather.x*(.1+.88*low)*(.3+.7*mottling);
    float oxide=smoothstep(.81,.99,mottling+weather.z*.53)*weather.z*max(low,joint);
    float bleach=weather.w*(gear?.09:smoothstep(1.,4.1,p.y))*(.5+mottling*.5);
    // Retain a little fine weathering; do not let the upper end sheet
    // acquire broad dark patches at the roof return.
    wash*=mix(1.,.32,cap);
    powder*=mix(1.,.45,cap);
    bleach=mix(bleach,weather.w*.70,cap*.80);
    float wear=max(max(weather.x,weather.y),max(weather.z,weather.w));
    vec3 paint=base.rgb*mix(vec3(1),COLOR.rgb,wear*mix(1.,.35,cap));
    paint=mix(paint,paint*.87+vec3(.117,.112,.092),bleach);
    paint=mix(paint,vec3(.063,.045,.028),wash*.6);
    paint=mix(paint,vec3(.143,.105,.067),powder);
    paint=mix(paint,vec3(.19,.052,.014),oxide);
    float grime=clamp(powder+.65*wash+oxide,0.,1.);
    if(roof_mode!=0){
        vec3 film=texture(deposits,p.xz/vec2(3.2,24.)+.5).rgb;
        vec2 sample_pos=vec2(p.x+.43*p.y,p.z+.87*p.y)+variation*.153;
        float coarse=value_at(sample_pos*3.1);
        float fine=value_at(sample_pos*31.7);
        float ash=film.r*(.78+.38*coarse+.19*(fine-.5));
        float runs=film.g;
        float corrosion=film.b;
        if(roof_mode==2){
            // Vent caps retain only light soot; no hatch marks projected up onto them.
            ash=.13+.33*fine+.23*coarse;
            runs=0.;
            corrosion=.12*smoothstep(.71,.95,fine);
        }
        float soil=clamp(ash*weather.x*1.28,0.,.94);
        float damp=clamp(runs*weather.y*.92,0.,.76);
        float spots=clamp(corrosion*weather.z*1.68,0.,.93);
        vec3 enamel=mix(base.rgb,vec3(.63,.617,.543),weather.w*(.14+.26*coarse));
        paint=mix(enamel,vec3(.096,.085,.067),soil);
        paint=mix(paint,vec3(.064,.058,.044),damp);
        paint=mix(paint,vec3(.221,.081,.032),spots);
        grime=clamp(soil+.45*damp+spots,0.,1.);
    }
    ALBEDO=tread?base.rgb:paint;
    ROUGHNESS=tread?rough:mix(rough,.93,grime);
    METALLIC=tread?metal:metal*(1.-grime);
}
