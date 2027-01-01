shader_type canvas_item;

// Glyph UVs point into the font atlas. Fade in label-local pixels instead.
uniform float start_px;
uniform float width_px;
uniform float fade_px;
varying float local_x;

void vertex() {
	local_x = VERTEX.x;
}

void fragment() {
	float x = local_x - start_px;
	COLOR.a *= smoothstep(0.0, fade_px, min(x, width_px - x));
}
