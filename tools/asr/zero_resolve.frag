#version 450
#extension GL_GOOGLE_include_directive : require
#include "sgsr1.glsl"
layout(push_constant) uniform Options { uint flags; } options;
layout(location=0) in vec2 physicalUV;
layout(binding=4) uniform sampler2D canvas;
layout(location=0) out vec4 color;
layout(binding=0) uniform sampler2D lastReal;
layout(binding=1) uniform sampler2D nextReal;
layout(binding=2) uniform sampler2D generated;
layout(std430,binding=3) readonly buffer Correction { float bias; };
float peak(vec3 d) { return max(max(abs(d.r),abs(d.g)),abs(d.b)); }
void main() {
    // Invert the same clip-space rotation used by the Godot screen blit.
    uint quarter = options.flags & 3u;
    vec2 uv = physicalUV;
    if (quarter == 1u) uv = vec2(1.0-physicalUV.y,physicalUV.x);
    if (quarter == 2u) uv = 1.0-physicalUV;
    if (quarter == 3u) uv = vec2(physicalUV.y,1.0-physicalUV.x);
    ivec2 p = ivec2(uv * vec2(textureSize(canvas,0)));
    vec4 b = texelFetch(nextReal,p,0);
    vec4 a = texelFetch(lastReal,p,0);
    bool useGsr = (options.flags & 4u) != 0u;
    vec3 base = useGsr ? sgsr1(generated,uv) : textureLod(generated,uv,0.0).rgb;
    vec3 m = clamp(base + 4.0*bias*base*(1.0-base),0.0,1.0);
    float stable = 1.0-smoothstep(0.008,0.055,peak(b.rgb-a.rgb));
    // Preserve motion crossing a flat same-coloured background (e.g. poles
    // moving across sky). Retain stationary scene detail.
    float edge = peak(abs(dFdx(b.rgb))+abs(dFdy(b.rgb)));
    float hold = max(smoothstep(0.04,0.18,edge),1.0-smoothstep(0.045,0.16,peak(b.rgb-m)));
    vec3 scene = mix(m,b.rgb,stable*hold);
    // Canvas RGB = premultiplied UI + (1-coverage)*currentScene.
    // Replace only that scene contribution, preserving glass and glyph edges.
    vec4 ui = texelFetch(canvas,p,0);
    color = vec4(clamp(ui.rgb + (scene-b.rgb)*(1.0-ui.a),0.0,1.0),1.0);
}
