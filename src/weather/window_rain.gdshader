shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://src/weather/rain_beads.gdshaderinc"
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float along_z = 0.0;
uniform float rain = 0.0;
uniform float train_speed = 0.0;
uniform float time_s = 0.0;
uniform float wiper_enabled = 0.0;
uniform float wipe_active = 0.0;
uniform float wipe_lo = -0.96;
uniform float wipe_hi = 0.96;
uniform float wipe_edge = 0.0;
uniform float wipe_strength = 0.97;
uniform float since_wipe = 2.0;
uniform vec2 pivot_uv = vec2(0.5, 1.1);
uniform vec2 pane_size = vec2(1.2, 0.8);

varying vec3 across;
varying vec3 vertical;

void vertex() {
	across = normalize(MODELVIEW_MATRIX[0].xyz);
	vertical = normalize(MODELVIEW_MATRIX[1].xyz);
}

void fragment() {
	float inten = clamp(rain, 0.,1.);
	vec2 p = UV * pane_size;
	float pixel = max(length(dFdx(p)),length(dFdy(p)));
	float dist = length(VERTEX);
	float detail = 1.-smoothstep(1.8,4.8,dist);
	float fade = 1.-smoothstep(5.,12.,dist);
	if (inten < .01 || fade <= .001) discard;
	float shear = clamp(train_speed/26.,-1.,1.)*along_z;
	vec4 drop = bead_field(p,time_s,.22+inten*.70,shear,pixel,detail);
	vec4 run = flow_layer(p,time_s,inten,pixel);
	float film = max(run.w,drop.w);
	if (run.x > drop.x) drop = run;

	float clear_k = 1.0;
	float blade = 0.0;
	float ang = 0.0;
	vec2 rel = (UV - pivot_uv) * pane_size;
	float rad = length(rel);
	if (rad > 0.0001) {
		ang = atan(rel.x, -rel.y); // 0 = 雨刷轴心向下；正角偏向窗面右侧
	}
	if (wiper_enabled > 0.5) {
		float soft = 0.045;
		float inside = smoothstep(wipe_lo - soft, wipe_lo + soft, ang) * (1.0 - smoothstep(wipe_hi - soft, wipe_hi + soft, ang));
		float regrow = smoothstep(1.0, 4.5, since_wipe);
		clear_k = 1.0 - inside * wipe_strength * (1.0 - regrow);
		if (wipe_active > 0.5) {
			float reach = max(pane_size.x, pane_size.y) * 1.25;
			blade = (1.0 - smoothstep(0.0, 0.042, abs(ang - wipe_edge))) * smoothstep(0.025, 0.075, rad) * (1.0 - smoothstep(reach * 0.78, reach, rad));
		}
	}

	float water = max(drop.x,.38*film)*clear_k*fade*min(1.,inten*1.5);
	if (water < .006 && blade < .02) discard;
	vec2 slope = drop.yz*smoothstep(.0,.42,drop.x);
	vec3 bend = across*slope.x + vertical*slope.y;
	vec2 uv = SCREEN_UV - vec2(bend.x,-bend.y)*vec2(.041,.068)*(.25+.75*detail);
	vec3 bg = textureLod(screen_tex,SCREEN_UV,0.).rgb;
	vec3 lens = bead_transmission(bg,textureLod(screen_tex,uv,0.).rgb,slope);
	ALBEDO = vec3(0.);
	EMISSION = mix(lens*(1.-.12*film),vec3(.013),blade);
	NORMAL = normalize(NORMAL + bend*1.14);
	ROUGHNESS = mix(.17,.07,drop.x);
	SPECULAR = .56;
	ALPHA = clamp(water*.90+blade*.58,0.,.94);
}
