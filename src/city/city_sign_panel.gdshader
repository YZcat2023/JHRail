shader_type spatial;
render_mode cull_back;

uniform vec3 paint_color : source_color = vec3(0.66, 0.08, 0.06);
uniform float wear : hint_range(0.0, 1.0) = 0.55;
uniform float panel_count : hint_range(1.0, 8.0) = 4.0;
uniform float grime_seed = 0.0;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
    return noise2(p) * 0.52 + noise2(p * 2.13) * 0.27 + noise2(p * 4.91) * 0.14 + noise2(p * 11.7) * 0.07;
}

void fragment() {
    vec2 uv = UV;
    vec2 p = uv * vec2(6.0, 2.0) + vec2(grime_seed * 3.7, grime_seed * 1.3);
    float n = fbm(p);
    float fine = noise2(p * 38.0);
    // Sun-faded enamel / hand-painted timber board base.
    vec3 c = paint_color * (0.86 + 0.24 * n);
    c = mix(c, c * 1.16 + vec3(0.045, 0.038, 0.028), fbm(p * 0.7 + 8.0) * wear * 0.55);
    // Vertical panel joints, as on 1990s/2000s sheet-metal shop fascias.
    float seam = 1.0 - smoothstep(0.012, 0.030, abs(fract(uv.x * panel_count) - 0.5) * 2.0);
    // The seam expression above is near 1 at panel borders via fract folding below.
    float joint_phase = abs(fract(uv.x * panel_count) - 0.5);
    seam = (1.0 - smoothstep(0.455, 0.495, joint_phase)) * step(0.02, uv.y) * step(uv.y, 0.98);
    c *= (1.0 - 0.34 * seam);
    // Rain streaks from the top and dirt gathering along the lower lip.
    float streak = smoothstep(0.48, 0.82, fbm(vec2(p.x * 7.5, p.y * 1.15) + 11.0));
    float drip = streak * smoothstep(0.05, 0.95, uv.y) * wear;
    c = mix(c, c * vec3(0.48, 0.43, 0.35), drip * 0.72);
    float bottom = smoothstep(0.18, 0.0, uv.y) * (0.45 + 0.55 * n);
    c = mix(c, vec3(0.20, 0.12, 0.07), bottom * wear * 0.62);
    // Chipped paint reveals primer/rust mostly at corners and edges.
    float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
    float flake = smoothstep(0.62, 0.81, n + (0.07 - edge) * 2.8) * wear;
    vec3 chip = mix(vec3(0.52, 0.48, 0.40), vec3(0.25, 0.11, 0.055), smoothstep(0.45, 0.8, fine));
    c = mix(c, chip, flake * 0.82);
    // Small scratches and paint speckle.
    c *= 0.94 + 0.12 * fine;
    c *= 1.0 - 0.20 * edge * wear;
    ALBEDO = c;
    ROUGHNESS = clamp(0.56 + 0.28 * wear + 0.08 * n, 0.44, 0.96);
    METALLIC = 0.08 * (1.0 - flake);
    SPECULAR = 0.34;
}
