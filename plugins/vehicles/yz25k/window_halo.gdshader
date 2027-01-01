shader_type spatial;
render_mode blend_add, ambient_light_disabled, specular_disabled, depth_draw_never, cull_back, fog_disabled;

#include "window_light.gdshaderinc"

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;

void vertex() {
	// Only expand the outer ring of the optical pass, never a divider.
	float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float radius = 0.42 * (1.0 - exp(-0.057 * max(d - 1.0, 0.0)));
	if (UV.x < 0.01) {
		VERTEX -= TANGENT * radius * UV2.x;
	}
	VERTEX += NORMAL * 0.002;
}

void fragment() {
	// Sample actual incident colour, not a constant luminous outline. Sample
	// two scales to soften the falloff even where the window is nearly edge-on.
	float haze = 1.0 - exp(-0.115 * max(length(VERTEX) - 0.8, 0.0));
	float lod = 2.7 + haze + clamp(log2(float(textureSize(scene, 0).y) / 720.0), 0.0, 1.5);
	vec3 glow = mix(textureLod(scene, SCREEN_UV, lod).rgb,
	                textureLod(scene, SCREEN_UV, lod + 1.2).rgb, 0.45);
	EMISSION = glow;
	ALPHA = 0.55 * smoothstep(0.0, 0.82, UV.x) * haze * ambient_contrast;
}

void light() {
	ALPHA *= window_contrast(NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION);
}
