shader_type spatial;
render_mode cull_back;

varying vec2 floor_pos;
uniform vec3 lengths = vec3(0.0);
uniform float bay_spacing = 18.0;
uniform sampler2D epoxy : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

void vertex() {
	floor_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

#include "res://src/ui/garage_noise.gdshaderinc"
void fragment() {
	vec2 p = floor_pos;
	float bay = clamp(round(p.x / bay_spacing), -1.0, 1.0);
	float x = abs(p.x - bay * bay_spacing);
	float z = abs(p.y);
	float aa = max(fwidth(x), 0.006);
	float grit = garage_noise(p * 21.0);
	float wear = 0.43 * garage_noise(p * 0.6) + 0.34 * garage_noise(p * 3.1) + 0.23 * grit;
	vec3 paint = vec3(0.27, 0.34, 0.36);
	// 蓝灰环氧地坪、步道及检修坑边的斜纹警示带。
	paint = mix(paint, vec3(0.035, 0.16, 0.235), 1.0 - smoothstep(3.98, 4.02, x));
	paint = mix(paint, vec3(0.64, 0.72, 0.69), 1.0 - smoothstep(0.05-aa, 0.05+aa, abs(x-4.0)));
	float stripe = smoothstep(-aa * 6.0, aa * 6.0, sin((p.y + x) * 7.5));
	vec3 warning = mix(vec3(0.019, 0.025, 0.027), vec3(0.95, 0.53, 0.045), stripe);
	paint = mix(paint, warning, 1.0 - smoothstep(0.18-aa, 0.18+aa, abs(x-1.19)));
	paint = mix(paint, vec3(0.91, 0.54, 0.055), 1.0 - smoothstep(0.045-aa, 0.045+aa, abs(x-2.54)));
	vec2 seam_dist = abs(fract(p / 3.0 + 0.5) - 0.5) * 3.0;
	float seam = min(seam_dist.x, seam_dist.y);
	float half_length = lengths[int(bay) + 1];
	float contact = (1.0 - smoothstep(0.8, 2.25, x)) * (1.0 - smoothstep(half_length - 0.9, half_length + 0.5, z)) * step(0.1, half_length);
	float edge = 1.0 - smoothstep(16.0, 23.0, abs(p.x)) * 0.48;
	// 沟边渗油，手推检修车在过道上留下两道断续磨痕。
	float oil = smoothstep(0.52, 0.75, wear + 0.12 * grit) * (1.0 - smoothstep(1.3, 3.0, x));
	float tracks = (1.0 - smoothstep(0.04, 0.16, abs(abs(x - 3.25) - 0.29))) * smoothstep(0.28, 0.67, wear);
	paint = mix(paint, vec3(0.12, 0.135, 0.135), smoothstep(0.68, 0.92, wear * 0.8 + 0.2 * grit));
	paint = mix(paint, vec3(0.028, 0.025, 0.018), oil * 0.75 + tracks * 0.45);
	ALBEDO = paint * (0.32 + wear * 0.90) * edge * (1.0 - 0.72 * contact) * mix(0.52, 1.0, smoothstep(0.0, 0.045, seam));
	float walkway = smoothstep(4.0, 4.1, x);
	vec2 concrete_uv = p * 0.215;
	vec2 grain = texture(concrete, concrete_uv).xy - 0.5;
	vec2 finish = texture(epoxy, p * vec2(0.65, 0.28)).xy - 0.5;
	ALBEDO *= mix(vec3(1.0), vec3(0.57) + texture(slab, concrete_uv).rgb * 1.2, walkway);
	NORMAL_MAP = vec3(0.5 + mix(finish * 0.30, grain * 0.72, walkway), 1.0);
	ROUGHNESS = 0.17 + wear * 0.29 + walkway * 0.16 - oil * 0.12;
	SPECULAR = 0.58;
}
