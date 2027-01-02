shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_disabled, diffuse_lambert, specular_disabled;

uniform sampler2D paint_mask : source_color, repeat_disable, filter_linear_mipmap;
instance uniform float mark_seed = 0.0;
varying vec2 mark_uv;

void vertex() {
	mark_uv = UV;
}

void fragment() {
	vec2 drift = vec2(sin(mark_seed * 4.7), cos(mark_seed * 7.1)) * 0.0015;
	vec4 ink = texture(paint_mask, mark_uv);
	float core = ink.a * max(ink.r, max(ink.g, ink.b));
	float nearby = 0.0;
	nearby = max(nearby, texture(paint_mask, mark_uv + vec2(0.008, 0.0) + drift).a);
	nearby = max(nearby, texture(paint_mask, mark_uv - vec2(0.008, 0.0) + drift).a);
	nearby = max(nearby, texture(paint_mask, mark_uv + vec2(0.0, 0.012) + drift).a);
	nearby = max(nearby, texture(paint_mask, mark_uv - vec2(0.0, 0.012) + drift).a);
	float grain = fract(sin(dot(mark_uv * 981.31 + mark_seed, vec2(12.9898, 78.233))) * 43758.5453);
	float mist = max(0.0, nearby - core);
	float bleed = smoothstep(0.12, 0.79, mist + grain * 0.24) * (1.0 - core) * 0.22;
	float alpha = max(core, bleed);
	if (alpha < 0.015) discard;
	ALBEDO = vec3(0.86, 0.87, 0.85);
	ROUGHNESS = 0.88;
	ALPHA = alpha;
}
