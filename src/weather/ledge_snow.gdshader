shader_type spatial;
render_mode cull_disabled;
#include "res://src/weather/snow_grain.gdshaderinc"
uniform float snow_cover = 0.0;
uniform float snow_thickness_m = 0.13;
uniform vec2 wind_dir = vec2(1.0,0.0);
varying vec3 local;
void vertex() {
	local = VERTEX;
	vec2 wind = normalize(wind_dir+vec2(0.0001,0.0));
	vec2 p = vec2(dot(local.xz,wind),dot(local.xz,vec2(-wind.y,wind.x)));
	float drift = 1.0 + 0.10*sin(5.0*p.x+2.7*p.y)+0.055*sin(9.0*p.y-3.2*p.x)+0.028*sin(23.0*p.x+12.0*p.y);
	float depth = snow_cover*snow_thickness_m*UV.x*drift;
	VERTEX.y += depth * (1.0-exp(-1.65*UV.y/max(depth,0.001))) * smoothstep(0.0,0.018,UV.y);
}
void fragment() {
	if (snow_cover < 0.035) discard;
	vec3 n = normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	NORMAL = normalize(mix(n.z < 0.0 ? -n : n, NORMAL, 0.45));
	float grain = powder3(local);
	ALBEDO = vec3(0.78,0.83,0.91)*(0.94+grain);
	ROUGHNESS = 0.84-grain*0.35;
	SPECULAR = 0.28;
}
