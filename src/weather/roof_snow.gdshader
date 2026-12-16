shader_type spatial;
render_mode cull_disabled;
#include "res://src/weather/snow_grain.gdshaderinc"
uniform float snow_cover = 0.0;
uniform float snow_thickness_m = 0.13;
varying vec3 local;
void vertex() {
    vec2 p = VERTEX.xz;
    float drift = 1.0 + 0.10*sin(5.0*p.x+2.7*p.y)+0.055*sin(9.0*p.y-3.2*p.x)+0.028*sin(23.0*p.x+12.0*p.y);
    float h = snow_thickness_m*snow_cover;
    vec2 slope = -NORMAL.xz/max(NORMAL.y,0.01)+UV2*drift*h;
    slope += UV.x*h*(0.10*vec2(5.0,2.7)*cos(5.0*p.x+2.7*p.y)+0.055*vec2(-3.2,9.0)*cos(9.0*p.y-3.2*p.x));
    NORMAL = normalize(vec3(-slope.x,1.0,-slope.y));
    VERTEX.y += UV.x*drift*h;
    local = VERTEX;
}
void fragment() {
    if (snow_cover < 0.035) discard;
    NORMAL = normalize(NORMAL);
    float grain = powder3(local);
    ALBEDO = vec3(0.78,0.83,0.91)*(0.84+0.16*UV.x+grain);
    ROUGHNESS = 0.84-grain*0.35;
    SPECULAR = 0.28;
}
