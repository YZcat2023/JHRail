shader_type spatial;
render_mode cull_disabled;
varying vec3 local_normal;
void vertex(){
    local_normal = NORMAL;
}
void fragment(){
    float edge=pow(1.-abs(dot(NORMAL,VIEW)),3.);
    float side=smoothstep(.45,.96,abs(local_normal.x));
    ALBEDO=vec3(.009,.019,.024);
    ROUGHNESS=.085;
    SPECULAR=.58;
    ALPHA=clamp(.47+.28*edge+.23*side,.47,.88);
}
