shader_type spatial;
render_mode cull_disabled;
varying vec3 p;
void vertex(){p=VERTEX;}
void fragment(){
    float edge=pow(1.-abs(dot(NORMAL,VIEW)),3.);
    ALBEDO=vec3(.017,.041,.05);
    ROUGHNESS=.075;
    SPECULAR=.64;
    ALPHA=clamp(.32+.41*edge+.12*abs(NORMAL.x),.32,.83);
}
