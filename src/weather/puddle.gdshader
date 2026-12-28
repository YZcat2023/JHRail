shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;
// 地形网格零抬高，采样线路掩码的轨旁汇水、走廊阻挡与洼地倾向。
#include "res://src/weather/puddle_field.gdshaderinc"

uniform sampler2D corridor_mask : filter_linear_mipmap, repeat_disable;
uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 1.37;
uniform vec3 cam_pos = vec3(0.0, 4.0, 0.0);

varying vec3 world_pos;
varying float upness;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	upness = (MODEL_NORMAL_MATRIX * NORMAL).y;
	// Godot 4.8 反向 Z：向相机微偏几个深度 ULP，不能减 w（会沉入地表）。
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z += 0.000002 * POSITION.z;
}

void fragment() {
	float dist = distance(world_pos, cam_pos);
	vec2 p = world_pos.xz;
	vec3 region = texture(corridor_mask, p / 1000.0 + 0.5).rgb;
	float support = (1.0 - smoothstep(0.10, 0.5, region.g)) * smoothstep(0.976, 0.999, upness);
	float d = basin_field(p, noise_seed, 0.31) - fill_line(standing_water)
		+ 0.053 * region.r + 0.084 * region.b - 0.024;
	d -= 0.14 * smoothstep(30.0, 125.0, dist) + 0.28 * (1.0 - support);
	float aa = clamp(fwidth(d) * 0.55, 0.001, 0.05);
	float fade = (1. - smoothstep(85.,165.,dist))*support*(1.-smoothstep(.03,.16,snow_cover));
	float film = rain_film(rain_amount);
	if ((film<.001 && d < -.046-aa) || fade < .005) discard;
	float level = smoothstep(.0,.12,standing_water);
	float rim = smoothstep(-.046-aa,.0,d)*level;
	float pool = smoothstep(-aa,aa+.006,d)*level;
	float water = mix(pool,1.,film);
	float depth = max(smoothstep(.0,.07,d)*level,film*.49);
	vec3 wn = pool_normal(world_pos, time_s, rain_amount, max(pool,.47*film), dist);
	NORMAL = mat3(VIEW_MATRIX) * wn;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	// 湿边仍可见原地表纹理，水心更平，掠射角反光最强。
	ALBEDO = mix(vec3(0.033,0.029,0.023) * (1.0-0.42*wetness), vec3(0.022,0.031,0.036), depth);
	ROUGHNESS = mix(0.42, mix(0.135,0.048,depth), water);
	SPECULAR = mix(0.38, 0.62, water);
	ALPHA = fade * mix(0.21 * rim, min(0.91, 0.27 + 0.28*depth + 0.55*fres), water);
}
