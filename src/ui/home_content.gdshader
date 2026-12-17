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
	if (group_warp > 0.5) {
		vec2 center = rect_size * 0.5;
		vec2 q = VERTEX - center;
		vec2 g = tile_origin + center - group_center + q;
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
		vec2 center = rect_size * 0.5;
		vec2 p = VERTEX - center;
		float cy = cos(yaw);
		float sy = sin(yaw);
		float cp = cos(pitch);
		float sp = sin(pitch);
		vec3 v = vec3(p.x * cy, p.y, -p.x * sy);
		vec3 v2 = vec3(v.x, v.y * cp - v.z * sp, v.y * sp + v.z * cp);
		float w = perspective_dist / max(perspective_dist - v2.z, 1.0);
		VERTEX = center + v2.xy * w * fit;
	}
}

void fragment() {
	COLOR = texture(TEXTURE, UV) * COLOR;
}
