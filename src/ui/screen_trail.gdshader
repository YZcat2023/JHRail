shader_type canvas_item;
render_mode unshaded;
// 手机端的视觉暂留：Forward Mobile 没有可写颜色附件，做不了 CompositorEffect，
// 这里退一步在画布层做屏幕空间拖影——沿“景物离开消失点”的反方向取样并指数衰减，
// 观感接近暂留，代价只是十来次纹理采样。

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec2 foe = vec2(0.5, 0.5);
uniform float step_px = 0.0;
uniform float aspect = 1.777;
uniform float strength = 1.0;

void fragment() {
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	if (step_px > 0.5 && strength > 0.001) {
		vec2 dir = SCREEN_UV - foe;
		dir.x *= aspect;
		float len = length(dir);
		if (len > 1e-4) {
			vec2 unit = normalize(dir);
			unit.x /= aspect;
			vec3 sum = col;
			float weight = 1.0;
			for (int i = 1; i <= 8; i++) {
				float k = float(i) / 8.0;
				vec2 uv = SCREEN_UV - unit * (step_px * k * strength) * SCREEN_PIXEL_SIZE;
				if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;
				float w = pow(1.0 - k, 1.7);
				sum += texture(screen_tex, uv).rgb * w;
				weight += w;
			}
			col = sum / weight;
		}
	}
	COLOR = vec4(col, 1.0);
}