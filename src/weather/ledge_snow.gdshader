shader_type spatial;
render_mode cull_disabled;
#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/drift.gdshaderinc"
uniform float snow_cover = 0.0;
uniform float snow_thickness_m = 0.13;
uniform vec2 wind_dir = vec2(1.0,0.0);
varying vec3 local;
void vertex() {
	if (UV.x > 0.0 && snow_cover >= 0.035) {
		vec2 w = normalize(wind_dir + vec2(0.0001, 0.0));
		vec2 p = vec2(dot(VERTEX.xz,w),dot(VERTEX.xz,vec2(-w.y,w.x))) + VERTEX.y*vec2(0.51,0.23);
		float drift = 1.0 + 0.22*drift_noise(p*vec2(1.4,2.8)) + 0.095*drift_noise(p*7.7);
		float depth = snow_cover * snow_thickness_m * UV.x * drift;
		// Limit height by the distance to a real free edge. A narrow handrail
		// cannot carry a roof's worth of snow. Keep a small rounded toe.
		float toe = min(0.007, depth*0.18) * (1.0 + 0.34*drift_noise(p*10.5));
		float reach = UV.y * (1.55 + 0.42*drift_noise(p*5.1));
		VERTEX.y += toe + (depth-toe) * (1.0-exp(-reach/max(depth,0.001)));
	}
	local = VERTEX;
}
void fragment() {
	if (snow_cover < 0.035) discard;
	vec3 n = normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	NORMAL = normalize(mix(n.z < 0.0 ? -n : n, NORMAL, 0.32));
	float grain = powder3(local);
	ALBEDO = vec3(0.78,0.83,0.91)*(0.94+grain);
	ROUGHNESS = 0.84-grain*0.35;
	SPECULAR = 0.28;
}
