shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform float season_autumn = 0.0;
uniform float season_winter = 0.0;
varying flat float age;

void vertex() {
	age = fract(float(INSTANCE_ID) * 0.618034);
	if (season_winter > 0.5 || age < 0.42 * season_autumn) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec2 p = vec2(abs(UV.x), UV.y);
	float vein = min(p.x, min(abs(p.y - 0.48 * p.x), abs(p.y + 0.53 * p.x)));
	float aa = max(fwidth(UV.x) + fwidth(UV.y), 0.002);
	float ribs = abs(fract((p.y - p.x * 0.65) * 6.0) - 0.5);
	float fine = (1.0 - smoothstep(0.01, 0.07 + aa, ribs)) * (1.0 - smoothstep(0.02, 0.10, aa));
	float main = (1.0 - smoothstep(0.004, 0.012 + 0.46 * aa, vein)) * (1.0 - smoothstep(0.04, 0.18, aa));
	vec3 green = COLOR.rgb * (0.78 + 0.25 * length(p) + 0.32 * fine);
	vec3 autumn = mix(vec3(0.23,0.012,0.004), vec3(0.64,0.16,0.012), age * age);
	green = mix(green, autumn * (0.55 + COLOR.g * 1.7), season_autumn);
	ALBEDO = mix(green, vec3(0.60, 0.72, 0.18), 0.23 * main);
	ROUGHNESS = 0.61;
	SPECULAR = 0.24;
	BACKLIGHT = green * 0.32;
}
