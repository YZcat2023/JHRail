shader_type spatial;
render_mode ambient_light_disabled, specular_disabled, fog_disabled, depth_draw_never, cull_back;

#include "res://plugins/vehicles/yz25k/window_light.gdshaderinc"

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform bool saloon_lit = false;
uniform vec3 glass_filter = vec3(0.53, 0.61, 0.69);
varying float outward;
varying vec4 daylight;

void vertex() {
	outward = step(0.0, dot(VERTEX.xz, NORMAL.xz));
}

vec3 filtered_pane(vec2 uv, float lod, vec2 source_size) {
	// A single mip lookup tracks the subpixel jitter of a scaled viewport.
	// Use a symmetric footprint in source pixels, shrinking to zero up close.
	vec2 step_uv = (exp2(lod) - 1.0) * 0.8 / source_size;
	vec2 dx = vec2(step_uv.x, 0.0);
	vec2 dy = vec2(0.0, step_uv.y);
	return 0.25 * (
		textureLod(scene, uv + dx, lod).rgb +
		textureLod(scene, uv - dx, lod).rgb +
		textureLod(scene, uv + dy, lod).rgb +
		textureLod(scene, uv - dy, lod).rgb);
}

void fragment() {
	// Fragment VERTEX is view-space. Use the actual pane, not the coach pivot.
	float d = length(VERTEX);
	float haze = 1.0 - exp(-0.19 * max(d - 0.65, 0.0));
	vec2 source_size = vec2(textureSize(scene, 0));
	float scale = clamp(log2(source_size.y / 720.0), 0.0, 1.5);
	float lod = (2.75 + scale) * haze;
	vec3 base = filtered_pane(SCREEN_UV, lod, source_size) * glass_filter;
	float lit = saloon_lit ? outward * ambient_contrast : 0.0;
	vec3 transmitted = base;
	if (lit > 0.0) {
		lod += 0.4 * haze;
		vec3 night = filtered_pane(SCREEN_UV, lod, source_size);
		vec3 spread = textureLod(scene, SCREEN_UV, lod + 1.8).rgb * glass_filter;
		float bright = smoothstep(0.06, 0.85, dot(spread, vec3(0.213, 0.715, 0.072)));
		night += spread * (0.4 * bright * haze);
		transmitted = mix(base, night, lit);
	}
	// Only the difference from daylight should respond to exterior lights.
	// Keep the screen colour in emission so it is never lit a second time.
	daylight = vec4(base - transmitted, 0.81 * sqrt(haze));
	ALBEDO = vec3(1.0);
	EMISSION = transmitted;
	ALPHA = (0.81 + 0.14 * lit) * sqrt(haze);
}

void light() {
	float contrast = window_contrast(NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION);
	DIFFUSE_LIGHT = mix(daylight.rgb, DIFFUSE_LIGHT, contrast);
	ALPHA = mix(daylight.a, ALPHA, contrast);
}
