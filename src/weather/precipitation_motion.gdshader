shader_type particles;
uniform bool snow;
uniform float width_m;
uniform vec2 airflow;
// 列车世界速度（m/s）。粒子本身仍按世界风+重力运动；相对运动方向只写入 CUSTOM.zw，
// 供绘制着色器把雨丝拉成迎风/侧甩的轨迹，不改变世界空间中的雨滴轨迹。
uniform vec3 train_velocity;
float hash(float x) { return fract(sin(x)*43758.5453); }
void start() {
    float id = float(NUMBER % 65536u) + float(RANDOM_SEED % 8192u);
    vec3 box = vec3(hash(id),hash(id+17.1),hash(id+87.6))-0.5;
    TRANSFORM = EMISSION_TRANSFORM;
    TRANSFORM[3].xyz += box*vec3(width_m,4.0,width_m);
    float size = hash(id+54.3);
    CUSTOM = vec4(hash(id+2.6)*6.283,size,0.0,0.0);
    VELOCITY.y = snow ? -mix(1.85,2.95,size) : -mix(10.0,15.0,size);
    VELOCITY.xz = airflow*(snow ? 4.4 : 7.5);
    if (!snow) {
        // 每滴带各自不同的初始横向小速度，不整齐划一
        VELOCITY.xz += vec2(hash(id+131.7),hash(id+173.3))*2.0-1.0;
    }
}
void process() {
    float phase = CUSTOM.x;
    float size = CUSTOM.y;
    if (snow) {
        vec2 flutter = vec2(sin(phase),cos(phase*1.7));
        vec2 target = airflow*4.4 + flutter*0.48;
        VELOCITY.xz = mix(VELOCITY.xz,target,1.0-exp(-DELTA*2.8));
        CUSTOM.x += DELTA*(1.5+size*2.7);
    } else {
        // 雨：主方向（风）之外，每滴做不同相位/频率的横向乱流抖动（近似布朗运动），
        // 偶尔叠加短促的侧向折返，雨幕不会整块斜成同一角度。
        vec2 w1 = vec2(sin(phase*1.31+size*17.0), cos(phase*1.07+size*29.0));
        vec2 w2 = vec2(sin(phase*2.63+size*41.0+1.7), cos(phase*2.21+size*13.0+0.6));
        float amp = 0.30+0.85*hash(phase*7.31+size*13.7);
        vec2 wander = (w1*0.70+w2*0.32)*amp;
        float kick = sin(phase*(2.1+2.4*size)+size*23.0);
        vec2 kick_dir = vec2(cos(size*57.0+phase*0.7), sin(size*91.0+phase*1.3));
        wander += kick_dir*smoothstep(0.80,1.0,kick)*amp*1.5;
        vec2 target = airflow*7.5+wander;
        VELOCITY.xz = mix(VELOCITY.xz,target,1.0-exp(-DELTA*5.0));
        // phase 兼作每滴的年龄：摆动频率按 size 拉开，滴与滴不同频
        CUSTOM.x += DELTA*(0.85+0.55*size);
        // 相对相机的水平速度 = 世界风雨 - 列车速度；除以竖直落速得到雨丝斜率。
        CUSTOM.zw = (VELOCITY.xz - train_velocity.xz) / max(-VELOCITY.y, 1.0);
    }
}
