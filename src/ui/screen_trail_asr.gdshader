shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;

// No depth hint: the Mobile renderer need not resolve depth for this material.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D asr_velocity : filter_nearest, repeat_disable, hint_default_black;
uniform sampler2D train_mask : filter_nearest, repeat_disable, hint_default_black;
uniform bool follow_train;
uniform vec2 pixel_size;

bool train_pixel(vec2 uv) {
	return follow_train && abs(texture(train_mask,uv).r - 1.0/255.0) < 0.5/255.0;
}
uniform float motion_gain;
uniform float min_shift_px;
uniform float max_shift_px;

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}

void fragment() {
	if (train_pixel(SCREEN_UV)) discard;
	// ASR stores previous UV minus current UV, without temporal jitter.
	vec2 px = -texture(asr_velocity, SCREEN_UV).rg * motion_gain / pixel_size;
	float speed = length(px);
	if (speed < min_shift_px) discard;
	vec2 dir = px / speed;
	vec2 shift = dir * min(speed, max_shift_px) * pixel_size;
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	vec3 sum = texture(screen_tex, SCREEN_UV).rgb;
	float weight = 1.0;
	for (int i = 1; i < 5; i++) {
		float u = (float(i) + jitter) / 5.0;
		vec2 p = SCREEN_UV + shift * u;
		if (train_pixel(p)) break;
		vec2 other = -texture(asr_velocity, p).rg * motion_gain / pixel_size;
		if (dot(other, dir) <= max(min_shift_px, 0.1 * speed)) break;
		float w = 1.0 - u * 0.8;
		sum += texture(screen_tex, p).rgb * w;
		weight += w;
	}
	ALBEDO = sum / weight;
	ALPHA = 1.0;
}
