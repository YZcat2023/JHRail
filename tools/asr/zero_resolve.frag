#version 450
layout(location=0) in vec2 uv;
layout(location=0) out vec4 color;
layout(binding=0) uniform sampler2D lastReal;
layout(binding=1) uniform sampler2D nextReal;
layout(binding=2) uniform sampler2D generated;
layout(std430,binding=3) readonly buffer Correction { float bias; };
float peak(vec3 d) { return max(max(abs(d.r),abs(d.g)),abs(d.b)); }
void main() {
    // Never rescale the fixed UI with the 3D scene. A stable edge in the
    // two native-resolution endpoints keeps the later endpoint's exact RGB.
    ivec2 p = ivec2(gl_FragCoord.xy);
    vec4 a = texelFetch(lastReal,p,0);
    vec4 b = texelFetch(nextReal,p,0);
    vec3 m = textureLod(generated,uv,0.0).rgb;
    m = clamp(m + 4.0*bias*m*(1.0-m),0.0,1.0);
    float stable = 1.0-smoothstep(0.008,0.055,peak(b.rgb-a.rgb));
    // Preserve motion crossing a flat same-coloured background (e.g. poles
    // moving across sky). Keep high-contrast stationary glyphs at native size.
    float edge = peak(abs(dFdx(b.rgb))+abs(dFdy(b.rgb)));
    float hold = max(smoothstep(0.04,0.18,edge),1.0-smoothstep(0.045,0.16,peak(b.rgb-m)));
    color = vec4(mix(m,b.rgb,stable*hold),b.a);
}
