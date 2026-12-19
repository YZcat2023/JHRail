shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_back;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D surface : hint_normal_roughness_texture, repeat_disable, filter_nearest;

uniform float edge_meters = 0.024;
varying vec3 local_m;

void vertex() {
	local_m = VERTEX * vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
}

float noise3(vec3 p) {
	return dot(sin(p + sin(p.yzx*1.31)), vec3(0.38,0.35,0.27));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float d = textureLod(scene_depth,uv,0.0).r;
	vec2 radius = abs(vec2(PROJECTION_MATRIX[0][0],PROJECTION_MATRIX[1][1])) * 0.5 * edge_meters * FRAGCOORD.w;
	float pixels = radius.y * VIEWPORT_SIZE.y;
	vec3 footprint = fwidth(local_m);
	if (pixels < 0.12 || d <= 0.0 || abs(d-FRAGCOORD.z) > max(d*0.0005,0.000001)) { discard; }
	vec3 n = normalize(textureLod(surface,uv,0.0).xyz*2.0-1.0);
	vec3 bend = vec3(0.0);
	float edge = 0.0;
	for (int i=0;i<4;i++) {
		vec2 dir = i<2 ? vec2(1,0) : vec2(0,1);
		if (i==1 || i==3) { dir = -dir; }
		float arc = 0.0;
		vec3 target = vec3(dir,0.0);
		for (int j=1;j<=4;j++) {
			float u = float(j)*0.25;
			vec2 q = uv + dir * max(radius*u,1.0/VIEWPORT_SIZE);
			float z = textureLod(scene_depth,q,0.0).r;
			vec3 other = textureLod(surface,q,0.0).xyz*2.0-1.0;
			float gap = (d-z)/max(d,0.000001);
			float rim = smoothstep(0.02,0.09,gap);
			float crease = smoothstep(0.5,1.3,length(n-other))*(1.0-smoothstep(0.02,0.09,abs(gap)));
			float w = max(rim,crease);
			arc += w*0.25;
			target = mix(target,mix(other,vec3(dir,0.0),rim),w);
		}
		bend += target*sin(arc*0.7854);
		edge = max(edge,arc);
	}
	if (edge <= 0.0) { discard; }
	float fine = 1.0-smoothstep(0.001,0.005,length(footprint));
	float chips = smoothstep(0.18,0.76,noise3(local_m*210.0)+fine*0.48*noise3(local_m*925.0));
	vec3 tangent = bend-n*dot(n,bend);
	vec3 bevel = normalize(n+tangent*(0.8-chips*1.12)+cross(n,tangent)*chips*0.24);
	vec3 light_dir = mat3(VIEW_MATRIX)*normalize(vec3(0.45,0.84,0.29));
	float delta = dot(bevel-n,light_dir);
	vec3 base = textureLod(scene_color,uv,0.0).rgb;
	ALBEDO = base*clamp(1.0+0.56*delta,0.76,1.22);
	ALPHA = smoothstep(0.12,1.0,pixels);
}
