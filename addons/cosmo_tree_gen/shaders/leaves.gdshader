// Copyright © 2026 CosmonautFrog - MIT License

// Two sided leaf cards that keep the CosmoTreeGen canopy normals on both faces.
shader_type spatial;
render_mode cull_disabled;

#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/drift.gdshaderinc"
uniform bool deciduous = false;
uniform float snow_cover = 0.0;
uniform float snow_thickness_m = 0.13;
// 季节（只作用于落叶树；常绿树 deciduous=false 完全不受影响）。
uniform float season_autumn : hint_range(0.0, 1.0) = 0.0;
uniform float season_winter : hint_range(0.0, 1.0) = 0.0;
// 先花后叶树种的展叶月控制；非该物候种保持 1.0。
uniform float leaf_visible : hint_range(0.0, 1.0) = 1.0;
uniform vec3 autumn_color : source_color = vec3(0.76, 0.52, 0.15);
uniform vec3 autumn_color_dry : source_color = vec3(0.55, 0.32, 0.11);
varying vec3 rest;
varying float facing_up;
varying float tree_seed;
varying vec3 instance_tint;
uniform vec4 albedo : source_color = vec4(1.0);
// Optional MultiMesh variation for procedurally placed generic shrubs.
uniform bool multimesh_tint = false;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.5;
uniform vec3 backlight : source_color = vec3(0.45, 0.5, 0.25);
uniform float ao_light_affect : hint_range(0.0, 1.0) = 0.5;

#include "res://src/weather/tree_wind.gdshaderinc"
#include "res://src/weather/leaf_rain.gdshaderinc"
uniform float wind_phase_scale : hint_range(0.0, 10.0, 0.01) = 2.0;

float wind_wave(float t, float phase) {
	return 0.5 * sin(t + phase) + 0.3 * sin(2.0 * t + 1.3 * phase) + 0.2 * sin(5.0 * t + 1.5 * phase);
}

void vertex() {
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	rest = VERTEX;
	facing_up = (MODEL_NORMAL_MATRIX*NORMAL).y;
	tree_seed = grain_hash(MODEL_MATRIX[3].xz);
	instance_tint = multimesh_tint ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	float phase = dot(world_position, vec3(1.0, 0.7, 1.3)) * wind_phase_scale;
	float sway = (1.0 - UV.y) * wind_strength * wind_wave(TIME * wind_speed, phase);
	VERTEX += tree_bend(VERTEX, MODEL_MATRIX, TIME);
	VERTEX += normalize(wind_direction * mat3(MODEL_MATRIX)) * sway;
	// FoliageGen 每张叶卡四个顶点，两个叶尖共用一次冲击，枝端 (UV.y = 1) 不动。
	vec2 card = vec2(float(VERTEX_ID / 4), tree_seed * 251.0);
	VERTEX.y += (1.0 - UV.y) * leaf_rain_offset(card, TIME);
}

void fragment() {
	vec2 tex_size = vec2(textureSize(albedo_texture, 0));
	vec2 texel = UV * tex_size;
	float mip = 0.5 * log2(max(dot(dFdx(texel), dFdx(texel)), dot(dFdy(texel), dFdy(texel))));
	vec4 tex = textureLod(albedo_texture, UV, clamp(mip, 0.0, log2(min(tex_size.x, tex_size.y)) - 3.0));

	vec3 plant_tint = albedo.rgb;
	plant_tint *= instance_tint;
	ALBEDO = plant_tint * tex.rgb;
	ALPHA = albedo.a * tex.a;
	// 远处 mip 平均后的叶缘覆盖率降低，固定裁切会在树冠中露出零星亮天空。
	// 仅在叶卡短边不足 16 像素时补偿，始终剔除全透明背景。
	float card_px = min(tex_size.x, tex_size.y) * exp2(-max(mip, 0.0));
	float distant = smoothstep(35.0, 95.0, length(VERTEX)) * (1.0 - smoothstep(4.0, 16.0, card_px));
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold * mix(1.0, 0.62, distant);
	// 每张叶片卡片一个稳定随机数（按局部位置 + 树种子），季节效果逐叶不同。
	float card_rand = fract(grain_hash(rest.xz * 9.0 + vec2(rest.y * 5.3, tree_seed * 37.0)) + 0.37 * grain_hash(rest.xy * 4.1 + vec2(tree_seed * 19.0, rest.z * 2.7)));
	if (multimesh_tint) {
		float leaf_value = mix(0.90, 1.12, card_rand);
		float leaf_hue = (card_rand - 0.5) * 0.10;
		ALBEDO *= vec3(leaf_value * (1.0 + leaf_hue), leaf_value, leaf_value * (0.90 - leaf_hue));
	}
	if (deciduous) {
		if (leaf_visible < 0.5) discard;
		// 冬季：落叶树全部落光（常绿树不进此分支）。
		if (season_winter > 0.001 && card_rand < season_winter) discard;
		// 秋季：部分叶片枯黄，另有约四成随风脱落。
		if (season_autumn > 0.001) {
			float patch = drift_noise(rest.xz * 0.85 + rest.y * 0.63 + tree_seed * 53.0) * 0.5 + 0.5;
			float yellow_k = smoothstep(0.30, 0.78, patch + 0.30 * card_rand) * season_autumn;
			vec3 dry = mix(autumn_color, autumn_color_dry, smoothstep(0.30, 0.85, card_rand));
			ALBEDO = mix(ALBEDO, dry * (0.72 + 0.55 * tex.rgb.g), yellow_k);
			float drop_k = season_autumn * 0.40;
			if (card_rand > 1.0 - drop_k) discard;
		}
	}
	float load_m = snow_cover*snow_thickness_m;
	float powder_mask = 0.0;
	if (snow_cover>0.001) {
		vec2 p = rest.xz + vec2(rest.y*0.41,rest.y*0.79)+tree_seed*71.0;
		float patch = drift_noise(p*1.27)+0.44*drift_noise(p*7.15);
		float shed = smoothstep(0.052,0.115,load_m+0.012*(tree_seed-0.5));
		if (deciduous && (shed>=1.0 || (shed>0.0 && patch*0.46+0.5<shed))) discard;
		float catchment = 0.32*facing_up+0.22*(1.0-UV.y)+patch*0.3;
		powder_mask = smoothstep(0.28,0.67,catchment+snow_cover*0.34+min(load_m,0.2))*snow_cover;
		ALBEDO = mix(ALBEDO,vec3(0.76,0.81,0.88)*(0.94+powder3(rest)),powder_mask);
	}
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	AO = COLOR.r;
	AO_LIGHT_AFFECT = ao_light_affect;
	BACKLIGHT = backlight*(1.0-powder_mask) * (1.0 - 0.65 * distant);
	ROUGHNESS = 1.0;
	SPECULAR = 0.2 * (1.0 - distant);
}
