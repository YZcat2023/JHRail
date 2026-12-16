// Radially weighted gradient noise on triangular cells, no axis-aligned thresholds.
float lobe(vec2 cell, vec2 delta) {
    float w = max(0.5-dot(delta,delta),0.0);
    vec2 g = vec2(grain_hash(cell),grain_hash(cell+18.37))*2.0-1.0;
    return w*w*w*w*dot(delta,g);
}
float drift_noise(vec2 p) {
    vec2 cell = floor(p+dot(p,vec2(0.3660254)));
    vec2 a = p-cell+dot(cell,vec2(0.21132487));
    vec2 step1 = a.x>a.y ? vec2(1,0) : vec2(0,1);
    return 80.0*(lobe(cell,a)+lobe(cell+step1,a-step1+0.21132487)+lobe(cell+1.0,a-0.57735027));
}
