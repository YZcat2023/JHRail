#include "res://src/weather/snow_grain.gdshaderinc"
#include "res://src/weather/drift.gdshaderinc"

// 世界坐标分区：开阔平雪、过渡带、堆雪区。两层雪面同址且不跟窗口或风向移动。
float snow_relief_gain(vec2 p) {
    float zone = drift_noise(p * 0.032 + vec2(12.6, -5.8))
               + 0.36 * drift_noise(p * 0.089 + vec2(-3.1, 21.4));
    return smoothstep(-0.15, 0.16, zone);
}

// 只改变起伏，不削减积雪覆盖和底厚。平雪保留近处细粒。
float snow_lumps(vec2 p, float fine_gain, float gain) {
    mat2 turn = mat2(vec2(0.799, 0.601), vec2(-0.601, 0.799));
    mat2 turn2 = turn * turn;
    float broad = 0.42 * drift_noise(turn2 * p * 0.55 + vec2(1.3, 4.2));
    float clump = 0.46 * drift_noise(p * 1.35 + vec2(3.1, 8.4))
                + 0.24 * drift_noise(turn2 * p * 2.6 + vec2(11.7, 2.9));
    float fine = 0.12 * drift_noise(turn * p * 6.4 + vec2(5.3, 12.1));
    return (broad + clump) * gain + fine * fine_gain * mix(0.09, 1.0, gain);
}
