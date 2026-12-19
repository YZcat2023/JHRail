shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_back;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
// 倒角深度由 surface_bake 沿每条边分段随机、直接烘进几何带宽（米），所以这里不再按固定米数截断：
// COLOR.a = 该顶点倒角深度 / 物体基准深度，用来给深浅不同的段配上不同的法线弧度和明暗。
varying vec3 adjacent;
void vertex(){
	adjacent = normalize(MODELVIEW_NORMAL_MATRIX * (COLOR.rgb*2.0-1.0));
	// 带子与本体严格共面，深度测试几乎全被本体挡掉（实测只剩十几个像素）。给 clip 空间 z 一个
	// 2×10^-4·w 的朝相机偏置，深度上稳定压住本体，几何轮廓一个像素都不动。
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	POSITION.z += 2e-4 * POSITION.w;
	POSITION.z = clamp(POSITION.z, 0.0, POSITION.w);
}
void fragment(){
	float u = UV.x;
	float notch = smoothstep(0.35,0.92,sin(u*147.0+sin(u*51.0))*0.69+sin(u*317.0)*0.31);
	float depth = clamp(COLOR.a,0.0,1.0);
	// 带子本身已经按真实深度止于内边界，UV.y 只是带内的位置：0=棱，1=倒角结束。
	float arc = smoothstep(0.0,1.0,1.0-UV.y);
	vec3 bevel = normalize(mix(NORMAL,adjacent,mix(0.12,0.58,depth)*arc));
	vec3 sun = mat3(VIEW_MATRIX)*normalize(vec3(0.45,0.84,0.29));
	float shade = dot(bevel-NORMAL,sun)*0.72-0.14*notch*arc*depth;
	ALBEDO = textureLod(scene_color,SCREEN_UV,0.0).rgb*clamp(1.0+shade,0.62,1.38);
	ALPHA = 1.0;
}
