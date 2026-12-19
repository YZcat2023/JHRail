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

// Width on the foreground plane. Only normals and depth are sampled off-centre.
uniform float edge_meters : hint_range(0.0, 0.05) = 0.035;

void fragment() {
	vec2 uv = SCREEN_UV;
	float d = textureLod(scene_depth, uv, 0.0).r;
	if (d <= 0.0 || edge_meters <= 0.0) { discard; }
	vec4 h = INV_PROJECTION_MATRIX * vec4(uv*2.0-1.0,d,1.0);
	vec3 pos = h.xyz / h.w;
	vec3 n = normalize(textureLod(surface,uv,0.0).xyz*2.0-1.0);
	vec2 radius = 0.5 * abs(vec2(PROJECTION_MATRIX[0][0],PROJECTION_MATRIX[1][1])) * h.w * min(edge_meters,0.05);
	float pixels = radius.y * VIEWPORT_SIZE.y;
	if (pixels < 0.12) { discard; }
	vec3 bend = vec3(0.0);
	float edge = 0.0;
	for (int i=0; i<4; i++) {
		vec2 dir = i<2 ? vec2(1,0) : vec2(0,1);
		if (i==1 || i==3) { dir = -dir; }
		vec2 q = uv + dir * max(radius,1.0/VIEWPORT_SIZE);
		float z = textureLod(scene_depth,q,0.0).r;
		vec3 other = textureLod(surface,q,0.0).xyz*2.0-1.0;
		float gap = (d-z)/max(d,0.000001);
		float rim = smoothstep(0.02,0.09,gap);
		float crease = smoothstep(0.48,1.15,length(n-other))*(1.0-smoothstep(0.02,0.09,abs(gap)));
		float weight = max(rim,crease);
		bend += mix(other,vec3(dir,0.0),rim)*weight;
		edge = max(edge,weight);
	}
	if (edge <= 0.0) { discard; }
	vec3 world = (INV_VIEW_MATRIX*vec4(pos,1.0)).xyz;
	vec3 cell = world * 19.0;
	float chips = smoothstep(0.43,0.82,grain(floor(cell))) * smoothstep(0.65,2.4,pixels);
	vec3 tangent = bend - n*dot(n,bend);
	vec3 bevel = normalize(n + tangent*(0.36-0.64*chips) + cross(n,tangent)*chips*0.32);
	// Re-light the existing pixel by the normal delta, preserving its own colour.
	vec3 light_dir = mat3(VIEW_MATRIX)*normalize(vec3(0.45,0.84,0.29));
	float delta = dot(bevel-n,light_dir);
	float facing = dot(bevel-n,normalize(-pos));
	vec3 base = textureLod(scene_color,uv,0.0).rgb;
	ALBEDO = base * clamp(1.0 + 0.58*delta + 0.32*facing,0.72,1.24);
	ALPHA = edge * smoothstep(0.12,1.1,pixels);
}
