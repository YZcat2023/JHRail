shader_type spatial;
render_mode cull_back, depth_draw_never, diffuse_burley, specular_schlick_ggx;

// No artwork: transmit opaque objects behind each physically curved lens.
uniform sampler2D behind : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.88, 0.94, 0.96, 1.0);
uniform float thickness = 0.009;
uniform float haze = 0.55;
uniform float polish = 0.135;
uniform float stretch = 0.11;
uniform bool cab = false;
uniform bool signal_red = false;
uniform bool marker = false;

void vertex() {
    TANGENT = normalize(cross(vec3(0.0,1.0,0.0), NORMAL));
    BINORMAL = cross(NORMAL, TANGENT);
}

void fragment() {
    vec3 n = normalize(NORMAL);
    float mu = clamp(dot(n, VIEW), 0.0, 1.0);
    float edge = pow(1.0-mu, 3.5);
    float d = max(0.18, -VERTEX.z);
    // Refraction across a glass wall of known thickness, IOR 1.52.
    vec3 ray = refract(-VIEW, n, 1.0/1.52);
    float path = thickness / max(0.65, dot(ray,-n));
    vec2 offset = (ray.xy+VIEW.xy)*vec2(1.,-1.)*path*PROJECTION_MATRIX[1][1]*0.5/d;
    offset.x *= VIEWPORT_SIZE.y/VIEWPORT_SIZE.x;
    // Project the pressed diffuser footprint in pixels. Glazing in the cab
    // remains clear. Scattering is strongest when looking through the rim.
    float radius = haze*VIEWPORT_SIZE.y*thickness*PROJECTION_MATRIX[1][1]*0.5/d;
    // Frost diffuses the core, not the nickel seat or the silhouette.
    float falloff = smoothstep(0.25,0.95,mu);
    float spread = cab ? min(0.34,radius) : min(32.0,radius)*mix(0.31,1.0,falloff);
    float blur = log2(1.0+spread);
    vec2 uv = SCREEN_UV + offset;
    vec3 through = textureLod(behind, uv, blur).rgb;
    if (!cab) {
        vec2 step_uv = (exp2(blur)-1.0)*vec2(1.0+stretch,1.0-stretch)*0.57/VIEWPORT_SIZE;
        vec2 dx = vec2(step_uv.x,0.0);
        vec2 dy = vec2(0.0,step_uv.y);
        // A broad central lobe plus diagonal samples attenuates the sharp
        // socket edge even on renderers without a usable scene mip chain.
        through = 0.16*through + 0.13*(textureLod(behind,uv-dx,blur).rgb
            + textureLod(behind,uv+dx,blur).rgb + textureLod(behind,uv-dy,blur).rgb
            + textureLod(behind,uv+dy,blur).rgb);
        through += 0.08*(textureLod(behind,uv-dx-dy,blur).rgb
            + textureLod(behind,uv+dx-dy,blur).rgb + textureLod(behind,uv-dx+dy,blur).rgb
            + textureLod(behind,uv+dx+dy,blur).rgb);
    }
    vec3 absorption = pow(tint.rgb, vec3(path/thickness));
    // The hall has a uniform environment colour. Give the glazing a directional
    // sky response using the reflected ray, attenuated by local ambient light.
    vec3 reflected = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,n);
    float up = reflected.y;
    float sky = smoothstep(-0.16,0.34,up);
    float band = exp(-pow(abs(up-0.34)/(0.105+polish*0.75),2.0));
    vec3 average = textureLod(behind, SCREEN_UV, 5.0).rgb;
    float exposure = smoothstep(0.0,0.065,dot(average,vec3(.23,.65,.12)));
    vec3 field = mix(vec3(.018,.013,.011),vec3(.42,.56,.78),sky);
    // The broad upper reflection and the narrow grazing reflection are
    // evaluated on the sphere, so they move independently of the bulb.
    field += vec3(.15,.19,.21)*band;
    vec3 side_ray = normalize(vec3(0.86,0.48,0.18));
    float side = abs(dot(reflected, side_ray));
    float window = smoothstep(.77,.99,side) * smoothstep(-.12,.36,up);
    field += vec3(1.05,1.12,1.19)*window;
    field *= 1.0-0.62*smoothstep(.51,.96,up);
    float opacity = (cab ? 0.29 : 0.21) + 0.55*edge;
    ROUGHNESS = polish + 0.045*edge;
    ANISOTROPY = stretch;
    ANISOTROPY_FLOW = vec2(1.0, 0.0);
    SPECULAR = 0.54;
    ALBEDO = absorption * 0.14;
    // Prevent body-coloured pixels from bleeding into a frosted white lamp.
    // Retain luminance changes from the bowl and preserve the cab view.
    if (!cab) {
        through = mix(through,vec3(dot(through,vec3(.213,.715,.072))),0.84);
    }
    EMISSION = through*absorption*(1.0-opacity);
    if (marker) {
        // Colour belongs to the pressed glass, not the reflector or bulb.
        // Keep the front-surface glint neutral, even on the ruby lens.
        float fresnel = (signal_red ? 0.024 : 0.067) + 0.27*edge;
        vec3 sky_light = mix(field, vec3(dot(field,vec3(.21,.72,.07))), .65);
        EMISSION += sky_light*fresnel*exposure;
        // Frosted scatter stretches overhead highlights, following the local
        // normal as the observer moves. Reflected light fades in darkness.
        vec3 ray_axis = normalize(vec3(0.45,0.64,-0.62));
        float gleam = pow(max(0.0,dot(reflected,ray_axis)),8.5);
        EMISSION += vec3(1.0,.98,.93)*gleam*exposure*(signal_red ? .055 : .34);
    } else {
        EMISSION += field*(0.098 + 0.58*edge)*exposure;
    }
    ALPHA = (cab ? 0.47 : 0.995) + (cab ? 0.31 : 0.005)*edge;
}
