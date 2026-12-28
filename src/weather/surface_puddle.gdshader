shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
// 硬质表面的湿膜与浅水。坡面只留湿膜，积雪盖住时退出。
#include "res://src/weather/puddle_field.gdshaderinc"
#include "res://src/weather/rain_beads.gdshaderinc"
uniform bool smooth_beads = false;
uniform bool mobile_shell = false;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;

uniform float wet_amount : hint_range(0.0, 1.0) = 0.0;
uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 3.17;
uniform bool road_surface = false;
uniform bool porous_ground = false;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 local_m;
varying vec3 face;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_NORMAL_MATRIX * NORMAL).xyz);
	local_m = VERTEX * vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	face = NORMAL;
}

void fragment() {
	vec2 surface = abs(face.y)>.72 ? local_m.xz : (abs(face.x)>abs(face.z) ? local_m.zy : local_m.xy);
	vec2 sx = dFdx(surface), sy = dFdy(surface);
	float footprint = max(length(sx),length(sy));
	float area = abs(sx.x*sy.y-sx.y*sy.x);
	float world_area = length(cross(dFdx(VERTEX),dFdy(VERTEX)));
	bool resolved = area>.70*world_area && area>.13*footprint*footprint;
	float dist = length(VERTEX);
	float snow_gate = 1.0 - smoothstep(0.03, 0.16, snow_cover);
	if (max(max(wet_amount, standing_water), rain_film(rain_amount)) <= 0.002 || snow_gate <= 0.001) {
		discard;
	}
	float up = clamp(v_world_normal.y, 0.0, 1.0);
	// 朝上表面湿膜（垂直墙面由基础材质的既有打湿逻辑处理）
	float sheen = smoothstep(0.18, 0.62, up) * wet_amount * snow_gate;

	// 同一湿膜 pass 内按局部米制覆盖。移动物体不能套用静止世界坐标的水洼。
	vec4 beads = vec4(0.);
	if (resolved && smooth_beads && dist < 7. && v_world_normal.y > -.22 && wet_amount>.01) {
		beads = bead_field(surface,time_s,.2+.64*rain_amount,0.,footprint,1.-smoothstep(1.6,4.,dist));
		if (up < .7) {
			vec4 run = flow_layer(surface,time_s,rain_amount,footprint);
			if (run.x>beads.x) beads.xyz=run.xyz;
			beads.w=max(beads.w,run.w);
		}
		beads.x = max(beads.x,.3*beads.w)*smoothstep(.0,.55,wet_amount)*snow_gate*(1.-smoothstep(3.,7.,dist));
	}
	if (up < .18 && beads.x < .01) discard;
	vec2 p = mobile_shell ? local_m.xz : v_world_pos.xz;
	float field = mobile_shell ? 0.0 : basin_field(p, noise_seed, road_surface ? 0.34 : 0.52);
	float d = field - fill_line(standing_water) + (road_surface ? 0.045 : -0.045);
	float aa = clamp(footprint*0.68, 0.001, 0.05);
	// 水膜只留在可承雨的平面；曲面保留本体高光和挂珠，碎石不变镜子。
	float bend_rate = length(fwidth(v_world_normal))/max(.00001,length(fwidth(v_world_pos)));
	float flat_k = smoothstep(0.996, 0.9998, up)*(1.-smoothstep(.025,.13,bend_rate));
	float level_k = 1.-smoothstep(.0001,.001, fwidth(v_world_pos.y)/max(.00001,length(fwidth(p))));
	float dist_fade = 1.0 - smoothstep(70.0, 150.0, distance(v_world_pos, CAMERA_POSITION_WORLD));
	float puddle = smoothstep(-aa, aa + 0.006, d) * flat_k * level_k * snow_gate * dist_fade * smoothstep(0.0, 0.05, standing_water);

	float break_n = mobile_shell ? 0.5 : 0.5 + 0.5 * fbm2((p + 7.3) * 1.7);
	float sheen_a = sheen * mix(0.10, 0.24, break_n) * (1.0 - smoothstep(0.55, 0.85, field));
	float film = porous_ground ? 0. : rain_film(rain_amount) * flat_k * snow_gate * dist_fade;
	float water = max(puddle,film);
	float alpha = max(water, sheen_a);
	if (alpha < 0.01 && beads.x < 0.01) {
		discard;
	}

	// 水洼按水平水面打光；湿膜保持模型法线
	if (water > 0.02) {
		vec3 wn = pool_normal(v_world_pos, time_s, rain_amount, max(puddle,.48*film), dist);
		NORMAL = mat3(VIEW_MATRIX) * normalize(wn+(v_world_normal-vec3(0.,1.,0.))*(1.-level_k));
	}

	vec3 sheen_col = vec3(0.030, 0.038, 0.043);
	vec3 water_col = vec3(0.030, 0.042, 0.048);
	// 物体上的浅水洼也透出本体材质：近处低不透明度，掠射角用菲涅耳增强反光；湿膜保持轻薄。
	float up_w = clamp(dot(NORMAL,VIEW),0.,1.);
	float fres = pow(1.0 - up_w, 4.0);
	float depth_k = max(.63*film,smoothstep(0.0, 0.045, d));
	float water_alpha = shallow_alpha(0.,depth_k,fres,water);
	ALBEDO = mix(sheen_col, water_col, water);
	ROUGHNESS = mix(0.20, mix(.085,.038,depth_k), water);
	SPECULAR = mix(0.50, 0.62, water);
	ALPHA = max(water_alpha, sheen_a);
	if (beads.x > .01) {
		vec2 slope = beads.yz*smoothstep(.18,.63,beads.x);
		vec2 bend = vec2(dot(sx,slope), -dot(sy,slope))/max(footprint,.00001);
		vec3 bg = textureLod(screen_tex, SCREEN_UV,0.).rgb;
		vec3 lens = textureLod(screen_tex, SCREEN_UV+vec2(-.016,.027)*bend,0.).rgb;
		NORMAL = normalize(NORMAL+vec3(bend,0.)*beads.x);
		EMISSION = bead_transmission(bg,lens,slope)*(1.-.23*beads.w);
		ALBEDO = vec3(0.);
		ROUGHNESS = .079;
		ALPHA = max(ALPHA,.76*beads.x);
	}
}
