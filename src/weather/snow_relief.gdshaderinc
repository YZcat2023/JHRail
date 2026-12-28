#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/drift.gdshaderinc"

uniform vec2 wind_dir = vec2(1.0, 0.0);

// 在固定世界坐标上沿风向取样，风转向时雪纹不会绕地图原点旋转。
float snow_streak(vec2 p, vec2 along) {
    return 0.50 * drift_noise(p) + 0.25 * (drift_noise(p + along) + drift_noise(p - along));
}

// x 控制宽雪脊，y 控制小雪团；避免所有频段沿同一条等值线消失。
vec2 snow_relief_gain(vec2 p, vec2 wind) {
    float field = drift_noise(p * 0.028 + vec2(12.6, -5.8));
    float bank = snow_streak(p * 0.084 + 6.7, wind * 0.27);
    float pocket = drift_noise(p * 0.19 - vec2(3.1, 8.4));
    vec2 g = vec2(0.52 + 0.42 * field + 0.31 * bank,
                  0.46 + 0.22 * field + 0.46 * bank + 0.28 * pocket);
    g = clamp(g, vec2(0.0), vec2(1.0));
    return 0.055 + 0.945 * g * g;
}

// 远处先收去亚像素细纹，再淡出小雪团，保留宽缓轮廓。
vec2 snow_detail(vec2 p) {
    float pixel = max(length(dFdx(p)), length(dFdy(p)));
    return 1.0 - smoothstep(vec2(0.07, 0.012), vec2(0.34, 0.075), vec2(pixel));
}

float snow_lumps(vec2 p, vec2 detail, vec2 gain, vec2 wind) {
    float broad = snow_streak(p * 0.30 + vec2(1.3, 4.2), wind * 0.26);
    float ridge = snow_streak(p * 0.72 + vec2(3.1, 8.4), wind * 0.29);
    float clump = drift_noise(p * 1.56 + vec2(11.7, 2.9));
    float fine = drift_noise(p * 4.8 + vec2(5.3, 12.1));
    return 0.73 * broad * gain.x
         + 0.31 * ridge * mix(gain.x, gain.y, 0.68) * mix(0.28, 1.0, detail.x)
         + 0.087 * clump * gain.y * detail.x
         + 0.012 * fine * (0.40 + gain.y) * detail.y;
}
