#[versions]

tiles = "#define TILES";
expose = "";

#[compute]
#version 450
VERSION_DEFINES

// Godot 的运动矢量是相邻两帧间的 UV 位移。以本帧为曝光中点，在 HDR 中积光。
layout(push_constant, std430) uniform Params {
	vec2 size;
	float half_frames;
	float max_radius;
} params;

layout(set = 0, binding = 0) uniform sampler2D velocity;

vec2 travel(ivec2 p) {
	vec2 v = texelFetch(velocity, p, 0).xy;
	// 无效投影（例如上一帧在镜头后面）不能决定整个邻域的方向。
	if (any(greaterThanEqual(abs(v), vec2(1.0))) || any(isnan(v))) {
		return vec2(0.0);
	}
	v *= params.size * params.half_frames;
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
		imageStore(source, p, imageLoad(scene, p));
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
	if (reach <= 0.5 || any(greaterThanEqual(p, ivec2(params.size)))) return;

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
