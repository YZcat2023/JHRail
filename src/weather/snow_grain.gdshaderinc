// Box-Muller Gaussian grain in local metres. Fade before the grain becomes subpixel.
float grain_hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
    q += dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
// Isotropic cells avoid stretching the grain down steep snow banks.
float grain3(vec3 p) {
    vec3 c = floor(p);
    vec2 key = c.xy + c.z * vec2(23.71,71.13);
    float u = max(0.0001,grain_hash(key));
    float g = sqrt(-2.0*log(u))*cos(6.283185*grain_hash(key+47.1));
    return clamp(g,-2.6,2.6)*(1.0-smoothstep(0.6,2.1,length(fwidth(p))));
}
float powder3(vec3 p) {
    return 0.061*grain3(p*250.0)+0.037*grain3(p*94.0)+0.016*grain3(p*32.0);
}
