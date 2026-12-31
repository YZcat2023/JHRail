shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float grime_strength : hint_range(0.0, 1.0) = 0.28;
// Optional body-space weathering mask; generic vehicles only use the global coat.
uniform bool local_weathering = false;
uniform bool bj_roof = false;
// Local eave height, two HVAC centres (zero for uncooled cars), finish class.
uniform vec4 coach_finish = vec4(0.0);
instance uniform float coach_pattern = 0.0;
uniform sampler2D local_mask : hint_default_black, repeat_disable, filter_linear_mipmap;
uniform vec4 local_extent;
varying vec3 panel_position;
uniform bool vehicle_mode = false;
instance uniform vec4 grime_row0 = vec4(1.,0.,0.,0.);
instance uniform vec4 grime_row1 = vec4(0.,1.,0.,0.);
instance uniform vec4 grime_row2 = vec4(0.,0.,1.,0.);
instance uniform float vehicle_weathering = 1.0;
instance uniform float grime_floor = 0.0;
instance uniform vec3 grime_eave = vec3(0.0);
uniform sampler2D ledge_map : hint_default_black, repeat_disable, filter_nearest;
uniform float grain_scale = 1.0;
uniform float streak_strength = 0.28;
uniform float splash_height = 1.0;
uniform vec3 dust_tint : source_color = vec3(0.46, 0.39, 0.31);
uniform vec3 mud_tint : source_color = vec3(0.245, 0.185, 0.135);
uniform vec3 pale_dust : source_color = vec3(0.73, 0.72, 0.68);
uniform vec3 cool_dust : source_color = vec3(0.47, 0.50, 0.53);
uniform vec3 warm_dust : source_color = vec3(0.62, 0.59, 0.52);
uniform vec3 dark_dust : source_color = vec3(0.26, 0.27, 0.28);
uniform float relief_mm : hint_range(0.0, 2.0) = 0.24;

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
// Ash, mineral trails and oxide are separate deposits. Use the undeformed
// panel coordinates so articulation, track motion and camera motion cannot swim.
vec3 coach_deposits(vec3 pos, vec3 normal, float age) {
	bool roof = coach_finish.w > 0.5;
	bool housing = coach_finish.w > 1.5;
	float across = abs(pos.x);
	float flank = step(0.0,pos.x);
	vec2 shift = vec2(7.31,13.43)*coach_pattern;
	// The roof runoff projection collapses on upright panels. Weight
	// three square-metre projections by the local face normal instead.
	if (housing) {
		vec3 weights = pow(abs(normal),vec3(4.0));
		weights /= max(dot(weights,vec3(1.0)),0.0001);
		vec3 local = pos+vec3(shift,shift.x+shift.y);
		vec3 broad = deposits(local*.46,weights);
		vec3 fine = deposits(local*2.17,weights);
		float soil = smoothstep(.24,.61,broad.b*.82+broad.r*.27);
		float film = .073+.13*soil+.064*fine.g+.035*broad.g;
		float wash = .10*smoothstep(.27,.83,broad.r*.65+fine.r*.31)*(.4+.6*soil);
		float spots = smoothstep(.54,.89,fine.r*.36+broad.g*.49+broad.r*.39);
		float oxide = smoothstep(.06,1.7,age)*(.13*spots+(bj_roof ? .04*soil : 0.));
		return vec3(film,wash,oxide);
	}
	vec2 uv = roof ? vec2(pos.z,pos.x+0.44*pos.y) : vec2(pos.z,pos.y)+flank*0.39;
	vec3 grain = texture(grime_mask,uv*2.17+shift).rgb;
	vec3 blot = texture(grime_mask,uv*0.41+shift.yx).rgb;
	float fleck = grain.r*0.53 + grain.g*0.32 + blot.b*0.42;
	float line = pos.z + 0.005*(grain.r-0.5) + 0.022*(blot.g-0.5);
	float runs = texture(grime_mask,vec2(line*0.95,uv.y*0.14)+shift).r;
	float bloom = smoothstep(0.42,0.84,blot.r*0.64+blot.g*0.47+grain.b*0.26);
	float age_gate = smoothstep(0.06,1.7,age);
	float rust = smoothstep(0.88,1.13,fleck)*age_gate;
	float drip = smoothstep(0.51,0.9,runs)*(0.34+0.66*blot.g);
	if (roof) {
		// Unroll both shoulders continuously. Water runs across the car, not
		// along its length. A different portion of the mask feeds each flank.
		float roll = pos.x + sign(pos.x)*0.58*max(0.,coach_finish.x+0.70-pos.y);
		vec2 sheet = vec2(pos.z,roll);
		vec3 cloud = texture(grime_mask,sheet*vec2(.126,.29)+shift).rgb;
		vec3 rain = texture(grime_mask,vec2(line*.54,roll*.076)+shift.yx).rgb;
		float patch = smoothstep(.24,.61,cloud.b*.82+cloud.r*.27);
		float bank = smoothstep(.27,1.28,across);
		float gutter = smoothstep(1.38,1.555,across);
		float joint = 1.-smoothstep(.005,.036,abs(fract(line/1.208+.5)-.5)*1.208);
		float ac = min(abs(pos.z-coach_finish.y),abs(pos.z-coach_finish.z));
		float foot = (1.-smoothstep(.015,.21,abs(ac-1.23)))*step(.1,coach_finish.z);
		float trail = smoothstep(.27,.83,rain.r*.74+rain.g*.39+.17*grain.g);
		float wash = (.16+.84*bank)*(.29+.71*patch)*trail;
		float pits = smoothstep(.54,.89,grain.r*.36+blot.g*.49+rain.r*.39);
		float film = .073+.13*patch+.064*grain.g+.049*bloom+.055*gutter;
		float flow = .28*wash+.075*bank*drip+.058*foot+.054*joint*(.25+patch);
		float oxide = age_gate*(.08+.92*bank)*(.13*pits+.29*joint*trail+.19*foot*pits);
		if (bj_roof) oxide += .11*age_gate*bank*patch*(.25+trail);
		return vec3(film,flow,oxide);
	}
	float drop = coach_finish.x-pos.y;
	float face = smoothstep(0.82,0.99,abs(normal.x))*smoothstep(1.45,1.55,across);
	float runoff = (1.0-smoothstep(0.02,0.10+0.37*blot.r,drop))*step(0.,drop);
	float sill = 1.0-smoothstep(0.015,0.10,abs(pos.y-1.04));
	return face*vec3(0.006*bloom,runoff*(0.032+0.085*drip),rust*0.035*sill);
}

void vertex() {
	panel_position = VERTEX;
	vec4 v = vec4(VERTEX, 1.0);
	stable_local = vec3(dot(grime_row0,v), dot(grime_row1,v), dot(grime_row2,v));
	rest_normal = normalize(inverse(mat3(grime_row0.xyz, grime_row1.xyz, grime_row2.xyz)) * NORMAL);
	view_pos = (MODELVIEW_MATRIX * v).xyz;
}
void fragment() {
	float fade = local_weathering && coach_finish.w>0.5 ? 1.0-smoothstep(65.0,175.0,length(view_pos))
			: local_weathering ? 1.0-smoothstep(36.0,82.0,length(view_pos))
			: 1.0-smoothstep(22.0,40.0,length(view_pos));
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
	if (local_weathering && coach_finish.w<0.5 && abs(rest_normal.x)>0.8) {
		vec2 uv = (panel_position.zy-local_extent.xy)/local_extent.zw;
		uv.y = (uv.y + step(0.0,panel_position.x))*0.5;
		float marks = texture(local_mask,uv).r;
		stain += marks*(0.42+0.48*a.g+0.26*b.b);
	}
	amount += stain;
	if (local_weathering) { amount *= coach_finish.w>0.5 ? 0.22 : 0.42; }
	float deposit = max(mud, stain / max(amount, 0.001));
	if (vehicle_mode) {
		// Dust colour varies independently of coverage, using the same frozen samples.
		float warm = smoothstep(0.24, 0.56, 0.70*patch.b + 0.30*a.b);
		float fines = smoothstep(0.16, 0.66, 0.64*patch.r + 0.36*b.g);
		vec3 powder = mix(cool_dust, warm_dust, warm);
		float thickness = 0.68*deposit + 0.32*dust;
		float veil = 1.0 - smoothstep(0.08, 0.45, thickness);
		float dense = smoothstep(0.27, 0.84, thickness);
		ALBEDO = mix(mix(powder, pale_dust, 0.68*veil), dark_dust, dense*(0.38 + 0.62*fines));
		ROUGHNESS = 0.93 + 0.06*thickness;
		SPECULAR = 0.10;
		ALPHA = min(amount * vehicle_weathering * (1.08 - 0.22*veil + 0.10*dense), 0.80) * fade;

		if (local_weathering && coach_finish.x>0.0) {
			vec3 film = coach_deposits(panel_position,rest_normal,vehicle_weathering);
			float total = film.r+film.g+film.b;
			vec3 oxide = mix(vec3(0.124,0.039,0.009),vec3(0.34,0.115,0.033),a.r);
			vec3 tint = film.r*vec3(0.096,0.085,0.067)+film.g*vec3(0.069,0.062,0.047)+film.b*oxide;
			if (bj_roof) {
				tint = film.r*vec3(.142,.129,.09)+film.g*vec3(.205,.168,.091)
					+film.b*mix(vec3(.20,.093,.026),vec3(.32,.182,.065),a.b);
			}
			float base = ALPHA;
			// Keep the underlying recessed normal and dark seam visible at full wear.
			float cap = coach_finish.w>0.5 ? 0.76 : 0.90;
			float cover_age = min(cap,total*vehicle_weathering)*fade;
			ALPHA = base+(1.0-base)*cover_age;
			ALBEDO = (ALBEDO*base*(1.0-cover_age)+tint*cover_age/max(total,0.0001))/max(ALPHA,0.0001);
			thickness += film.b*0.84 + film.r*0.23;
		}

		// Screen derivatives of the same deposit give sub-mm relief without UVs.
		float height = relief_mm * 0.001 * thickness * vehicle_weathering;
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
