shader_type spatial;
render_mode cull_back, depth_draw_never, specular_schlick_ggx;

// Both distances are measured along the sloped lens chord, in metres. A single
// clear pane covers the guides and both bowls; the seal stays on the car seam.
void fragment() {
	float d = min(UV.x, UV.y);
	float aa = clamp(fwidth(d)*0.6, 0.00035, 0.005);
	float seal = 1.0 - smoothstep(.007-aa, .007+aa, d);
	float lip = 1.0 - smoothstep(.0007, .0026+aa, abs(d-.012));
	float rim = 1.0 - smoothstep(.011, .024, d);
	// Polished return along the perimeter. Reflect light across the full
	// aperture; a graze reads as glass, not the dark interior behind it.
	vec3 n = normalize(NORMAL);
	vec3 r = mat3(INV_VIEW_MATRIX) * reflect(-VIEW,n);
	float f = pow(1.0 - clamp(dot(n,VIEW),0.0,1.0), 4.0);
	float elevation = r.y + 0.19 * r.z;
	float sky = smoothstep(-.08,.42,elevation);
	float lobe = 1.0 - smoothstep(.016,.145,abs(elevation-.48));
	float edge = 1.0 - smoothstep(.002,.019,abs(elevation-.59));
	float sheen = sky*.25 + lobe*.50 + edge*.22;
	vec3 tint = mix(vec3(.075,.125,.162),vec3(.79,.91,.97),sheen);
	ALBEDO = mix(tint + lip*vec3(.55,.61,.64),vec3(.006,.009,.011),seal);
	ALPHA = mix(clamp(.13 + .40*sheen + .51*f + .23*lip + .12*rim, .0, .86),1.0,seal);
	ROUGHNESS = mix(.073 + .035*rim,.39,seal);
	SPECULAR = mix(.83,.27,seal);
	CLEARCOAT = 1.0-seal;
	CLEARCOAT_ROUGHNESS = .055;
}
