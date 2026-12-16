shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
varying vec2 wave;
varying vec3 tangent_x;
varying vec3 tangent_z;
void vertex() {
    wave = INSTANCE_CUSTOM.xy;
    vec2 nz2 = INSTANCE_CUSTOM.zw;
    float ny = sqrt(max(0.0, 1.0 - dot(nz2, nz2)));
    vec3 n = normalize(vec3(nz2.x, ny, nz2.y));
    vec3 ref = abs(n.x) > 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
    vec3 tx = normalize(ref - n * dot(ref, n));
    vec3 tz = normalize(cross(tx, n));
    tangent_x = tx;
    tangent_z = tz;
}
void fragment() {
    vec2 p = UV*2.0-1.0;
    float age = wave.x;
    float phase = wave.y*31.0;
    float r = length(p);
    vec2 radial = p/max(r,0.001);
    float radius = 0.04+0.85*age*(1.45-0.45*age);
    float x = r-radius+0.012*sin(p.x*14.0+phase)*sin(p.y*17.0);
    float aa = fwidth(x);
    float width = 0.041+age*0.024;
    float u = x/max(width,aa);
    float v = u+2.7;
    float slope = u*exp(-u*u)+0.45*v*exp(-v*v)*smoothstep(0.15,0.4,age);
    vec3 radial_world = normalize(radial.x * tangent_x + radial.y * tangent_z + vec3(0.00001));
    vec3 dir = normalize(mat3(VIEW_MATRIX)*radial_world + vec3(0.0001));
    float reflection = slope*(dot(dir,VIEW)+0.34*dir.x);
    float breakup = 0.7+0.3*sin(phase+p.x*19.0+p.y*13.0);
    ALBEDO = mix(vec3(0.012),vec3(0.34,0.42,0.48),step(0.0,reflection));
    ALPHA = abs(reflection)*breakup*(1.0-age)*(1.0-smoothstep(0.86,1.0,r))*width/max(width,aa)*0.85;
}
