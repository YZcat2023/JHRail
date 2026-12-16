shader_type spatial;
// 雾天轮廓柔化（多次散射的屏幕空间近似）。
// Godot 原生雾（深度雾 + Forward+ 体积雾）只是单次散射的逐像素混色：物体被按透射率压灰，
// 但轮廓依然清晰。真实浓雾里多次散射会把远处物体的边缘抹开。
// 本 pass 在原生雾之后按视距做渐进散焦模糊：
//   - blur_begin 以内半径 0（近景与原图完全一致）；
//   - blur_begin..blur_end 半径递增到 max_radius_px；
//   - 采样点比中心近出 near_guard_m 以上则剔除，避免清晰前景渗进雾里产生黑边/白晕。
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled, shadows_disabled, blend_mix;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float blur_begin = 22.0;
uniform float blur_end = 76.0;
uniform float max_radius_px = 22.0;
uniform float near_guard_m = 3.0;
const int TAPS = 48;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

// 注意：INV_PROJECTION_MATRIX / SCREEN_UV 等内建量只能在 fragment() 内读取，
// 不能直接在辅助函数里引用；由 fragment() 作为参数传进来。
float view_dist(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 ndc = vec4(uv * 2.0 - 1.0, d, 1.0);
	vec4 v = inv_proj * ndc;
	v.xyz /= v.w;
	return length(v.xyz);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 base = texture(screen_tex, uv).rgb;
	mat4 inv_proj = INV_PROJECTION_MATRIX;
	float dc = view_dist(uv, inv_proj);
	float k = smoothstep(blur_begin, blur_end, dc);
	float radius = max_radius_px * k * (VIEWPORT_SIZE.y / 900.0);
	if (radius < 0.75) {
		ALBEDO = base;
		ALPHA = 1.0;
	} else {
		// 每像素旋转的 Vogel 圆盘采样，避免同心环带状伪影
		float rot = hash12(FRAGCOORD.xy) * 6.2831853;
		vec3 acc = base;
		float wsum = 1.0;
		float guard_z = blur_begin + near_guard_m;
		for (int i = 0; i < TAPS; i++) {
			float fi = float(i);
			float r = sqrt((fi + 0.5) / float(TAPS));
			float a = fi * 2.39996323 + rot;
			vec2 off = vec2(cos(a), sin(a)) * r * radius / VIEWPORT_SIZE;
			vec2 suv = clamp(uv + off, vec2(0.001), vec2(0.999));
			float ds = view_dist(suv, inv_proj);
			if (ds < guard_z) {
				continue;
			}
			float w = 1.0 - 0.60 * r * r;
			acc += texture(screen_tex, suv).rgb * w;
			wsum += w;
		}
		ALBEDO = acc / wsum;
		ALPHA = 1.0;
	}
}
