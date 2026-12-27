shader_type spatial;
render_mode cull_disabled;
#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/drift.gdshaderinc"

uniform float snow_cover = 0.0;
uniform float snow_thickness_m = 0.13;
uniform vec2 wind_dir = vec2(1.0, 0.0);
varying vec3 snow_position;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (snow_cover < 0.035) {
		VERTEX = vec3(0.0);
	} else {
		vec2 p = world.xz + world.y * vec2(0.37, -0.58);
		float roll = drift_noise(p*2.2 + wind_dir) * 0.17 + drift_noise(p*8.3) * 0.07;
		float mass = snow_cover * snow_thickness_m;
		if (UV.y > 0.5) {
			// A continuous sheath follows the real wire centre, even on steep turns.
			vec3 scale = vec3(length(MODEL_MATRIX[0].xyz),1.0,1.0);
			vec3 n = normalize(NORMAL * scale);
			float depth = (1.0 - exp(-mass * 12.0)) * UV.x * (1.0 + roll);
			float radius = 0.0046 + 0.0105 * depth;
			VERTEX += n * radius / scale;
			VERTEX.y += depth * (0.0055 + n.y * 0.0035);
		} else {
			float half_width = 0.5 * length(MODEL_MATRIX[2].xyz);
			float cap = half_width * 1.28;
			float bank = cap * (1.0 - exp(-mass / cap));
			float bias = dot(wind_dir,normalize(MODEL_MATRIX[2].xz)) * VERTEX.z * 0.25;
			VERTEX.y += bank * UV.x * (1.0 + roll + bias);
		}
	}
	snow_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	if (snow_cover < 0.035) discard;
	vec3 face = normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	NORMAL = face.z < 0.0 ? -face : face;
	float grain = powder3(snow_position);
	ALBEDO = vec3(0.78,0.83,0.91)*(0.94+grain);
	ROUGHNESS = 0.88;
	SPECULAR = 0.25;
}
