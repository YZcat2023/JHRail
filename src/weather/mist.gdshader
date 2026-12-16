shader_type fog;

uniform vec2 drift;
uniform float strength;
uniform float rail_y;
uniform vec3 cam_pos;
// 雾团散射色必须与深度雾/地平线雾色一致，不能设成近白，否则中远景会被漂白。
uniform vec3 fog_color = vec3(0.72, 0.77, 0.82);
// 近景无雾：相机水平距离 near_start 内密度为 0，到 near_end 渐入（与深度雾 fog_depth_begin 呼应）。
uniform float near_start = 28.0;
uniform float near_end = 78.0;
// 远距退场：深度雾在 far_end 外已把物体完全刷成雾色，FogVolume 再叠加散射只会把雾中物体加亮到比背景更白。
uniform float far_start = 42.0;
uniform float far_end = 88.0;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float a = mix(hash31(i), hash31(i + vec3(1.0, 0.0, 0.0)), u.x);
	float b = mix(hash31(i + vec3(0.0, 1.0, 0.0)), hash31(i + vec3(1.0, 1.0, 0.0)), u.x);
	float c = mix(hash31(i + vec3(0.0, 0.0, 1.0)), hash31(i + vec3(1.0, 0.0, 1.0)), u.x);
	float d = mix(hash31(i + vec3(0.0, 1.0, 1.0)), hash31(i + vec3(1.0, 1.0, 1.0)), u.x);
	return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

void fog() {
	vec2 p = WORLD_POSITION.xz - drift;
	float h = WORLD_POSITION.y - rail_y;
	// 三维噪声：水平压扁成雾团/雾带，垂直方向随高度变化，雾团顶部高低不齐、有体积层次。
	vec3 q = vec3(p.x * 0.021, h * 0.085, p.y * 0.021);
	float banks = noise3(q) * 0.66 + noise3(q * 2.15 + vec3(13.1, 4.7, 9.3)) * 0.34;
	float detail = noise3(vec3(p.x * 0.058, h * 0.19, p.y * 0.058) + vec3(3.7, 1.3, 8.1));
	float patches = banks * 0.74 + detail * 0.26;
	// 贴地雾层：顶部 2.2..12m 随雾团起伏，高于 rail_y 越多越稀；低于 -6m 的地形洼地渐隐。
	float top = 1.5 + patches * 6.0 + detail * 1.5;
	float layer = 1.0 - smoothstep(0.0, top, h);
	layer *= smoothstep(-6.0, -1.0, h);
	// 雾团边缘软过渡，雾团之间留出清晰空气（不是均匀灰幕）。
	float body = smoothstep(0.36, 0.72, patches);
	// 近景清零：相机周围一圈不生成雾团密度，雾只在中景累积并随风漂移。
	float dc = distance(WORLD_POSITION.xz, cam_pos.xz);
	float near_fade = smoothstep(near_start, near_end, dc);
	float far_fade = 1.0 - smoothstep(far_start, far_end, dc);
	DENSITY = strength * layer * body * near_fade * far_fade;
	ALBEDO = fog_color;
}
