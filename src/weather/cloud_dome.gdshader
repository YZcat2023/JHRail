shader_type sky;

uniform sampler2D cloud_map : filter_linear, repeat_enable;
uniform vec3 zenith : source_color;
uniform vec3 horizon : source_color;
uniform vec3 ground : source_color;
uniform vec3 lit : source_color;
uniform vec3 shade : source_color;
uniform vec3 sun_dir;
uniform float sunlight;
uniform bool cloudy;
uniform bool twilight;

void sky() {
	vec3 d = EYEDIR;
	float up = clamp(d.y, 0.0, 1.0);
	vec3 sample_data = vec3(0.0);
	if ((cloudy || twilight) && d.y >= -0.004) {
		// 只在方位角方向重复，避免地平线和天顶互相串色。
		vec2 uv = vec2(atan(d.z, d.x + 0.000001) / TAU + 0.5,
				(asin(up) * (2.0 / PI) * 287.0 + 0.5) / 288.0);
		sample_data = textureLod(cloud_map, uv, 0.0).rgb;
	}
	if (twilight) {
		vec3 below = mix(ground, vec3(0.0024), smoothstep(0.0, 0.16, -d.y));
		COLOR = mix(below, sample_data, smoothstep(-0.004, 0.006, d.y));
	} else {
		vec3 col = mix(horizon, zenith, sqrt(sqrt(up)));
		if (d.y < 0.0) {
			col = mix(horizon, ground * 0.30, min(-d.y * 2.0, 1.0));
		} else {
			float facing = max(0.0, dot(d, sun_dir));
			float glow = facing * facing;
			glow *= glow;
			glow *= glow;
			glow *= glow;
			glow *= glow;
			float disk = smoothstep(0.99993, 0.999985, facing);
			col += vec3(1.0, 0.869, 0.604) * sunlight * (0.05 * glow + 0.15 * glow * glow * glow + 4.0 * disk);
			col = mix(col, shade, sample_data.r) + (lit - shade) * sample_data.g;
		}
		COLOR = col;
	}
}
