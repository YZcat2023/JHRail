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

// Maximum lateral sampling distance in metres on the visible surface plane.
uniform float edge_meters : hint_range(0.0, 0.05) = 0.05;

void fragment() {
	vec2 uv = SCREEN_UV;
	float limit = clamp(edge_meters, 0.0, 0.05);
	if (limit <= 0.0) { discard; }
	vec2 scale = abs(vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1])) * 0.5;
	float d = textureLod(scene_depth, uv, 0.0).r;
	vec3 n = textureLod(surface, uv, 0.0).xyz * 2.0 - 1.0;
	float best = 0.0;
	vec2 across = vec2(0.0);
	float front = d;
	vec4 center_h = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, d, 1.0);
	vec2 radius = scale * limit * max(center_h.w, 0.0);
	for (int i = 0; i < 4; i++) {
		vec2 dir = i < 2 ? vec2(1,0) : vec2(0,1);
		if (i == 1 || i == 3) { dir = -dir; }
		// One texel is only a search footprint; it never sets displacement.
		vec2 step_uv = dir * max(radius, 1.0 / VIEWPORT_SIZE);
		float z = textureLod(scene_depth, uv + step_uv, 0.0).r;
		float gap = abs(z - d) / max(max(z,d), 0.000001);
		vec3 other = textureLod(surface, uv + step_uv, 0.0).xyz * 2.0 - 1.0;
		float score = max(smoothstep(0.025,0.15,gap), smoothstep(0.55,1.3,length(n-other)));
		if (score > best) {
			best = score;
			across = dir * min(max(radius, scale * limit * (INV_PROJECTION_MATRIX * vec4(0.0,0.0,z,1.0)).w), abs(step_uv));
			front = max(d,z);
		}
	}
	if (front <= 0.0 || best <= 0.0) { discard; }
	vec4 h = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, front, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(h.xyz / h.w, 1.0)).xyz;
	float wave = sin(dot(world, vec3(3.1,4.7,2.3))) * 0.32;
	float chip = smoothstep(0.72,1.0,grain(floor(world * 6.0)));
	float amount = clamp(0.5 + wave + chip * 0.45,0.1,1.0);
	vec2 shift = across * amount;
	// A nearer neighbour may be revealed over a distant background.
	// Bound the shift at the foreground depth, including sky silhouettes.
	shift = clamp(shift, -scale * limit * h.w, scale * limit * h.w);
	vec2 sample_uv = uv + shift;
	vec3 result = textureLod(scene_color, sample_uv, 0.0).rgb;
	ALBEDO = result * (1.04 - 0.15 * chip);
	ALPHA = best * 0.93 * min(1.0, length(across * VIEWPORT_SIZE));
}
