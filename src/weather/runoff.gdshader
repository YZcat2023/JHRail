shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform float flow = 0.0;
uniform float clock_s = 0.0;
uniform vec2 near_range = vec2(12.0, 20.0);
varying vec3 relative_pos;
varying vec3 local_m;
varying vec3 world_n;

void vertex() {
	// 局部米制坐标：车身运动时水路跟车走，不沿世界坐标滑动。
	local_m = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	relative_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	world_n = MODEL_NORMAL_MATRIX * NORMAL;
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	// 远处三角形在光栅化前裁掉；给跨过边界的三角形保留过渡带。
	if (flow <= 0.001 || length(relative_pos) > near_range.y + 22.0) {
		POSITION.z = -abs(POSITION.w);
	}
}

vec3 random_lane(float id) {
	vec3 p = fract(vec3(id) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}

void fragment() {
	float dist = length(relative_pos);
	vec3 n = normalize(world_n);
	if (dist >= near_range.y || n.y < -0.05 || n.y > 0.994 || flow <= 0.001) { discard; }
	float gain = sqrt(flow) * (1.0 - smoothstep(near_range.x, near_range.y, dist));
	gain *= smoothstep(-0.05, 0.06, n.y) * (1.0 - smoothstep(0.94, 0.994, n.y));
	// 两个水平方向投影混合，坡面沿重力下降；每条水路的曲折固定，水珠独立运动。
	float u = dot(local_m.xz, vec2(0.873, 0.719)) * 8.0;
	float y = local_m.y;
	vec3 r = random_lane(floor(u) + 47.0);
	float bend = 0.048*sin(y*9.0 + r.x*41.0) + 0.019*sin(y*27.0 + r.y*24.0);
	float x = fract(u) - (0.21 + 0.58*r.x) - bend;
	float phase = fract(y*(0.74 + r.x) + clock_s*(0.27 + 0.65*r.y) + r.z);
	float head = 1.0 - smoothstep(0.0, 0.045, abs(phase - 0.06));
	float trail = smoothstep(0.03, 0.065, phase) * (1.0 - smoothstep(0.07, 0.29 + 0.51*r.y, phase));
	// 1 个 u 格约 0.125 m：宽度收细到毫米级细流（水头略粗也不到 1 cm 全宽）。
	float width = 0.006 + 0.010*r.y + 0.011*head + 0.004*trail;
	float aa = clamp(fwidth(u)*0.55, 0.003, 0.25);
	float mask = (1.0 - smoothstep(width-aa, width+aa, abs(x))) * min(1.0, width/aa);
	mask *= smoothstep(r.z*0.65, r.z*0.65 + 0.35, gain) * (0.10 + 0.34*trail + 0.22*head);
	if (mask < 0.008) { discard; }
	vec3 tangent = normalize(cross(n, vec3(0.0,1.0,0.0)));
	float edge = clamp(x/width, -1.0, 1.0);
	NORMAL = mat3(VIEW_MATRIX) * normalize(n + tangent*edge*0.60 + cross(n,tangent)*head*0.24);
	float glint = smoothstep(0.08, 0.80, edge);
	// 流水本质是透明水膜：不用深色底和白色底，尽量靠透明度和镜面环境反光显形。
	ALBEDO = mix(vec3(0.16,0.21,0.26), vec3(0.42,0.50,0.57), 0.35 + 0.45*glint);
	SPECULAR = 0.92;
	ROUGHNESS = 0.055;
	ALPHA = mask * 0.62;
}
