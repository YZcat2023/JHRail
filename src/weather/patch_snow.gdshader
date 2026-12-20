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
    surface_snow(VIEW_MATRIX, patch_world, patch_up, ALBEDO, NORMAL, ROUGHNESS, ALPHA);
    SPECULAR = 0.28;
}
