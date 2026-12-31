shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
uniform vec3 custom_sun_dir;
uniform float daylight;
const bool high_quality_sky = true;
const vec3 sun_color = vec3(1.0);
const vec3 sunset_cloud_color = vec3(1.,.48,.21);
const float sun_energy_scale = 1.4;
const vec3 moon_color = vec3(.22,.30,.48);
const float moon_glow_size = 1.;
const float moon_corona_strength = 0.;
#define custom_moon_dir (-custom_sun_dir)
float saturate(float x){return clamp(x,0.,1.);}
#include "res://addons/gnd_skydome/clouds_2d.gdshaderinc"

void vertex(){
	POSITION = vec4(VERTEX.xy,0.,1.);
}
void fragment(){
	vec3 ray = (INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.-1.,0.,1.)).xyz;
	vec3 dir = normalize(mat3(INV_VIEW_MATRIX)*ray);
	vec4 layer = clouds(dir,SCREEN_UV,daylight,1.-smoothstep(.02,.32,custom_sun_dir.y));
	ALBEDO = layer.rgb / max(layer.a,.0001);
	ALPHA = layer.a * smoothstep(-.02,.04,dir.y);
}
