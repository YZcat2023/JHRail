shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool main_on = false;
uniform bool aux_on = false;
uniform bool marker_on = false;

// Bevelled edge, band-limited when the step is smaller than a pixel.
float edge(float x, float limit, float aa) {
	return smoothstep(limit-aa, limit+aa, x);
}

void fragment() {
	int part = int(COLOR.r * 255.0 + 0.5);
	vec3 n = normalize(NORMAL);
	vec3 r = mat3(INV_VIEW_MATRIX) * reflect(-VIEW,n);
	float grazing = 1.0 - max(0.0, dot(n, VIEW));
	// Local baffles reflected in stamped aluminium. Modulate the metal's
	// response, not emission, so there is no white reflector in darkness.
	float band = abs(r.y - 0.14 + 0.23*r.z);
	float aperture = 0.065 + 0.85*smoothstep(0.09,0.28,band) - 0.43*smoothstep(.45,.51,band);
	aperture *= 0.79 + .38*r.y;
	float glint = exp(-65.0 * abs(band-0.39)) + 0.6*exp(-39.0 * abs(band-0.69));
	vec3 alloy = vec3(0.87,0.93,0.99);
	if (part == 0) {
		float d = min(UV.x,UV.y);
		float well = edge(d,0.022,0.002);
		float lip = edge(d,0.003,0.001)*(1.0-edge(d,0.013,0.002));
		float occlusion = smoothstep(0.023,0.091,d);
		float panel = mix(0.05,0.25,occlusion)*well;
		float fold = smoothstep(.007,.019,d)*(1.0-smoothstep(.019,.023,d));
		panel += fold*.24;
		ALBEDO = alloy*(0.008 + lip*0.25 + panel*(aperture + glint));
		METALLIC = 0.44 + lip*0.34;
		ROUGHNESS = mix(0.32,0.14,lip);
	} else if (part <= 2) {
		bool lit = (part == 1) ? aux_on : main_on;
		vec2 q = UV;
		float radius = length(q);
		float aa = clamp(fwidth(radius)*0.55,0.008,0.16);
		float angle = atan(q.y,q.x+0.00001);
		float facet = angle * 12.0;
		float fade = 1.0-smoothstep(0.046,0.20,fwidth(radius));
		float flute = cos(facet + radius * 2.1)*fade;
		float fluting = smoothstep(0.37,0.58,radius) * (1.0 - smoothstep(0.83,0.96,radius));
		float lip = edge(radius,0.88,aa) - edge(radius,1.015,aa);
		float socket = edge(radius,0.23,aa)-edge(radius,0.365,aa);
		float lens = 1.0 - edge(radius,0.22,aa);
		float radial = smoothstep(.38,.82,radius);
		float cut = abs(r.y + .32*r.z + .14*flute*fluting);
		float chrome = aperture * (.46 + .38*flute*fluting) + glint*.92;
		chrome += .54 * (1.0 - smoothstep(.022,.13,cut))*radial;
		chrome += .48 * exp(-56.0*abs(radius-.848))*fade;
		chrome *= 1.0 - 0.68*edge(radius,1.02,aa);
		chrome += lip*(0.026+0.126*sin(46.0*radius)*fade) + 0.46*exp(-90.0*abs(radius-0.32));
		vec3 face = alloy * chrome * (1.0 - 0.86*socket);
		vec2 focus = q-vec2(-0.045,0.071)-.074*r.zy;
		float spot = exp(-320.0*dot(focus,focus));
		ALBEDO = mix(face,vec3(.010,.025,.039)+alloy*(spot*.95 + grazing*.17 + .15*exp(-46.0*abs(radius-.175))),lens);
		METALLIC = mix(0.50,0.13,lens);
		ROUGHNESS = mix(0.17+0.035*flute*fluting,0.06,lens);
		if (lit) {
			float bounce = (1.0-smoothstep(0.6,1.02,radius))*chrome*(0.9+0.1*flute);
			EMISSION = vec3(1.0,0.94,0.79)*(lens*10.0 + bounce*1.85);
		}
	} else {
		vec2 p = vec2(fract(UV.x), UV.y) * 2.0 - 1.0;
		float dx = fwidth(UV.x);
		float aa = clamp(fwidth(UV.y)+0.22*dx,0.027,0.31);
		float bevel = abs(p.x+0.075*p.y)+0.067*abs(p.y);
		float body = 1.0-smoothstep(0.64-aa,0.94+aa,abs(p.y));
		float mask = body*(1.0-edge(bevel,part == 3 ? 0.997 : 0.78,aa*.48));
		mask = mix(mask,body*0.85,smoothstep(0.32,0.92,dx));
		float count = part == 3 ? 39.0 : 8.0;
		float ribs = cos(UV.x*count*6.2831853) * (1.0-smoothstep(0.22,0.58,dx*count));
		float prism = .24+.079*ribs + .13*cos(p.y*7.0) + .12*p.y;
		float cuts = exp(-38.0*abs(abs(p.y)-.61));
		prism += .42*cuts;
		float trim = 0.016 + 0.17*exp(-16.0*abs(abs(p.y)-0.91));
		ALBEDO = alloy * mix(trim,prism*(aperture+0.24),mask);
		ROUGHNESS = 0.18;
		METALLIC = 0.42;
		if (marker_on) {
			float core = exp(-5.4*p.y*p.y)*(1.0+0.50*ribs);
			EMISSION = mask*(vec3(1.6,0.002,0.001)+vec3(3.1,0.040,0.005)*core);
			ALBEDO *= 1.0 - 0.95*mask;
		}
	}
}
