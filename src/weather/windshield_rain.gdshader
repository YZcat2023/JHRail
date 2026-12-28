shader_type canvas_item;
// 司机室挡风玻璃雨滴：屏幕空间程序化水滴 + 滑落拖尾 + 折射扰动 + 雨刷刮扫。
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
#include "res://src/weather/rain_beads.gdshaderinc"
uniform float rain = 0.0;        // 玻璃湿润 0..1
uniform float since_wipe = 2.0;  // 距上次雨刷刮完的秒数
uniform float wipe_active = 0.0; // 雨刷是否在扫
uniform float wipe_lo = -0.96;   // 已扫过的扇形角度下界（弧度，相对雨刷轴心向下方向）
uniform float wipe_hi = 0.96;    // 已扫过的扇形角度上界
uniform float wipe_edge = 0.0;   // 当前雨刷边缘角度
uniform float wipe_strength = 0.96;
uniform float aspect = 1.7777;
uniform float drop_scale = 9.5;

// 司机室前挡风两片雨刷：轴心固定在画面下部左右两侧，向上张开成扇形。
float fan_clear(vec2 auv, vec2 pivot) {
	vec2 rel = vec2(auv.x - pivot.x * aspect, pivot.y - auv.y);
	float dist = length(rel);
	float ang = atan(rel.x, rel.y);
	float soft = 0.045;
	float inside = smoothstep(wipe_lo - soft, wipe_lo + soft, ang) * (1.0 - smoothstep(wipe_hi - soft, wipe_hi + soft, ang));
	// 限制在雨刷长度内：扇形中心被赶走，画面外围/上方仍保留雨滴，清洁范围清晰可见。
	return inside * smoothstep(0.035, 0.12, dist) * (1.0 - smoothstep(0.62, 0.82, dist));
}

float fan_blade(vec2 auv, vec2 pivot) {
	vec2 rel = vec2(auv.x - pivot.x * aspect, pivot.y - auv.y);
	float dist = length(rel);
	float ang = atan(rel.x, rel.y);
	float line = 1.0 - smoothstep(0.0, 0.020, abs(ang - wipe_edge));
	return line * smoothstep(0.04, 0.10, dist) * (1.0 - smoothstep(0.62, 0.82, dist));
}

void fragment() {
	vec2 uv = UV;
	float t = TIME;
	float inten = clamp(rain, 0.0, 1.0);
	vec2 auv = vec2(uv.x * aspect, uv.y);
	// 与三维窗面共用水珠场；屏幕 Y 向下，转换到水珠的向上坐标。
	float span = drop_scale/14.;
	vec2 p = vec2(auv.x,1.-auv.y)*span;
	float pixel = SCREEN_PIXEL_SIZE.y*span;
	vec4 drop = bead_field(p,t,.15+.58*inten,0.,pixel,1.);
	vec4 run = flow_layer(p,t,inten,pixel);
	float film = max(drop.w, run.w);
	if (run.x>drop.x) drop = run;

	// 雨刷：两片雨刷各自的扇形范围内赶走雨滴，停刷后按 since_wipe 缓慢回潮。
	float inside = max(fan_clear(auv, vec2(0.32, 0.96)), fan_clear(auv, vec2(0.68, 0.96)));
	float regrow = smoothstep(1.0, 4.5, since_wipe);
	float wiped = inside * wipe_strength * (1.0 - regrow);
	float cleared = 1.0 - wiped;
	float blade = 0.0;
	if (wipe_active > 0.5) {
		blade = max(fan_blade(auv, vec2(0.32, 0.96)), fan_blade(auv, vec2(0.68, 0.96)));
	}
	vec2 slope = drop.yz*smoothstep(0.,.42,drop.x);
	vec2 off = vec2(-slope.x/aspect,slope.y)*.045;
	vec3 bg = textureLod(screen_tex,SCREEN_UV,0.).rgb;
	vec3 lens = bead_transmission(bg, textureLod(screen_tex,SCREEN_UV+off,0.).rgb,slope);
	float mask = max(drop.x,film*.32)*cleared*inten;
	vec3 col = mix(bg,lens*(1.-.11*film),mask*.87);
	// 刮净后的玻璃略发亮，让扇形清洁边界在稀疏雨滴时也能辨认。
	col = mix(col, col * 1.015 + vec3(0.005, 0.007, 0.009), wiped * 0.65);

	if (wipe_active > 0.5) {
		col = mix(col, vec3(0.025, 0.03, 0.038), blade * 0.86);
	}
	COLOR = vec4(col, 1.0);
}
