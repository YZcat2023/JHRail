shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, ambient_light_disabled;
uniform bool snow;
uniform float daylight = 1.0;
uniform float visible_dist = 4.0;
varying float seed;
varying float opacity;

void vertex() {
	seed = INSTANCE_CUSTOM.y;
	vec3 center_view = MODELVIEW_MATRIX[3].xyz;
	// 写 POSITION 时也要让 Forward+ 用真实滴心计算局部灯距离与光锥。
	if (snow) {
		vec3 travel = mat3(VIEW_MATRIX) * vec3(INSTANCE_CUSTOM.z, -1.0, INSTANCE_CUSTOM.w);
		vec2 axis = -travel.xy / max(length(travel.xy), 0.001);
		float tilt = 0.87 * sin(INSTANCE_CUSTOM.x) + 0.45 * cos(INSTANCE_CUSTOM.x * 0.6);
		axis = mat2(vec2(cos(tilt), sin(tilt)), vec2(-sin(tilt), cos(tilt))) * axis;
		float w = 0.028 + 0.021 * seed;
		float h = 0.048 + 0.062 * seed;
		vec2 offset = vec2(axis.y, -axis.x) * VERTEX.x * w + axis * VERTEX.y * h;
		opacity = smoothstep(0.5, 2.2, -center_view.z);
		POSITION = PROJECTION_MATRIX * vec4(center_view + vec3(offset, 0.0), 1.0);
	} else {
		// 雨滴：相机空间 billboard，长轴沿相对相机的速度方向（风 + 车速产生的迎面/侧甩）。
		float dist = length(center_view);
		if (dist > visible_dist || center_view.z > -0.45) {
			opacity = 0.0;
			POSITION = vec4(2.0, 2.0, 2.0, 1.0);
		} else {
			// CUSTOM.z/w = 相对水平速度 / 竖直落速；换到相机空间后按屏幕投影拉长。
			vec3 travel = mat3(VIEW_MATRIX) * vec3(INSTANCE_CUSTOM.z, -1.0, INSTANCE_CUSTOM.w);
			vec2 projected = travel.xy - center_view.xy * (travel.z / center_view.z);
			float proj_len = length(projected);
			vec2 axis = proj_len > 0.001 ? -projected / proj_len : vec2(0.0, 1.0);
			vec2 side = vec2(-axis.y, axis.x);
			float slope = length(INSTANCE_CUSTOM.zw);
			float w = 0.0035 + 0.003 * seed;
			float exposure_limit = min(.052, 0.009 * (2.6 + 3.4 * slope));
			float h = w + min(exposure_limit, proj_len * (0.010 + 0.019 * seed));
			vec2 offset = side * (VERTEX.x * w) + axis * (VERTEX.y * h);
			POSITION = PROJECTION_MATRIX * vec4(center_view + vec3(offset, 0.0), 1.0);
			float near_fade = smoothstep(0.45, 1.15, dist);
			float far_fade = 1.0 - smoothstep(visible_dist * 0.62, visible_dist, dist);
			opacity = near_fade * far_fade * pow(clamp(1.0 - dist / visible_dist, 0.0, 1.0), 0.7);
		}
	}
	VERTEX = vec3(0.);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a;
	if (snow) {
		float y = p.y;
		float spine = 0.17 * sin(y * 4.0 + seed * 32.0) + 0.09 * y;
		float width = (0.59 + 0.14 * sin(11.0 * y + seed * 21.0) + 0.09 * cos(24.0 * y)) * sqrt(max(0.0, 1.0 - y * y));
		float d = abs(p.x - spine) - width;
		float edge = clamp(fwidth(d), 0.09, 0.38);
		a = (1.0 - smoothstep(-edge, edge, d)) * (1.0 - smoothstep(0.68, 1.0, abs(y)));
		ALBEDO = vec3(0.76, 0.81, 0.86);
		a *= 0.55 + 0.27 * seed;
	} else {
		// Keep a uniform width and fade only the tips.
		float core = 1.0 - smoothstep(0.0, 1.0, abs(p.x));
		float ends = 1.0 - smoothstep(0.78, 1.0, abs(p.y));
		ALBEDO = vec3(0.60, 0.66, 0.72);
		a = core * ends * (0.12 + 0.10 * seed);
	}
	float light = smoothstep(0.0, 0.60, daylight);
	EMISSION = ALBEDO * mix(snow ? 0.19 : 0.14, 1.0, light);
	ALBEDO = vec3(0.);
	SPECULAR = 0.;
	ALPHA = a * opacity * mix(snow ? 0.50 : 0.34, 1.0, light);
}

void light() {
	// 只让真实局部光源散射；太阳已经计入昼光基色。背光与大滴最显眼。
	if (!snow && !LIGHT_IS_DIRECTIONAL) {
		float phase = .34+.66*pow(max(0.,-dot(LIGHT,VIEW)),4.);
		float gain = mix(4.4,.65,smoothstep(0.,.7,daylight));
		SPECULAR_LIGHT += LIGHT_COLOR*ATTENUATION*phase*gain*(.38+.62*seed);
	}
}
