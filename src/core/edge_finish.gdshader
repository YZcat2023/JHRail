shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, depth_test_disabled, cull_disabled;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D surface : hint_normal_roughness_texture, repeat_disable, filter_nearest;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float grain(vec3 p) {
	p = fract(p * vec3(0.1031,0.11369,0.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float d = textureLod(scene_depth, uv, 0.0).r;
	vec4 h = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, d, 1.0);
	if (d <= 0.0 || h.w <= 0.0) { discard; }
	vec3 view_pos = h.xyz / h.w;
	float fade = 1.0 - smoothstep(12.0, 48.0, -view_pos.z);
	if (fade <= 0.0) { discard; }
	vec4 nr = textureLod(surface, uv, 0.0);
	vec3 n = nr.xyz * 2.0 - 1.0;
	float rough = (nr.a > 0.5 ? 1.0 - nr.a : nr.a) * (127.0 / 60.0);
	vec2 step_uv = 1.0 / VIEWPORT_SIZE;
	float strongest = 0.0;
	vec2 offset = vec2(0.0);
	for (int i=0; i<4; i++) {
		vec2 dir = i < 2 ? vec2(1,0) : vec2(0,1);
		if (i == 1 || i == 3) { dir = -dir; }
		vec2 delta = dir * step_uv;
		vec3 other = textureLod(surface, uv + delta, 0.0).xyz * 2.0 - 1.0;
		float edge = smoothstep(0.42, 1.35, length(n - other));
		if (edge > strongest) {
			strongest = edge;
			offset = delta;
		}
	}
	if (strongest <= 0.0) { discard; }
	vec3 world = (INV_VIEW_MATRIX * vec4(view_pos, 1.0)).xyz;
	float noise = grain(floor(world * 9.0));
	float chip = smoothstep(0.86, 1.0, noise) * grain(floor(world * 28.0));
	float strength = fade * strongest * mix(0.14, 1.0, smoothstep(0.25, 0.95, rough));
	float depth2 = textureLod(scene_depth, uv + offset, 0.0).r;
	// Reverse Z: only eat into the foreground at a silhouette.
	float gap = smoothstep(0.002, 0.04, abs(d - depth2) / max(d, 0.000001));
	if (depth2 > d) { strength *= 1.0 - gap; }
	vec3 base = textureLod(scene_color, uv, 0.0).rgb;
	vec3 adjacent = textureLod(scene_color, uv + offset, 0.0).rgb;
	float blend = mix(0.22 + noise * 0.17, 0.035 + chip * 0.56, gap);
	ALBEDO = mix(base, adjacent, blend) * (1.0 + (0.055 - chip * 0.17) * (1.0 - gap));
	ALPHA = strength;
}
