// XZ: horizontal wind for batched street crowns. Y: liquid rain only.
global uniform vec3 foliage_weather;

// Each leaf has its own clock. Rain changes the chance of a hit, not the clock:
// changing the weather must not re-phase every leaf on the tree.
float leaf_rain_offset(vec2 key, float t) {
	float rain = foliage_weather.y;
	if (rain <= 0.0) {
		return 0.0;
	}
	float slot = t * 2.8 + grain_hash(key);
	float drop = grain_hash(key + vec2(23.7, floor(slot) + 71.3));
	float hit = smoothstep(0.0, 0.07, 0.9 * rain - drop);
	float age = fract(slot) / 2.8 - 0.10 * fract(drop * 37.71);

	// Quick downward stroke, one smaller rebound, then settle before the next slot.
	float down = smoothstep(0.0, 0.042, age);
	float up = smoothstep(0.042, 0.135, age);
	float settle = smoothstep(0.135, 0.245, age);
	float depth = 0.022 + 0.030 * fract(drop * 13.13);
	return hit * depth * (up - down + 0.32 * (up - settle));
}
