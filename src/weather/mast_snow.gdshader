shader_type spatial;
render_mode cull_disabled;
#include "res://src/weather/snow_grain.gdshaderinc"
uniform bool mast = false;
uniform bool band = false;
uniform float snow_cover = 0.0;
uniform float snow_thickness_m = 0.13;
varying float up;
varying vec3 rest;
void vertex() {
	rest = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	mat3 basis = mat3(MODEL_MATRIX);
	vec3 n = normalize(transpose(inverse(basis))*NORMAL);
	up = n.y;
	float radius = length(basis[0]);
	float limit = mast ? 0.065 : (band ? 0.016 : 0.72*radius);
	float h = min(limit,snow_thickness_m*0.65)*snow_cover;
	float catchment = smoothstep(0.18,0.95,up);
	VERTEX += inverse(basis)*vec3(0.0,h*catchment,0.0);
}
void fragment() {
	if (up < 0.26 || snow_cover < 0.035) discard;
	ALBEDO = vec3(0.78,0.83,0.91)*(0.94+powder3(rest));
	ROUGHNESS = 0.88;
}
