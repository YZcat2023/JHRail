#[versions]

tiles = "#define TILES";
expose = "";
persist = "#define PERSIST";

#[compute]
#version 450
VERSION_DEFINES

// Godot 的运动矢量是相邻两帧间的 UV 位移。以本帧为曝光中点，在 HDR 中积光。
layout(push_constant, std430) uniform Params {
	vec2 size;
	float half_frames;
	float max_radius;
	float dt;
	float tau;
	float history_valid;
	float padding;
	vec4 previous_w;
} params;

layout(set = 0, binding = 0) uniform sampler2D velocity;

vec2 motion(ivec2 p) {
	vec2 v = texelFetch(velocity, p, 0).xy;
	// 这是两帧投影的差，不是采样坐标。贴地掠过时位移可以超过一屏；
	// 除非是 Forward+ 独立运动通道的清屏值 (-1,-1) 或非有限值，否则保留方向。
	// 快门和暂留各自在像素空间限制采样距离。
	if (v == vec2(-1.0) || any(isnan(v)) || any(isinf(v))) {
		return vec2(0.0);
	}
	return v * params.size;
}

vec2 travel(ivec2 p) {
	vec2 v = motion(p) * params.half_frames;
	return v * (params.max_radius / max(length(v), params.max_radius));
}

#ifdef TILES
layout(local_size_x = 16, local_size_y = 16) in;
layout(rgba16f, set = 0, binding = 2) uniform restrict readonly image2D scene;
layout(rgba16f, set = 0, binding = 3) uniform restrict writeonly image2D source;
layout(rg16f, set = 0, binding = 4) uniform restrict writeonly image2D tiles;

// 同时保留不可变的颜色源，避免原地邻域采样的读写冲突。边缘组也必须参与 barrier。
shared vec2 speeds[256];
void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	uint i = gl_LocalInvocationIndex;
	vec2 v = vec2(0.0);
	if (all(lessThan(p, ivec2(params.size)))) {
		if (params.tau <= 0.0) imageStore(source, p, imageLoad(scene, p));
		v = travel(p);
	}
	speeds[i] = v;
	for (uint n = 128u; n > 0u; n >>= 1u) {
		barrier();
		if (i < n) {
			vec2 b = speeds[i + n];
			if (dot(b, b) > dot(v, v)) {
				v = b;
				speeds[i] = b;
			}
		}
	}
	if (i == 0u) {
		imageStore(tiles, ivec2(gl_WorkGroupID.xy), vec4(v, 0.0, 0.0));
	}
}
#elif defined(PERSIST)
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 1) uniform sampler2D depth;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D scene;
layout(set = 0, binding = 3) uniform sampler2D exposed;
// 每个线程只读写自己这一格的历史，绝不跨像素读取正在更新的贴图。
layout(rgba16f, set = 0, binding = 4) uniform restrict image2D history;

void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(p, ivec2(params.size)))) return;
	vec4 center = texelFetch(exposed, p, 0);
	vec2 v = -motion(p); // 从当前物体所在处反推本屏幕点在过去看到的颜色
	vec2 raw_flow = -v;
	float distance_px = length(v);
	float sweep = distance_px * params.tau / params.dt;
	float strength = smoothstep(0.5, 3.0, sweep);
	if (strength <= 0.0) {
		// 跟车、窗框、停车或上一帧投影无效：不保留残影。
		imageStore(history, p, vec4(0.0, 0.0, 0.0, -1.0));
		imageStore(scene, p, center);
		return;
	}
	float z = texelFetch(depth, p, 0).r;
	vec2 pos = vec2(p) + 0.5;
	// Camera3D 投影用 Y 向上、Z ∈ [-1,1]；深度纹理为 reverse Z。
	// 后视贴地时，地面可能已跨过上帧镜头。负 w 的透视除法把矢量反向了。
	// 只修正单向暂留；对称快门不分正反，跟车的静止像素已在上面退出。
	vec2 ndc = (pos / params.size - 0.5) * vec2(2.0, -2.0);
	if (dot(params.previous_w, vec4(ndc, 1.0 - 2.0 * z, 1.0)) < 0.0) v = -v;
	// 用指数衰减的积分补齐两帧之间的运动，而不是叠加两幅相隔数十像素的清晰轮廓。
	// 相机前进时矢量自然沿消失点向外展开；横看时主要沿钢轨方向。
	vec2 axis = v / distance_px;
	vec2 normal = vec2(-axis.y, axis.x);
	float span = min(min(distance_px, 3.5 * sweep), params.size.x * 0.075);
	int count = clamp(int(ceil(span / 1.6)), 2, 16);
	float step_px = span / float(count);
	float decay = exp(-step_px / sweep);
	float softness = smoothstep(1.0, 10.0, sweep) * min(1.25, params.size.y * 0.0025);
	float w = 1.0;
	float weight = 0.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < count; i++) {
		// 垂直于运动方向仅做亚像素级柔化，避免细钢轨和接触线变成一片雾。
		float offset = ((i & 1) == 0 ? -1.0 : 1.0) * softness;
		vec2 q = pos + axis * ((float(i) + 0.5) * step_px) + normal * offset;
		if (any(lessThan(q, vec2(0.0))) || any(greaterThanEqual(q, params.size))) break;
		// 跟车时轨面和车底深度接近，不能把静止车体沿轨面拖到车头前方。
		// 两侧都用投影修正前的矢量比较，遇到运动边界就停止积分。
		if (dot(motion(ivec2(q)), raw_flow) <= 0.1 * distance_px * distance_px) break;
		// 双线性颜色涉及四个像素。只检查中心深度，会在车窗边缘拉出间断的亮点。
		vec4 zs = textureGather(depth, q / params.size, 0);
		float near_z = max(max(zs.x, zs.y), max(zs.z, zs.w));
		float gap = (near_z - z) / max(near_z, 1e-7);
		// 前进时近地深度沿轨迹逐渐变化，但窗框等遮挡的深度为突变。
		float k = w * (1.0 - smoothstep(0.08, 0.24, gap));
		sum += textureLod(exposed, q / params.size, 0.0).rgb * k;
		weight += k;
		w *= decay;
	}
	vec3 color = weight > 0.0 ? sum / weight : center.rgb;
	if (params.history_valid > 0.0 && span > 0.8 * distance_px) {
		vec4 prev = imageLoad(history, p);
		float gap = abs(prev.a - z) / max(max(prev.a, z), 1e-7);
		float keep = exp(-params.dt / params.tau) * (1.0 - smoothstep(0.08, 0.24, gap));
		// 特别快的近景可能超出采样范围，渐退历史权重，不留下与本帧断开的第二个轮廓。
		color = mix(color, prev.rgb, keep * smoothstep(0.8, 1.0, span / distance_px));
	}
	color = mix(center.rgb, color, strength);
	imageStore(history, p, vec4(color, z));
	imageStore(scene, p, vec4(color, center.a));
}
#else
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 1) uniform sampler2D depth;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D scene;
layout(set = 0, binding = 3) uniform sampler2D source;
layout(set = 0, binding = 4) uniform sampler2D tiles;

// 运动的前景可以扫进原本静止的背景。邻域最大矢量只用于寻找遮挡物，
// 不用它模糊背景本身，否则跟车时车身也会被飞驰的路基带糊。
shared vec2 search;
void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (gl_LocalInvocationIndex == 0u) {
		ivec2 tile = p / 16;
		ivec2 last = textureSize(tiles, 0) - 1;
		vec2 best = vec2(0.0);
		for (int y = -1; y <= 1; ++y) {
			for (int x = -1; x <= 1; ++x) {
				vec2 v = texelFetch(tiles, clamp(tile + ivec2(x, y), ivec2(0), last), 0).xy;
				if (dot(v, v) > dot(best, best)) best = v;
			}
		}
		search = best;
	}
	barrier();
	float reach = length(search);
	if (any(greaterThanEqual(p, ivec2(params.size)))) return;
	if (reach <= 0.5) {
		// 暂留打开时曝光写入独立纹理，静止区域也要填满。
		if (params.tau > 0.0) imageStore(scene, p, texelFetch(source, p, 0));
		return;
	}

	vec2 v = travel(p);
	float r = length(v);
	float z = texelFetch(depth, p, 0).r; // reverse Z：数值越大越近
	vec4 center = texelFetch(source, p, 0);
	vec3 sum = center.rgb;
	float weight = 1.0;
	vec2 pos = vec2(p) + 0.5;

	// 以像素覆盖率积分快门区间。遮挡边界处不把近处窗框、仪表或车身拖到远景里。
	if (r > 0.5) {
		float step_px = max(1.0, r / 12.5);
		vec2 axis = v / r;
		for (float t = step_px; t < r + 0.5 * step_px; t += step_px) {
			float w = min(1.0, (r - t) / step_px + 0.5);
			for (int sign_i = -1; sign_i <= 1; sign_i += 2) {
				vec2 q = pos + axis * (t * float(sign_i));
				if (any(lessThan(q, vec2(0.0))) || any(greaterThanEqual(q, params.size))) continue;
				float nz = texelFetch(depth, ivec2(q), 0).r;
				float gap = (nz - z) / max(max(nz, z), 1e-7);
				float k = w * (1.0 - smoothstep(0.015, 0.06, gap));
				sum += textureLod(source, q / params.size, 0.0).rgb * k;
				weight += k;
			}
		}
	}
	vec3 color = sum / weight;

	// 穿过本像素的近景按实际占用曝光的时间混入；没有交叉的速度不参与。
	if (reach > max(0.5, r + 0.5)) {
		vec2 axis = search / reach;
		vec3 cover = vec3(0.0);
		float alpha = 0.0;
		float step_px = max(1.0, reach / 12.5);
		for (float t = step_px; t < reach + 0.5 * step_px; t += step_px) {
			for (int sign_i = -1; sign_i <= 1; sign_i += 2) {
				vec2 q = pos + axis * (t * float(sign_i));
				if (any(lessThan(q, vec2(0.0))) || any(greaterThanEqual(q, params.size))) continue;
				float nz = texelFetch(depth, ivec2(q), 0).r;
				if (nz <= z * 1.015) continue;
				vec2 u = travel(ivec2(q));
				float radius = length(u);
				if (radius <= 0.5) continue;
				float miss = abs(dot(u, vec2(-axis.y, axis.x))) * t / radius;
				float k = clamp((radius - t) / step_px + 0.5, 0.0, 1.0);
				k *= 1.0 - smoothstep(0.5, 1.5, miss);
				k *= smoothstep(0.015, 0.06, (nz - z) / nz) * step_px / (2.0 * radius);
				cover += texelFetch(source, ivec2(q), 0).rgb * k;
				alpha += k;
			}
		}
		if (alpha > 0.0) color = mix(color, cover / alpha, min(alpha, 1.0));
	}
	imageStore(scene, p, vec4(color, center.a));
}
#endif
