shader_type canvas_item;
render_mode unshaded;

// 方块按钮内容层的顶点透视：与 home_glass.gdshader 的投影参数一致。
uniform vec2 rect_size = vec2(128.0, 128.0);
uniform float yaw = 0.0;
uniform float pitch = 0.0;
uniform float perspective_dist = 520.0;
uniform float fit = 1.0;
uniform float group_warp = 0.0;
uniform vec2 group_center = vec2(0.0);
uniform vec2 tile_origin = vec2(0.0);
uniform float group_yaw = 0.0;
uniform float group_pitch = 0.0;
uniform float group_dist = 1000.0;
uniform float group_fit = 1.0;

void vertex() {
	vec2 center = rect_size * 0.5;
	vec2 q = VERTEX - center;
	// 本块自身的摆动：绕圆心倾斜并按 fit 收缩，之后才并进整组平面。
	float lcy = cos(yaw);
	float lsy = sin(yaw);
	float lcp = cos(pitch);
	float lsp = sin(pitch);
	vec3 lv = vec3(q.x * lcy, q.y, -q.x * lsy);
	vec3 lv2 = vec3(lv.x, lv.y * lcp - lv.z * lsp, lv.y * lsp + lv.z * lcp);
	float lw = perspective_dist / max(perspective_dist - lv2.z, 1.0);
	vec2 q_local = lv2.xy * lw * fit;
	if (group_warp > 0.5) {
		vec2 g = tile_origin + center - group_center + q_local;
		float cy = cos(group_yaw);
		float sy = sin(group_yaw);
		float cp = cos(group_pitch);
		float sp = sin(group_pitch);
		vec3 v = vec3(g.x * cy, g.y, -g.x * sy);
		vec3 v2 = vec3(v.x, v.y * cp - v.z * sp, v.y * sp + v.z * cp);
		float w = group_dist / max(group_dist - v2.z, 1.0);
		vec2 projected = group_center + v2.xy * w * group_fit;
		VERTEX = projected - tile_origin;
	} else {
		VERTEX = center + q_local;
	}
}

void fragment() {
	COLOR = texture(TEXTURE, UV) * COLOR;
}
