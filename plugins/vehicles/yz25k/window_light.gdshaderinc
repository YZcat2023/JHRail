// Ambient fill belongs to this coach's viewport. Direct light is evaluated
// on the exterior layer, so the passenger lamps cannot suppress their own glow.
uniform float ambient_contrast : hint_range(0.0, 1.0) = 1.0;

float window_contrast(vec3 normal, vec3 light, vec3 color, float attenuation) {
	// Godot includes PI in LIGHT_COLOR. Multiplying the remaining contrast
	// per light is equivalent to applying one falloff to their summed irradiance.
	float incident = max(dot(normal, light), 0.0) * attenuation;
	float illuminance = dot(color, vec3(0.213, 0.715, 0.072)) * incident / PI;
	return exp2(-5.0 * max(illuminance, 0.0));
}
