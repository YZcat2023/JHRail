shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, diffuse_burley, specular_schlick_ggx;
// 道床与平台复用实际道砟网格，UV2 排除边坡和外沿。
#include "res://src/weather/puddle_field.gdshaderinc"

uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 1.37;
uniform vec3 cam_pos = vec3(0.0, 4.0, 0.0);

varying vec3 world_pos;
varying vec2 support_uv2;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	support_uv2 = UV2;
	// Godot 4.8 反向 Z：向相机微偏几个深度 ULP，不能减 w（会沉入地表）。
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z += 0.000002 * POSITION.z;
}

void fragment() {
	float dist = distance(world_pos, cam_pos);
#if CURRENT_RENDERER == RENDERER_MOBILE
	// The original distance fade is already zero here.
	if (dist >= 165.0 || standing_water <= 0.003 || snow_cover >= 0.16) { discard; }
#endif
	vec2 p = world_pos.xz;
	float support = smoothstep(0.72, 0.96, support_uv2.y)
		* smoothstep(0.08, 0.20, support_uv2.x)
		* (1.0 - smoothstep(0.80, 0.92, support_uv2.x));
	// 道砟比泥地排水快，水洼更碎。
	float d = basin_field(p, noise_seed, 0.56) - fill_line(standing_water) - 0.126;
	d -= 0.14 * smoothstep(30.0, 125.0, dist) + 0.28 * (1.0 - support);
	float aa = clamp(fwidth(d) * 0.55, 0.001, 0.05);
	float fade = (1. - smoothstep(85.,165.,dist))*support*(1.-smoothstep(.03,.16,snow_cover));
	// 不依赖为石子光照平滑过的顶点法线：超高、纵坡、边坡不能挂水面。
	if (abs(dFdx(world_pos.y))+abs(dFdy(world_pos.y)) > .000001 || d < -.046-aa || fade < .005) discard;
	float level = smoothstep(.0,.12,standing_water);
	float rim = smoothstep(-.046-aa,.0,d)*level;
	float water = smoothstep(-aa,aa+.006,d)*level;
	float depth = smoothstep(.0,.07,d)*level;
	vec3 wn = pool_normal(world_pos, time_s, rain_amount, water, dist);
	NORMAL = mat3(VIEW_MATRIX) * wn;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	// 湿边仍可见原地表纹理，水心更平，掠射角反光最强。
	ALBEDO = mix(vec3(0.033,0.029,0.023) * (1.0-0.42*wetness), vec3(0.022,0.031,0.036), depth);
	ROUGHNESS = mix(0.42, mix(0.135,0.048,depth), water);
	SPECULAR = mix(0.38, 0.62, water);
	ALPHA = fade * shallow_alpha(rim,depth,fres,water);
}
