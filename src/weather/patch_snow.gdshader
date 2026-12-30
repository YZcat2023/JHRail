shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform sampler2D stone_mask : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float stone_cut = 0.0;
uniform float snow_cover;
uniform float snow_thickness_m;
uniform float retention = 1.0;
uniform sampler2D snow_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 patch_world;
varying float patch_up;
#include "res://src/weather/surface_snow.gdshaderinc"
void vertex() {
    patch_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    patch_up = (MODEL_NORMAL_MATRIX * NORMAL).y;
    VERTEX.y += 0.002;
}

void fragment() {
    if (stone_cut > 0.0 && texture(stone_mask, UV).a * COLOR.a < stone_cut) { discard; }
#if CURRENT_RENDERER == RENDERER_MOBILE
    float meters = length(VERTEX);
    float amount = snow_cover * retention;
    if (amount <= 0.0 || patch_up <= 0.42) { discard; }
    // Keep the original bank coordinates at both transitions.
    vec2 p = patch_world.xz;
    float px = max(length(dFdx(p)), length(dFdy(p)));
    vec2 dx = dFdx(p) * 0.13;
    vec2 dy = dFdy(p) * 0.13;
    vec3 top = normalize((VIEW_MATRIX * vec4(0.,1.,0.,0.)).xyz);
    if (meters < 30.0) {
        surface_snow(VIEW_MATRIX, patch_world, patch_up, ALBEDO, NORMAL, ROUGHNESS, ALPHA);
    }
    if (meters > 20.0) {
        float near_mix = smoothstep(20.,30.,meters);
        float far_mix = smoothstep(75.,100.,meters);
        float depth = smoothstep(0.015,0.12,snow_thickness_m * amount);
        float bank = 0.21 * drift_noise(p * 0.062 + 17.2);
        vec3 tint = vec3(0.83,0.87,0.92);
        if (meters < 100.) {
            mat2 turn = mat2(vec2(0.799,0.601),vec2(-0.601,0.799));
            bank += (1.-far_mix)*0.15*drift_noise(turn*p*0.27-6.4);
            tint = mix(mix(vec3(0.66,0.72,0.82),textureGrad(snow_tex,p*0.13,dx,dy).rgb,0.56),tint,far_mix);
        }
        float mass = amount*0.60+0.40*depth+bank*(1.-depth);
        float edge = 0.16+0.07*smoothstep(0.01,0.08,px);
        float opacity = smoothstep(0.5-edge,0.5+edge,mass)*smoothstep(0.42,0.9,patch_up)*smoothstep(0.,0.16,amount);
        if (meters >= 30.) {
            ALBEDO=tint; NORMAL=top; ROUGHNESS=0.84; ALPHA=opacity;
        } else {
            ALBEDO=mix(ALBEDO,tint,near_mix);
            NORMAL=normalize(mix(NORMAL,top,near_mix));
            ROUGHNESS=mix(ROUGHNESS,0.84,near_mix);
            ALPHA=mix(ALPHA,opacity,near_mix);
        }
    }
#else
    surface_snow(VIEW_MATRIX, patch_world, patch_up, ALBEDO, NORMAL, ROUGHNESS, ALPHA);
#endif
    SPECULAR = 0.28;
}
