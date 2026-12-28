shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
// 车漆专用。零件静止变换逐网格写入，挂车过弯、解挂不跟着车头滑纹。
#include "res://src/weather/rain_beads.gdshaderinc"
uniform mat4 part_to_car = mat4(1.0);
uniform float wet_amount : hint_range(0.0, 1.0) = 0.0;
uniform float standing_water : hint_range(0.0, 1.0) = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float noise_seed = 3.17;
uniform vec3 vehicle_origin = vec3(0.0);
uniform vec3 vehicle_right = vec3(1.0, 0.0, 0.0);
uniform vec3 vehicle_up = vec3(0.0, 1.0, 0.0);
uniform vec3 vehicle_fwd = vec3(0.0, 0.0, 1.0);
uniform float vehicle_speed_signed = 0.0;
// x = 当前网格在车体局部坐标系中的最低 y，y = 最高 y。
uniform vec4 flow_bounds = vec4(0.0, 4.4, 0.0, 0.0);
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;

varying vec3 v_pos;
varying vec3 v_norm;
varying mat3 car_view;

void vertex() {
	v_pos = (part_to_car * vec4(VERTEX,1.)).xyz;
	mat3 inv_part = inverse(mat3(part_to_car));
	v_norm = normalize(transpose(inv_part)*NORMAL);
	car_view = mat3(MODELVIEW_MATRIX)*inv_part;
}

void fragment() {
	vec3 n = normalize(v_norm);
	// 主轴投影避免随曲面法线旋转坐标而拉出长条。
	bool top = n.y > .75;
	bool side = abs(n.x)>abs(n.z);
	vec2 p = top ? v_pos.xz : (side ? v_pos.zy : v_pos.xy);
	vec2 sx=dFdx(p), sy=dFdy(p);
	float pixel = max(length(sx),length(sy));
	float area = abs(sx.x*sy.y-sx.y*sy.x);
	float world_area = length(cross(dFdx(VERTEX),dFdy(VERTEX)));
	float dist = length(VERTEX);
	float snow_gate = 1.-smoothstep(.03,.16,snow_cover);
	float gain = smoothstep(.01,.41,wet_amount)*snow_gate*smoothstep(-.30,.02,n.y)*(1.-smoothstep(4.,7.,dist));
	if (gain <= .005 || area<.59*world_area || area<.10*pixel*pixel) discard;
	float rain = clamp(rain_amount,0.,1.);
	float detail = 1.-smoothstep(1.6,4.6,dist);
	float side_patch = sign(side ? n.x : n.z)*noise_seed;
	p.x += side_patch;
	vec4 drop = vec4(0.);
	if (dist < 7.) {
		float drag = side && !top ? clamp(vehicle_speed_signed/28.,-1.,1.) : 0.;
		drop = bead_field(p, time_s, (.23+.74*rain), drag, pixel, detail);
		drop.xw *= 1.-smoothstep(3.,7.,dist);
	}
	float film = drop.w;
	if (!top && v_pos.y>=flow_bounds.x && v_pos.y<=flow_bounds.y) {
		vec4 flow = flow_layer(p,time_s,rain,pixel);
		film = max(film,flow.w);
		if (flow.x > drop.x) drop.xyz=flow.xyz;
	}
	float mask = max(drop.x,.46*film)*gain;
	if (mask < .009) discard;
	vec3 axis = side && !top ? vec3(0.,0.,1.) : vec3(1.,0.,0.);
	vec3 up = top ? vec3(0.,0.,1.) : vec3(0.,1.,0.);
	vec2 slope = drop.yz*smoothstep(.0,.55,drop.x);
	vec3 bend = axis*slope.x+up*slope.y;
	vec3 normal_view = normalize(car_view*(n + (bend-n*dot(bend,n))*1.22));
	vec2 delta = (normal_view.xy-NORMAL.xy)*vec2(-.012,.022);
	NORMAL = normal_view;
	vec3 bg = textureLod(screen_tex, SCREEN_UV,0.).rgb;
	vec3 lens = textureLod(screen_tex, SCREEN_UV+delta,0.).rgb;
	ALBEDO = vec3(0.);
	EMISSION = bead_transmission(bg,lens,slope)*(1.-.24*film);
	ROUGHNESS = mix(.19,.063,drop.x);
	SPECULAR = .58;
	ALPHA = mask*.79;
}
