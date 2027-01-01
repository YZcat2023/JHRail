shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_back;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform bool saloon_lit = false;
varying float outward;

void vertex() {
	outward = step(0.0, dot(VERTEX.xz, NORMAL.xz));
}

void fragment() {
	// Fragment VERTEX is view-space. Use the actual pane, not the coach pivot.
	float d = length(VERTEX);
	float haze = 1.0 - exp(-0.19 * max(d - 0.65, 0.0));
	vec2 source_size = vec2(textureSize(scene, 0));
	float scale = clamp(log2(source_size.y / 720.0), 0.0, 1.5);
	float lit = saloon_lit ? outward : 0.0;
	// A single mip lookup tracks the subpixel jitter of a scaled viewport.
	// Use a symmetric footprint in source pixels, shrinking to zero up close.
	float lod = (2.75 + scale + 0.4 * lit) * haze;
	vec2 step_uv = (exp2(lod) - 1.0) * 0.8 / source_size;
	vec2 dx = vec2(step_uv.x, 0.0);
	vec2 dy = vec2(0.0, step_uv.y);
	vec3 transmitted = 0.25 * (
		textureLod(scene, SCREEN_UV + dx, lod).rgb +
		textureLod(scene, SCREEN_UV - dx, lod).rgb +
		textureLod(scene, SCREEN_UV + dy, lod).rgb +
		textureLod(scene, SCREEN_UV - dy, lod).rgb);
	if (lit > 0.5) {
		vec3 spread = textureLod(scene, SCREEN_UV, lod + 1.8).rgb;
		float bright = smoothstep(0.06, 0.85, dot(spread, vec3(0.213, 0.715, 0.072)));
		transmitted += spread * (0.4 * bright * haze);
	}
	ALBEDO = transmitted;
	ALPHA = (0.81 + 0.14 * lit) * sqrt(haze);
}
