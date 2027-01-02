shader_type spatial;
render_mode cull_back, depth_draw_never, ambient_light_disabled, specular_disabled, fog_disabled;

// Refract only the transmitted layer. Direct incident light suppresses the
// long-distance halo, never the specular response of the primary glass.
uniform sampler2D scene : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform bool lit;
uniform float ambient;
varying vec3 correction;
varying float base_alpha;

void fragment() {
	float haze = 1.0-exp(-0.17*max(length(VERTEX)-0.9,0.0));
	float lod = 2.55*haze;
	vec3 day = textureLod(scene, SCREEN_UV, lod).rgb;
	vec3 soft = day;
	if (lit) {
		vec3 spread = textureLod(scene, SCREEN_UV, lod+1.55).rgb;
		float bright = smoothstep(.08,.74,dot(spread,vec3(.213,.715,.072)));
		soft = mix(day, textureLod(scene,SCREEN_UV,lod+.5*haze).rgb+spread*.28*haze*bright,ambient);
	}
	correction = day-soft;
	base_alpha = .72*sqrt(haze);
	ALBEDO = vec3(1.);
	EMISSION = soft;
	ALPHA = base_alpha;
}

void light() {
	float incoming = max(dot(NORMAL,LIGHT),0.)*ATTENUATION*dot(LIGHT_COLOR,vec3(.213,.715,.072))/PI;
	DIFFUSE_LIGHT = mix(correction,DIFFUSE_LIGHT,exp2(-4.*incoming));
}
