shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float grime_strength : hint_range(0.0, 1.0) = 0.42;
uniform bool vehicle_mode = false;
instance uniform vec4 grime_row0 = vec4(1.,0.,0.,0.);
instance uniform vec4 grime_row1 = vec4(0.,1.,0.,0.);
instance uniform vec4 grime_row2 = vec4(0.,0.,1.,0.);
instance uniform float grime_floor = 0.0;
instance uniform vec3 grime_eave = vec3(0.0);
uniform sampler2D ledge_map : hint_default_black, repeat_disable, filter_nearest;
uniform float grain_scale = 1.0;
uniform float streak_strength = 0.28;
uniform float splash_height = 1.0;
uniform vec3 dust_tint : source_color = vec3(0.46, 0.39, 0.31);
uniform vec3 mud_tint : source_color = vec3(0.245, 0.185, 0.135);
uniform vec3 ash_tint : source_color = vec3(0.51, 0.53, 0.55);
uniform vec3 ochre_tint : source_color = vec3(0.75, 0.58, 0.34);
uniform vec3 oxide_tint : source_color = vec3(0.57, 0.245, 0.095);
uniform vec3 oil_tint : source_color = vec3(0.083, 0.070, 0.064);
uniform float relief_mm : hint_range(0.0, 2.0) = 0.65;

varying vec3 rest_normal;
varying vec3 stable_local;
varying vec3 view_pos;

uniform sampler2D grime_mask : repeat_enable, filter_linear_mipmap_anisotropic;

// Blend orthogonal projections in the frozen model frame.
vec3 deposits(vec3 p, vec3 w) {
	return texture(grime_mask, p.zy).rgb * w.x
		+ texture(grime_mask, p.xz).rgb * w.y
		+ texture(grime_mask, p.xy).rgb * w.z;
}
void vertex() {
	vec4 v = vec4(VERTEX, 1.0);
	stable_local = vec3(dot(grime_row0,v), dot(grime_row1,v), dot(grime_row2,v));
	rest_normal = normalize(inverse(mat3(grime_row0.xyz, grime_row1.xyz, grime_row2.xyz)) * NORMAL);
	view_pos = (MODELVIEW_MATRIX * v).xyz;
}
void fragment() {
	float fade = 1.0 - smoothstep(22.0, 40.0, length(view_pos));
	if (fade <= 0.0) { discard; }
	float h = stable_local.y - grime_floor;
	vec3 w = pow(abs(rest_normal), vec3(5.0));
	w /= max(dot(w, vec3(1.0)), 0.0001);
	vec3 p = stable_local * grain_scale;
	vec3 a = deposits(p * 0.46, w);
	vec3 b = deposits(p * 0.817 + vec3(0.38,0.55,0.16), w);
	vec3 patch = deposits(p * 0.157 + vec3(0.23,0.09,0.8), w);
	float cluster = smoothstep(0.10, 0.53, patch.b + 0.25*b.b);
	float wheel = 1.0 - smoothstep(0.5, 3.0, abs(abs(stable_local.z) - 6.8));
	float reach = vehicle_mode ? 1.93 + 0.47*wheel : 0.86;
	float low = 1.0 - smoothstep(0.08, reach * max(splash_height,0.2), h + 0.67*(0.35-a.b));
	float dust = 0.52*a.r + 0.27*b.g + 0.21*patch.g;
	float splash = smoothstep(0.42, 0.98, b.r + 0.24*a.g) * low;
	float up = smoothstep(0.28,0.92,rest_normal.y);
	float amount = grime_strength * (dust*(0.13 + 0.43*up + low*(0.46+0.72*cluster)) + splash*(0.12+0.32*cluster));
	float mud = clamp(splash + dust * low * 0.65, 0.0, 1.0);
	// A receiver must sit behind the lip and close to its back edge.
	bool side_x = w.x > w.z;
	float facing = sign(side_x ? rest_normal.x : rest_normal.z);
	float depth = facing * (side_x ? stable_local.x : stable_local.z);
	float along = side_x ? stable_local.z : stable_local.x;
	float drop = grime_eave.y - stable_local.y;
	float lip = grime_eave.x - depth;
	float valid = side_x && abs(along) < grime_eave.z ? 1.0 : 0.0;
	if (vehicle_mode) {
		float strip = (side_x ? 0.0 : 2.0) + (facing < 0.0 ? 1.0 : 0.0);
		vec2 uv = vec2(0.5 + along / (side_x ? 32.0 : 8.0), (strip + clamp(h/6.0,0.001,0.999))*0.25);
		vec4 edge = texture(ledge_map, uv);
		drop = edge.r - h;
		lip = edge.g - depth;
		valid = edge.a * step(0.0, uv.x) * (1.0-step(1.0,uv.x)) * step(0.0,h)
			* (1.0-smoothstep(0.005,0.014,edge.b-depth)) * step(depth-edge.b,0.045);
	}
	valid *= smoothstep(0.002,0.028,lip) * (1.0-smoothstep(0.55,0.92,lip));
	valid *= 1.0 - smoothstep(0.26,0.76,abs(rest_normal.y));
	float source_y = drop + h;
	// Anchor broken patches to the source. Both length and density vary along it.
	float seed = source_y * 1.371 + facing * 0.37 + (side_x ? 0.19 : 0.0);
	float group = texture(grime_mask, vec2(along*0.63,seed)).b;
	float fine = texture(grime_mask, vec2(along*2.13,seed+0.315)).r;
	float cover = smoothstep(0.405,0.625,group*0.68+fine*0.52);
	float reach_down = 0.035 + 0.32*cover*cover;
	float t = clamp(drop/reach_down,0.002,0.997);
	float lane = along*0.39 + seed + 0.067*group + 0.012*a.b;
	float runs = texture(grime_mask, vec2(lane,t)).a;
	float stain = grime_strength * streak_strength * valid * step(0.0,drop)
		* cover * (1.0-smoothstep(0.0,1.0,t)) * (1.35*runs + fine*exp(-t*8.0));
	amount += stain;
	float deposit = max(mud, stain / max(amount, 0.001));
	if (vehicle_mode) {
		// Pigment varies independently of thickness, using the same frozen samples.
		float warm = smoothstep(0.24, 0.56, 0.70*patch.b + 0.30*a.b);
		float iron = smoothstep(0.22, 0.58, 0.68*patch.g + 0.32*a.b);
		float oil = smoothstep(0.25, 0.67, 0.64*patch.r + 0.36*b.g);
		vec3 powder = mix(ash_tint, ochre_tint, warm);
		vec3 earth = mix(mix(dust_tint, ochre_tint, 0.45*warm), oxide_tint, iron);
		vec3 core = mix(mud_tint, oil_tint, oil);
		// Thin powder over a coloured crust; only the deepest spots go oily.
		float thickness = 0.68*deposit + 0.32*dust;
		float crust = smoothstep(0.13, 0.53, thickness);
		float deep = smoothstep(0.46, 0.86, thickness);
		float glossy = oil * deep;
		ALBEDO = mix(mix(powder, earth, crust), core, deep);
		ROUGHNESS = mix(0.96 - 0.12*crust, 0.29, glossy);
		SPECULAR = mix(0.13, 0.60, glossy);
		ALPHA = min(amount * (0.86 + 0.44*crust + 0.14*deep), 0.88) * fade;

		// Screen derivatives of the same deposit give sub-mm relief without UVs.
		float height = relief_mm * 0.001 * thickness * (1.0 - 0.6*glossy);
		vec3 dx = dFdx(view_pos);
		vec3 dy = dFdy(view_pos);
		vec3 tx = cross(dy, NORMAL);
		vec3 ty = cross(NORMAL, dx);
		float det = dot(dx, tx);
		vec3 slope = (tx*dFdx(height) + ty*dFdy(height)) * sign(det) / max(abs(det), 1e-9);
		NORMAL = normalize(NORMAL - slope / max(1.0, 4.0*length(slope)));
	} else {
		ALBEDO = mix(dust_tint, mud_tint, deposit);
		ROUGHNESS = mix(0.94, 0.78, mud);
		SPECULAR = 0.16;
		ALPHA = min(amount, 0.78) * fade;
	}
}
