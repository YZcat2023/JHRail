shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform sampler2D stone_mask : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float stone_cut = 0.0;
uniform float snow_cover;
uniform float snow_thickness_m;
uniform float retention = 1.0;
uniform sampler2D snow_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 world;
varying float up;
#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/drift.gdshaderinc"

// 雪面起伏（无量纲，约 -0.6..0.6）：宽雪包 + 米级雪团 + 近景细粒。
// 只用于法线/明暗/透底，不参与积雪阈值，避免把初雪打成像素噪点。
float snow_lumps(vec2 p, float fine_gain) {
    mat2 turn = mat2(vec2(0.799, 0.601), vec2(-0.601, 0.799));
    mat2 turn2 = turn * turn;
    float broad = 0.42 * drift_noise(turn2 * p * 0.55 + vec2(1.3, 4.2));
    float clump = 0.46 * drift_noise(p * 1.35 + vec2(3.1, 8.4))
                + 0.24 * drift_noise(turn2 * p * 2.6 + vec2(11.7, 2.9));
    float fine = 0.12 * drift_noise(turn * p * 6.4 + vec2(5.3, 12.1));
    return broad + clump + fine * fine_gain;
}

void vertex() {
    world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    up = (MODEL_NORMAL_MATRIX * NORMAL).y;
    VERTEX.y += 0.002;
}

void fragment() {
    if (stone_cut > 0.0 && texture(stone_mask, UV).a * COLOR.a < stone_cut) { discard; }
    vec2 p = world.xz;
    float amount = snow_cover * retention;
    float depth = smoothstep(0.015, 0.12, snow_thickness_m * amount);
    mat2 turn = mat2(vec2(0.799, 0.601), vec2(-0.601, 0.799));
    mat2 turn2 = turn * turn;

    // 积雪覆盖：大尺度风堆决定雪斑位置，中尺度絮团让边缘蓬松自然；
    // 高频细节只轻微扰动边界，保证初雪是柔和的连片薄雪，而不是抖动方格。
    float bank = 0.21 * drift_noise(p * 0.062 + 17.2) + 0.15 * drift_noise(turn * p * 0.27 - 6.4);
    float clump = drift_noise(turn2 * p * 0.9 + 3.7);
    float mass = amount * 0.60 + 0.40 * depth + (bank + 0.07 * clump) * (1.0 - depth);

    float footprint = max(length(dFdx(p)), length(dFdy(p)));
    float rock = 0.36 * drift_noise(p * 3.6) * (1.0 - smoothstep(0.065, 0.14, footprint))
               + 0.32 * drift_noise(turn * p * 10.0 + 7.9) * (1.0 - smoothstep(0.024, 0.05, footprint))
               + 0.32 * drift_noise(turn2 * p * 5.7 + 18.3) * (1.0 - smoothstep(0.04, 0.09, footprint));
    float level = mass + rock * 0.04 * (1.0 - 0.6 * depth);
    float feather = 0.16 + 0.07 * smoothstep(0.01, 0.08, footprint);
    float cover = smoothstep(0.5 - feather, 0.5 + feather, level) * smoothstep(0.42, 0.9, up);

    // 雪面法线：对雪包高度场做有限差分，得到可见的雪团凸起与沟壑明暗。
    float eps = 0.06;
    float fine_gain = 1.0 - smoothstep(0.015, 0.05, footprint);
    float lump_c = snow_lumps(p, fine_gain);
    float lump_x = snow_lumps(p + vec2(eps, 0.0), fine_gain);
    float lump_z = snow_lumps(p + vec2(0.0, eps), fine_gain);
    float h_scale = snow_thickness_m * (0.35 + 0.65 * depth) * (0.60 + 0.40 * cover);
    float dhx = (lump_x - lump_c) / eps * h_scale * 0.95;
    float dhz = (lump_z - lump_c) / eps * h_scale * 0.95;
    vec3 nw = normalize(vec3(-dhx, 1.0, -dhz));
    NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);

    // 雪面颜色/透底：雪团顶部更白亮，沟槽偏冷灰并略透出下面的地面/道砟/枕木。
    float crest = smoothstep(-0.42, 0.36, lump_c);
    vec3 tex = texture(snow_tex, p * 0.13).rgb;
    vec3 snow_col = mix(vec3(0.66, 0.72, 0.82), tex, 0.56) * (0.88 + 0.20 * crest + rock * 0.05);
    float gap = smoothstep(-0.48, -0.20, lump_c);
    float fill = mix(0.58, 1.0, gap);
    ALBEDO = snow_col;
    ROUGHNESS = 0.90 - 0.12 * crest;
    SPECULAR = 0.28;
    ALPHA = clamp(cover * fill * smoothstep(0.0, 0.16, amount), 0.0, 1.0);
}
